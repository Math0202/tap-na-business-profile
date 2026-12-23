import 'package:flutter/foundation.dart';

import 'event_models.dart';
import 'events_api.dart';

/// Live event cache backed by /api/app/events. Demo seed data is gone.
class EventDemoStore extends ChangeNotifier {
  EventDemoStore._();

  static final EventDemoStore instance = EventDemoStore._();

  final EventsApi _api = EventsApi();
  final List<EventItem> _events = [];
  final Map<String, List<EventParticipant>> _participants = {};
  final Map<String, List<EventProduct>> _products = {};
  final Map<String, List<MatchLead>> _leads = {};
  final Map<String, List<ProgrammeSession>> _sessions = {};
  final Map<String, List<FloorZone>> _zones = {};
  final Map<String, List<TapConnection>> _taps = {};
  final List<EventChatRoom> _rooms = [];
  final Map<String, Map<String, int>> _counts = {};
  String? lastError;
  bool loadingList = false;

  List<EventItem> get events => List.unmodifiable(_events);

  EventItem? eventById(String id) {
    for (final event in _events) {
      if (event.id == id) return event;
    }
    return null;
  }

  List<EventParticipant> participants(String eventId) =>
      List.unmodifiable(_participants[eventId] ?? const []);

  List<EventProduct> products(String eventId) =>
      List.unmodifiable(_products[eventId] ?? const []);

  List<MatchLead> leads(String eventId) =>
      List.unmodifiable(_leads[eventId] ?? const []);

  List<ProgrammeSession> sessions(String eventId) =>
      List.unmodifiable(_sessions[eventId] ?? const []);

  List<FloorZone> zones(String eventId) =>
      List.unmodifiable(_zones[eventId] ?? const []);

  List<TapConnection> taps(String eventId) =>
      List.unmodifiable(_taps[eventId] ?? const []);

  List<EventChatRoom> roomsFor(String eventId) =>
      _rooms.where((r) => r.eventId == eventId).toList(growable: false);

  List<EventChatRoom> pendingRooms(String eventId) => roomsFor(eventId)
      .where((r) => r.status == ChatStatus.pending)
      .toList(growable: false);

  List<EventChatRoom> scheduledRooms(String eventId) => roomsFor(eventId)
      .where((r) => r.status == ChatStatus.accepted)
      .toList(growable: false);

  List<EventChatRoom> networkChats(String eventId) => roomsFor(eventId)
      .where((r) => r.status != ChatStatus.declined)
      .toList(growable: false);

  EventChatRoom? roomById(String roomId) {
    for (final room in _rooms) {
      if (room.id == roomId) return room;
    }
    return null;
  }

  EventChatRoom? roomWithPeer(String eventId, String peerId) {
    for (final room in _rooms) {
      if (room.eventId == eventId &&
          room.peerId == peerId &&
          room.status != ChatStatus.declined) {
        return room;
      }
    }
    return null;
  }

  EventParticipant? participantById(String eventId, String peerId) {
    for (final peer in participants(eventId)) {
      if (peer.id == peerId || peer.profileId == peerId) return peer;
    }
    return null;
  }

  String? avatarForPeer(String eventId, String peerId, {String? peerName}) {
    final peer = participantById(eventId, peerId);
    if (peer != null && peer.avatarUrl.isNotEmpty) return peer.avatarUrl;
    for (final tap in taps(eventId)) {
      if (tap.name == peerName && tap.avatarUrl.isNotEmpty) {
        return tap.avatarUrl;
      }
    }
    if (peerName != null && peerName.isNotEmpty) {
      return eventAvatarUrl(peerName);
    }
    return null;
  }

  int countFor(String eventId, String featureId) {
    final cached = _counts[eventId];
    switch (featureId) {
      case 'participants':
        return cached?['participants'] ?? participants(eventId).length;
      case 'meet-requests':
        return (cached?['pending'] ?? pendingRooms(eventId).length) +
            scheduledRooms(eventId).length;
      case 'my-network':
        return (cached?['rooms'] ?? networkChats(eventId).length) +
            (cached?['taps'] ?? taps(eventId).length);
      case 'products-services':
        return cached?['products'] ?? products(eventId).length;
      case 'matchmaking':
        return leads(eventId).length;
      case 'programme':
        return cached?['sessions'] ?? sessions(eventId).length;
      case 'floor-map':
        return cached?['zones'] ?? zones(eventId).length;
      case 'tap-network':
        return cached?['taps'] ?? taps(eventId).length;
      default:
        return 0;
    }
  }

  Future<void> refreshList() async {
    loadingList = true;
    lastError = null;
    notifyListeners();
    try {
      final rows = await _api.listEvents();
      _events
        ..clear()
        ..addAll(rows);
    } catch (err) {
      lastError = err.toString();
    } finally {
      loadingList = false;
      notifyListeners();
    }
  }

  Future<void> ensureEvent(String eventId) async {
    try {
      final detail = await _api.eventDetail(eventId);
      if (detail['event'] is Map) {
        final item = EventItem.fromJson(
          Map<String, dynamic>.from(detail['event'] as Map),
        );
        final index = _events.indexWhere((e) => e.id == item.id);
        if (index >= 0) {
          _events[index] = item;
        } else {
          _events.add(item);
        }
      }
      if (detail['counts'] is Map) {
        final raw = Map<String, dynamic>.from(detail['counts'] as Map);
        _counts[eventId] = {
          for (final entry in raw.entries)
            entry.key: int.tryParse('${entry.value}') ?? 0,
        };
      }
      await Future.wait([
        _loadParticipants(eventId),
        _loadProducts(eventId),
        _loadSessions(eventId),
        _loadZones(eventId),
        _loadMatches(eventId),
        _loadRooms(eventId),
        _loadTaps(eventId),
      ]);
      lastError = null;
    } catch (err) {
      lastError = err.toString();
    }
    notifyListeners();
  }

  Future<void> join(String eventId) async {
    await _api.joinEvent(eventId);
    await refreshList();
    await ensureEvent(eventId);
  }

  Future<EventChatRoom?> connect({
    required EventItem event,
    required EventParticipant peer,
    String topic = '',
  }) async {
    final existing = roomWithPeer(event.id, peer.id);
    if (existing != null) return existing;
    if (!event.joined) {
      await join(event.id);
    }
    final roomId = await _api.connect(
      eventId: event.id,
      peerId: peer.id,
      peerProfileId: peer.profileId,
      topic: topic,
    );
    await _loadRooms(event.id);
    notifyListeners();
    return roomById(roomId) ?? roomWithPeer(event.id, peer.id);
  }

  Future<void> accept(String roomId) async {
    final room = roomById(roomId);
    if (room == null || room.status != ChatStatus.pending) return;
    await _api.acceptRoom(room.eventId, roomId);
    await _loadRooms(room.eventId);
    notifyListeners();
  }

  Future<void> decline(String roomId) async {
    final room = roomById(roomId);
    if (room == null || room.status != ChatStatus.pending) return;
    await _api.declineRoom(room.eventId, roomId);
    await _loadRooms(room.eventId);
    notifyListeners();
  }

  Future<void> sendMessage(String roomId, String text) async {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return;
    final room = roomById(roomId);
    if (room == null || room.status != ChatStatus.accepted) return;
    await _api.sendMessage(room.eventId, roomId, trimmed);
    await _loadRooms(room.eventId);
    notifyListeners();
  }

  Future<void> refreshRooms(String eventId) async {
    await _loadRooms(eventId);
    notifyListeners();
  }

  Future<void> _loadParticipants(String eventId) async {
    try {
      _participants[eventId] = await _api.participants(eventId);
    } catch (_) {}
  }

  Future<void> _loadProducts(String eventId) async {
    try {
      _products[eventId] = await _api.products(eventId);
    } catch (_) {}
  }

  Future<void> _loadSessions(String eventId) async {
    try {
      _sessions[eventId] = await _api.sessions(eventId);
    } catch (_) {}
  }

  Future<void> _loadZones(String eventId) async {
    try {
      _zones[eventId] = await _api.zones(eventId);
    } catch (_) {}
  }

  Future<void> _loadMatches(String eventId) async {
    try {
      _leads[eventId] = await _api.matches(eventId);
    } catch (_) {}
  }

  Future<void> _loadRooms(String eventId) async {
    try {
      final rows = await _api.rooms(eventId);
      _rooms.removeWhere((r) => r.eventId == eventId);
      _rooms.addAll(rows);
    } catch (_) {}
  }

  Future<void> _loadTaps(String eventId) async {
    try {
      _taps[eventId] = await _api.taps(eventId);
    } catch (_) {}
  }
}
