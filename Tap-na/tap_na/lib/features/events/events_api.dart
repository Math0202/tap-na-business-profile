import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../core/app_constants.dart';
import '../../core/services/session_service.dart';
import 'event_models.dart';

class EventsApiException implements Exception {
  EventsApiException(this.message, {this.status = 0, this.data = const {}});
  final String message;
  final int status;
  final Map<String, dynamic> data;
  @override
  String toString() => message;
}

class BadgeScanResult {
  const BadgeScanResult({
    required this.card,
    required this.event,
    required this.sameEvent,
    required this.connectId,
  });

  final EventParticipant card;
  final EventItem? event;
  final bool sameEvent;
  final String connectId;
}

class ConnectRequestRow {
  const ConnectRequestRow({
    required this.id,
    required this.fromProfileId,
    required this.toProfileId,
    required this.status,
    required this.peerName,
    required this.peerCompany,
    this.eventId = '',
  });

  final String id;
  final String fromProfileId;
  final String toProfileId;
  final String status;
  final String peerName;
  final String peerCompany;
  final String eventId;

  factory ConnectRequestRow.fromJson(Map<String, dynamic> json) {
    return ConnectRequestRow(
      id: '${json['id'] ?? ''}',
      fromProfileId:
          '${json['from_profile_id'] ?? json['fromProfileId'] ?? ''}',
      toProfileId: '${json['to_profile_id'] ?? json['toProfileId'] ?? ''}',
      status: '${json['status'] ?? ''}',
      peerName: '${json['peerName'] ?? ''}',
      peerCompany: '${json['peerCompany'] ?? ''}',
      eventId: '${json['event_id'] ?? json['eventId'] ?? ''}',
    );
  }
}

class EventsApi {
  EventsApi({SessionService? session}) : _session = session ?? SessionService();

  final SessionService _session;

  Future<Map<String, String>> _headers({bool jsonBody = false}) async {
    final token = await _session.accessToken;
    return {
      'Accept': 'application/json',
      if (jsonBody) 'Content-Type': 'application/json',
      if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
    };
  }

  Future<Map<String, dynamic>> _send(
    String method,
    String path, {
    Map<String, dynamic>? body,
  }) async {
    final uri = Uri.parse('${AppConstants.baseUrl}$path');
    final headers = await _headers(jsonBody: body != null);
    late http.Response res;
    switch (method) {
      case 'POST':
        res = await http.post(
          uri,
          headers: headers,
          body: jsonEncode(body ?? {}),
        );
        break;
      case 'PUT':
        res = await http.put(
          uri,
          headers: headers,
          body: jsonEncode(body ?? {}),
        );
        break;
      default:
        res = await http.get(uri, headers: headers);
    }
    Map<String, dynamic> data = {};
    try {
      final decoded = jsonDecode(res.body);
      if (decoded is Map) data = Map<String, dynamic>.from(decoded);
    } catch (_) {}
    if (res.statusCode >= 400 || data['ok'] == false) {
      throw EventsApiException(
        '${data['error'] ?? 'Request failed (${res.statusCode})'}',
        status: res.statusCode,
        data: data,
      );
    }
    return data;
  }

  Future<List<EventItem>> listEvents() async {
    final json = await _send('GET', '/api/app/events');
    final rows = json['events'];
    if (rows is! List) return const [];
    return rows
        .whereType<Map>()
        .map((row) => EventItem.fromJson(Map<String, dynamic>.from(row)))
        .toList();
  }

  Future<Map<String, dynamic>> eventDetail(String eventId) {
    return _send('GET', '/api/app/events/${Uri.encodeComponent(eventId)}');
  }

  Future<void> joinEvent(String eventId) async {
    await _send(
      'POST',
      '/api/app/events/${Uri.encodeComponent(eventId)}/join',
      body: {},
    );
  }

  Future<List<EventParticipant>> participants(String eventId) async {
    final json = await _send(
      'GET',
      '/api/app/events/${Uri.encodeComponent(eventId)}/participants',
    );
    final rows = json['participants'];
    if (rows is! List) return const [];
    return rows
        .whereType<Map>()
        .map((row) => EventParticipant.fromJson(Map<String, dynamic>.from(row)))
        .toList();
  }

  Future<List<EventProduct>> products(String eventId) async {
    final json = await _send(
      'GET',
      '/api/app/events/${Uri.encodeComponent(eventId)}/products',
    );
    final rows = json['products'];
    if (rows is! List) return const [];
    return rows
        .whereType<Map>()
        .map((row) => EventProduct.fromJson(Map<String, dynamic>.from(row)))
        .toList();
  }

  Future<List<ProgrammeSession>> sessions(String eventId) async {
    final json = await _send(
      'GET',
      '/api/app/events/${Uri.encodeComponent(eventId)}/sessions',
    );
    final rows = json['sessions'];
    if (rows is! List) return const [];
    return rows
        .whereType<Map>()
        .map((row) => ProgrammeSession.fromJson(Map<String, dynamic>.from(row)))
        .toList();
  }

  Future<List<FloorZone>> zones(String eventId) async {
    final json = await _send(
      'GET',
      '/api/app/events/${Uri.encodeComponent(eventId)}/zones',
    );
    final rows = json['zones'];
    if (rows is! List) return const [];
    return rows
        .whereType<Map>()
        .map((row) => FloorZone.fromJson(Map<String, dynamic>.from(row)))
        .toList();
  }

  Future<List<MatchLead>> matches(String eventId) async {
    final json = await _send(
      'GET',
      '/api/app/events/${Uri.encodeComponent(eventId)}/matches',
    );
    final rows = json['matches'];
    if (rows is! List) return const [];
    return rows
        .whereType<Map>()
        .map((row) => MatchLead.fromJson(Map<String, dynamic>.from(row)))
        .toList();
  }

  Future<List<EventChatRoom>> rooms(String eventId) async {
    final json = await _send(
      'GET',
      '/api/app/events/${Uri.encodeComponent(eventId)}/rooms',
    );
    final rows = json['rooms'];
    if (rows is! List) return const [];
    return rows.whereType<Map>().map((row) {
      final map = Map<String, dynamic>.from(row);
      final messages = <ChatMessage>[];
      final rawMessages = map['messages'];
      if (rawMessages is List) {
        for (final item in rawMessages.whereType<Map>()) {
          final m = Map<String, dynamic>.from(item);
          messages.add(
            ChatMessage(
              id: '${m['id'] ?? ''}',
              text: '${m['text'] ?? ''}',
              fromMe: m['fromMe'] == true,
              sentAt:
                  DateTime.tryParse('${m['sentAt'] ?? ''}') ?? DateTime.now(),
            ),
          );
        }
      }
      return EventChatRoom(
        id: '${map['id'] ?? ''}',
        eventId: '${map['eventId'] ?? eventId}',
        peerId: '${map['peerId'] ?? ''}',
        peerName: '${map['peerName'] ?? ''}',
        peerCompany: '${map['peerCompany'] ?? ''}',
        direction: parseChatDirection('${map['direction'] ?? ''}'),
        status: parseChatStatus('${map['status'] ?? ''}'),
        topic: '${map['topic'] ?? ''}',
        meetTimeLabel: map['meetTimeLabel']?.toString(),
        meetVenue: map['meetVenue']?.toString(),
        messages: messages,
      );
    }).toList();
  }

  Future<String> connect({
    required String eventId,
    required String peerId,
    String peerProfileId = '',
    String topic = '',
  }) async {
    final json = await _send(
      'POST',
      '/api/app/events/${Uri.encodeComponent(eventId)}/rooms',
      body: {
        'peerId': peerId,
        if (peerProfileId.isNotEmpty) 'peerProfileId': peerProfileId,
        'topic': topic,
      },
    );
    final room = json['room'];
    if (room is Map) return '${room['id'] ?? ''}';
    return '';
  }

  Future<void> acceptRoom(String eventId, String roomId) async {
    await _send(
      'POST',
      '/api/app/events/${Uri.encodeComponent(eventId)}/rooms/${Uri.encodeComponent(roomId)}/accept',
      body: {},
    );
  }

  Future<void> declineRoom(String eventId, String roomId) async {
    await _send(
      'POST',
      '/api/app/events/${Uri.encodeComponent(eventId)}/rooms/${Uri.encodeComponent(roomId)}/decline',
      body: {},
    );
  }

  Future<void> sendMessage(String eventId, String roomId, String text) async {
    await _send(
      'POST',
      '/api/app/events/${Uri.encodeComponent(eventId)}/rooms/${Uri.encodeComponent(roomId)}/messages',
      body: {'text': text},
    );
  }

  Future<List<TapConnection>> taps(String eventId) async {
    final json = await _send(
      'GET',
      '/api/app/events/${Uri.encodeComponent(eventId)}/taps',
    );
    final rows = json['taps'];
    if (rows is! List) return const [];
    return rows
        .whereType<Map>()
        .map((row) => TapConnection.fromJson(Map<String, dynamic>.from(row)))
        .toList();
  }

  Future<Map<String, dynamic>> badge(String slug) {
    return _send('GET', '/api/app/badges/${Uri.encodeComponent(slug)}');
  }

  Future<BadgeScanResult> scanBadge(String slug) async {
    final json = await _send(
      'POST',
      '/api/app/badges/${Uri.encodeComponent(slug)}/scan',
      body: {},
    );
    final card = json['card'] is Map
        ? EventParticipant.fromJson(
            Map<String, dynamic>.from(json['card'] as Map),
          )
        : EventParticipant(
            id: '',
            name: '',
            company: '',
            role: ParticipantRole.delegate,
          );
    EventItem? event;
    if (json['event'] is Map) {
      event = EventItem.fromJson(
        Map<String, dynamic>.from(json['event'] as Map),
      );
    }
    final connect = json['connect'];
    return BadgeScanResult(
      card: card,
      event: event,
      sameEvent: json['sameEvent'] == true,
      connectId: connect is Map ? '${connect['id'] ?? ''}' : '',
    );
  }

  Future<({List<ConnectRequestRow> incoming, List<ConnectRequestRow> outgoing})>
  connectRequests() async {
    final json = await _send('GET', '/api/app/connect');
    List<ConnectRequestRow> parse(dynamic rows) {
      if (rows is! List) return const [];
      return rows
          .whereType<Map>()
          .map(
            (row) => ConnectRequestRow.fromJson(Map<String, dynamic>.from(row)),
          )
          .toList();
    }

    return (
      incoming: parse(json['incoming']),
      outgoing: parse(json['outgoing']),
    );
  }

  Future<void> acceptConnect(String id) async {
    await _send(
      'POST',
      '/api/app/connect/${Uri.encodeComponent(id)}/accept',
      body: {},
    );
  }

  Future<void> declineConnect(String id) async {
    await _send(
      'POST',
      '/api/app/connect/${Uri.encodeComponent(id)}/decline',
      body: {},
    );
  }

  Future<List<InterestCategory>> interestCatalog() async {
    final json = await _send('GET', '/api/app/interests/catalog');
    return _parseCategories(json);
  }

  Future<
    ({
      List<String> presets,
      List<InterestCategory> categories,
      List<Map<String, dynamic>> interests,
    })
  >
  interests() async {
    final json = await _send('GET', '/api/app/interests');
    final presets = <String>[];
    if (json['presets'] is List) {
      for (final item in json['presets'] as List) {
        final label = '$item'.trim();
        if (label.isNotEmpty) presets.add(label);
      }
    }
    final interests = <Map<String, dynamic>>[];
    if (json['interests'] is List) {
      for (final item in (json['interests'] as List).whereType<Map>()) {
        interests.add(Map<String, dynamic>.from(item));
      }
    }
    return (
      presets: presets,
      categories: _parseCategories(json),
      interests: interests,
    );
  }

  List<InterestCategory> _parseCategories(Map<String, dynamic> json) {
    final categories = <InterestCategory>[];
    if (json['categories'] is! List) return categories;
    for (final item in (json['categories'] as List).whereType<Map>()) {
      final category = InterestCategory.fromJson(
        Map<String, dynamic>.from(item),
      );
      if (category.items.isNotEmpty) categories.add(category);
    }
    return categories;
  }

  Future<void> saveInterests(List<Map<String, String>> interests) async {
    await _send('PUT', '/api/app/interests', body: {'interests': interests});
  }

  Future<String> signup(Map<String, dynamic> body) async {
    final json = await _send('POST', '/api/app/signup', body: body);
    return '${json['token'] ?? ''}';
  }

  Future<Map<String, dynamic>> enrichProfile({
    required bool needPhoto,
    required bool needBanner,
    String country = 'NA',
  }) async {
    return _send(
      'POST',
      '/api/app/profile/enrich',
      body: {
        'needPhoto': needPhoto,
        'needBanner': needBanner,
        'country': country,
      },
    );
  }

  Future<void> logActivity(String action, {String detail = ''}) async {
    try {
      await _send(
        'POST',
        '/api/app/activity',
        body: {'action': action, 'detail': detail},
      );
    } catch (_) {}
  }
}
