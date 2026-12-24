import 'dart:async';
import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../core/app_constants.dart';
import '../../core/services/session_service.dart';
import 'saved_contact.dart';

class ContactsApiException implements Exception {
  ContactsApiException(this.message);
  final String message;
  @override
  String toString() => message;
}

class ContactsApi {
  ContactsApi({SessionService? session})
    : _session = session ?? SessionService();

  final SessionService _session;

  Future<Map<String, String>> _headers() async {
    final token = await _session.accessToken;
    return {
      'Accept': 'application/json',
      'Content-Type': 'application/json',
      if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
    };
  }

  Future<List<ContactEnrichmentSnapshot>> list() async {
    final json = await _get('/api/app/contacts');
    final rows = json['contacts'];
    if (rows is! List) return const [];
    return rows
        .whereType<Map>()
        .map(
          (row) => ContactEnrichmentSnapshot.fromJson(
            Map<String, dynamic>.from(row),
          ),
        )
        .toList();
  }

  Future<ContactEnrichmentSnapshot> enrich({
    required String id,
    required String name,
    required String company,
    String phone = '',
    String email = '',
    String country = 'NA',
    String title = '',
    String about = '',
    String location = '',
    String website = '',
    String ocrRaw = '',
    bool force = false,
  }) async {
    final json = await _post('/api/app/contacts/enrich', {
      'id': id,
      'name': name,
      'company': company,
      'phone': phone,
      'email': email,
      'country': country,
      'title': title,
      'about': about,
      'location': location,
      'website': website,
      if (ocrRaw.trim().isNotEmpty) 'ocrRaw': ocrRaw.trim(),
      'force': force,
    });
    return ContactEnrichmentSnapshot.fromJson(
      Map<String, dynamic>.from(json['contact'] as Map? ?? {}),
    );
  }

  Future<CardScanFields> scanCard({
    required String imageBase64,
    String mimeType = 'image/jpeg',
    String kind = 'business_card',
  }) async {
    try {
      final response = await http
          .post(
            Uri.parse('${AppConstants.baseUrl}/api/app/contacts/scan-card'),
            headers: await _headers(),
            body: jsonEncode({
              'imageBase64': imageBase64,
              'mimeType': mimeType,
              'kind': kind,
            }),
          )
          .timeout(const Duration(seconds: 90));
      final json = _decode(response);
      return CardScanFields.fromJson(
        Map<String, dynamic>.from(json['fields'] as Map? ?? {}),
        warning: (json['warning'] as String? ?? '').trim(),
        ocrRaw: (json['raw'] as String? ?? '').trim(),
        ambiguousNotes: (json['ambiguousNotes'] as String? ?? '').trim(),
      );
    } on TimeoutException {
      throw ContactsApiException('Reading the card timed out. Try again.');
    }
  }

  Future<Map<String, dynamic>> exchange(
    String slug, {
    String channel = 'qr',
  }) {
    return _post('/api/app/exchange', {
      'slug': slug,
      'channel': channel,
    });
  }

  Future<void> delete(String id) async {
    final response = await http.delete(
      Uri.parse(
        '${AppConstants.baseUrl}/api/app/contacts/${Uri.encodeComponent(id)}',
      ),
      headers: await _headers(),
    );
    _decode(response);
  }

  Future<ContactEnrichmentSnapshot> update({
    required String id,
    required String name,
    String phone = '',
    String email = '',
    String company = '',
    String title = '',
    String about = '',
    String location = '',
    String website = '',
    String linkedinUrl = '',
    String country = 'NA',
  }) async {
    final json = await _patch(
      '/api/app/contacts/${Uri.encodeComponent(id)}',
      {
        'name': name,
        'phone': phone,
        'email': email,
        'company': company,
        'title': title,
        'about': about,
        'location': location,
        'website': website,
        'linkedinUrl': linkedinUrl,
        'country': country,
      },
    );
    return ContactEnrichmentSnapshot.fromJson(
      Map<String, dynamic>.from(json['contact'] as Map? ?? {}),
    );
  }

  Future<ContactEnrichmentSnapshot> fetchEnrichment(String id) async {
    final json = await _get(
      '/api/app/contacts/${Uri.encodeComponent(id)}/enrichment',
    );
    return ContactEnrichmentSnapshot.fromJson(
      Map<String, dynamic>.from(json['contact'] as Map? ?? {}),
    );
  }

  Future<ContactEnrichmentSnapshot> confirm({
    required String id,
    required Map<String, dynamic> body,
  }) async {
    final json = await _post(
      '/api/app/contacts/${Uri.encodeComponent(id)}/confirm',
      body,
    );
    return ContactEnrichmentSnapshot.fromJson(
      Map<String, dynamic>.from(json['contact'] as Map? ?? {}),
    );
  }

  Future<LeadChatRoom> openLeadChat(String contactId) async {
    final json = await _post(
      '/api/app/contacts/${Uri.encodeComponent(contactId)}/chat',
      {},
    );
    return LeadChatRoom.fromJson(
      Map<String, dynamic>.from(json['room'] as Map? ?? {}),
    );
  }

  Future<LeadChatRoom> fetchLeadChat(String roomId) async {
    final json = await _get(
      '/api/app/lead-rooms/${Uri.encodeComponent(roomId)}',
    );
    return LeadChatRoom.fromJson(
      Map<String, dynamic>.from(json['room'] as Map? ?? {}),
    );
  }

  Future<LeadMessageNotice> sendLeadMessage(String roomId, String text) async {
    final json = await _post(
      '/api/app/lead-rooms/${Uri.encodeComponent(roomId)}/messages',
      {'text': text},
    );
    return LeadMessageNotice.fromJson(
      Map<String, dynamic>.from(json['notice'] as Map? ?? {}),
    );
  }

  Future<LeadMessageNotice> sendLeadMessageNotice(
    String contactId,
    String text,
  ) async {
    final json = await _post(
      '/api/app/contacts/${Uri.encodeComponent(contactId)}/message-notice',
      {'text': text},
    );
    return LeadMessageNotice.fromJson(
      Map<String, dynamic>.from(json['notice'] as Map? ?? {}),
    );
  }

  Future<Map<String, dynamic>> _post(
    String path,
    Map<String, dynamic> body,
  ) async {
    final response = await http.post(
      Uri.parse('${AppConstants.baseUrl}$path'),
      headers: await _headers(),
      body: jsonEncode(body),
    );
    return _decode(response);
  }

  Future<Map<String, dynamic>> _patch(
    String path,
    Map<String, dynamic> body,
  ) async {
    final response = await http.patch(
      Uri.parse('${AppConstants.baseUrl}$path'),
      headers: await _headers(),
      body: jsonEncode(body),
    );
    return _decode(response);
  }

  Future<Map<String, dynamic>> _get(String path) async {
    final response = await http.get(
      Uri.parse('${AppConstants.baseUrl}$path'),
      headers: await _headers(),
    );
    return _decode(response);
  }

  Map<String, dynamic> _decode(http.Response response) {
    Map<String, dynamic> json = {};
    try {
      final decoded = jsonDecode(response.body);
      if (decoded is Map<String, dynamic>) json = decoded;
    } catch (_) {}
    if (response.statusCode < 200 ||
        response.statusCode >= 300 ||
        json['ok'] == false) {
      final detail = (json['error'] ?? json['message'] ?? 'Request failed')
          .toString()
          .trim();
      throw ContactsApiException(
        detail.isEmpty || detail == '${response.statusCode}'
            ? 'Request failed (${response.statusCode})'
            : detail,
      );
    }
    return json;
  }
}

class ContactEnrichmentSnapshot {
  const ContactEnrichmentSnapshot({
    required this.id,
    required this.status,
    required this.website,
    required this.linkedinUrl,
    required this.photoUrl,
    required this.logoUrl,
    required this.bannerUrl,
    required this.company,
    required this.enrichment,
    this.name = '',
    this.phone = '',
    this.email = '',
    this.title = '',
    this.about = '',
    this.location = '',
    this.country = 'NA',
    this.enrichmentStage = '',
    this.error = '',
    this.createdAt = '',
    this.updatedAt = '',
    this.peerProfileId = '',
  });

  final String id;
  final String status;
  final String website;
  final String linkedinUrl;
  final String photoUrl;
  final String logoUrl;
  final String bannerUrl;
  final String company;
  final String name;
  final String phone;
  final String email;
  final String title;
  final String about;
  final String location;
  final String country;
  final String enrichmentStage;
  final ContactEnrichment enrichment;
  final String error;
  final String createdAt;
  final String updatedAt;
  final String peerProfileId;

  factory ContactEnrichmentSnapshot.fromJson(Map<String, dynamic> json) {
    final enrichmentMap = json['enrichment'] is Map
        ? Map<String, dynamic>.from(json['enrichment'] as Map)
        : <String, dynamic>{};
    final stageFromRow =
        (json['enrichmentStage'] as String? ??
                json['enrichment_stage'] as String? ??
                '')
            .trim();
    final stageFromEnrichment = (enrichmentMap['stage'] as String? ?? '')
        .trim();
    return ContactEnrichmentSnapshot(
      id: (json['id'] as String? ?? '').trim(),
      status: (json['status'] as String? ?? 'enriching').trim(),
      website: (json['website'] as String? ?? '').trim(),
      linkedinUrl: (json['linkedinUrl'] as String? ?? '').trim(),
      photoUrl: (json['photoUrl'] as String? ?? '').trim(),
      logoUrl: (json['logoUrl'] as String? ?? '').trim(),
      bannerUrl: (json['bannerUrl'] as String? ?? '').trim(),
      company: (json['company'] as String? ?? '').trim(),
      name: (json['name'] as String? ?? '').trim(),
      phone: (json['phone'] as String? ?? '').trim(),
      email: (json['email'] as String? ?? '').trim(),
      title: (json['title'] as String? ?? '').trim(),
      about: (json['about'] as String? ?? '').trim(),
      location: (json['location'] as String? ?? '').trim(),
      country: (json['country'] as String? ?? 'NA').trim(),
      enrichmentStage: stageFromRow.isNotEmpty
          ? stageFromRow
          : stageFromEnrichment,
      enrichment: ContactEnrichment.fromJson(enrichmentMap),
      error: (json['error'] as String? ?? '').trim(),
      createdAt:
          (json['createdAt'] as String? ?? json['created_at'] as String? ?? '')
              .trim(),
      updatedAt:
          (json['updatedAt'] as String? ?? json['updated_at'] as String? ?? '')
              .trim(),
      peerProfileId:
          (json['peerProfileId'] as String? ??
                  json['peer_profile_id'] as String? ??
                  '')
              .trim(),
    );
  }
}

class LeadChatMessage {
  const LeadChatMessage({
    required this.id,
    required this.text,
    required this.fromMe,
    required this.sentAt,
  });

  final String id;
  final String text;
  final bool fromMe;
  final DateTime sentAt;

  factory LeadChatMessage.fromJson(Map<String, dynamic> json) {
    return LeadChatMessage(
      id: '${json['id'] ?? ''}',
      text: '${json['text'] ?? ''}',
      fromMe: json['fromMe'] == true,
      sentAt: DateTime.tryParse('${json['sentAt'] ?? ''}') ?? DateTime.now(),
    );
  }
}

class LeadChatRoom {
  const LeadChatRoom({
    required this.id,
    required this.peerName,
    required this.peerCompany,
    required this.peerPhotoUrl,
    required this.messages,
  });

  final String id;
  final String peerName;
  final String peerCompany;
  final String peerPhotoUrl;
  final List<LeadChatMessage> messages;

  factory LeadChatRoom.fromJson(Map<String, dynamic> json) {
    final raw = json['messages'];
    return LeadChatRoom(
      id: '${json['id'] ?? ''}',
      peerName: '${json['peerName'] ?? ''}',
      peerCompany: '${json['peerCompany'] ?? ''}',
      peerPhotoUrl: '${json['peerPhotoUrl'] ?? ''}',
      messages: raw is List
          ? raw
                .whereType<Map>()
                .map(
                  (row) => LeadChatMessage.fromJson(
                    Map<String, dynamic>.from(row),
                  ),
                )
                .toList()
          : const [],
    );
  }
}

class LeadMessageNotice {
  const LeadMessageNotice({
    this.channel = '',
    this.status = '',
    this.destination = '',
  });

  final String channel;
  final String status;
  final String destination;

  String get confirmation {
    if (channel == 'email' && status == 'sent') {
      return 'Email sent. They need to download Tap Na to read and reply.';
    }
    if (channel == 'email') {
      return 'The message was saved, but the email could not be sent.';
    }
    if (channel == 'sms') {
      return 'SMS is still in draft, so the text was saved and not sent.';
    }
    return 'Message saved.';
  }

  factory LeadMessageNotice.fromJson(Map<String, dynamic> json) {
    return LeadMessageNotice(
      channel: '${json['channel'] ?? ''}',
      status: '${json['status'] ?? ''}',
      destination: '${json['destination'] ?? ''}',
    );
  }
}

class CardScanFields {
  const CardScanFields({
    this.firstName = '',
    this.lastName = '',
    this.name = '',
    this.company = '',
    this.title = '',
    this.phone = '',
    this.email = '',
    this.website = '',
    this.location = '',
    this.warning = '',
    this.ocrRaw = '',
    this.ambiguousNotes = '',
  });

  final String firstName;
  final String lastName;
  final String name;
  final String company;
  final String title;
  final String phone;
  final String email;
  final String website;
  final String location;
  final String warning;
  final String ocrRaw;
  final String ambiguousNotes;

  factory CardScanFields.fromJson(
    Map<String, dynamic> json, {
    String warning = '',
    String ocrRaw = '',
    String ambiguousNotes = '',
  }) {
    final first = (json['firstName'] as String? ?? '').trim();
    final last = (json['lastName'] as String? ?? '').trim();
    var name = (json['name'] as String? ?? '').trim();
    if (name.isEmpty) {
      name = [first, last].where((p) => p.isNotEmpty).join(' ');
    }
    final notes = ambiguousNotes.isNotEmpty
        ? ambiguousNotes
        : (json['ambiguousNotes'] as String? ?? '').trim();
    return CardScanFields(
      firstName: first,
      lastName: last,
      name: name,
      company: (json['company'] as String? ?? '').trim(),
      title: (json['title'] as String? ?? '').trim(),
      phone: (json['phone'] as String? ?? '').trim(),
      email: (json['email'] as String? ?? '').trim(),
      website: (json['website'] as String? ?? '').trim(),
      location: (json['location'] as String? ?? '').trim(),
      warning: warning,
      ocrRaw: ocrRaw,
      ambiguousNotes: notes,
    );
  }
}
