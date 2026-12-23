import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../core/app_constants.dart';
import '../../core/services/session_service.dart';

class NotesApiException implements Exception {
  NotesApiException(this.message);
  final String message;
  @override
  String toString() => message;
}

class NotesApi {
  NotesApi({SessionService? session}) : _session = session ?? SessionService();

  final SessionService _session;

  Future<Map<String, String>> _headers() async {
    final token = await _session.accessToken;
    return {
      'Accept': 'application/json',
      'Content-Type': 'application/json',
      if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
    };
  }

  Future<Map<String, dynamic>> upload({
    required String noteId,
    required String title,
    required String audioPath,
    required int durationMs,
    List<String> contacts = const [],
  }) async {
    final token = await _session.accessToken;
    final request = http.MultipartRequest(
      'POST',
      Uri.parse('${AppConstants.baseUrl}/api/app/notes/process'),
    );
    request.headers['Accept'] = 'application/json';
    if (token != null && token.isNotEmpty) {
      request.headers['Authorization'] = 'Bearer $token';
    }
    request.fields['noteId'] = noteId;
    request.fields['title'] = title;
    request.fields['durationMs'] = '$durationMs';
    request.fields['contacts'] = jsonEncode(contacts);
    request.files.add(
      await http.MultipartFile.fromPath(
        'file',
        audioPath,
        filename: 'note.m4a',
      ),
    );
    final client = http.Client();
    try {
      final streamed = await client
          .send(request)
          .timeout(const Duration(minutes: 2));
      final response = await http.Response.fromStream(streamed);
      return _decode(response);
    } finally {
      client.close();
    }
  }

  Future<Map<String, dynamic>> start({
    required String noteId,
    required String title,
  }) async {
    return _post('/api/app/notes/start', {'noteId': noteId, 'title': title});
  }

  Future<Map<String, dynamic>> end(String noteId) async {
    return _post('/api/app/notes/${Uri.encodeComponent(noteId)}/end', {});
  }

  Future<Map<String, dynamic>> fetch(String noteId) async {
    return _get('/api/app/notes/${Uri.encodeComponent(noteId)}');
  }

  Future<List<Map<String, dynamic>>> list() async {
    final json = await _get('/api/app/notes');
    final rows = json['notes'];
    if (rows is! List) return const [];
    return rows
        .whereType<Map>()
        .map((row) => Map<String, dynamic>.from(row))
        .toList();
  }

  Future<List<int>?> downloadAudio(String noteId) async {
    final token = await _session.accessToken;
    final response = await http.get(
      Uri.parse(
        '${AppConstants.baseUrl}/api/app/notes/${Uri.encodeComponent(noteId)}/audio',
      ),
      headers: {
        'Accept': 'audio/mp4,audio/*,*/*',
        if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
      },
    );
    if (response.statusCode < 200 || response.statusCode >= 300) return null;
    if (response.bodyBytes.isEmpty) return null;
    return response.bodyBytes;
  }

  Future<Map<String, dynamic>> relabel(String noteId, List<String> contacts) {
    return _post('/api/app/notes/${Uri.encodeComponent(noteId)}/speakers', {
      'contacts': contacts,
    });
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
      throw NotesApiException(
        detail.isEmpty || detail == '${response.statusCode}'
            ? 'Request failed (${response.statusCode})'
            : detail,
      );
    }
    return json;
  }
}
