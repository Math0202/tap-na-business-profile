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

  Future<Map<String, dynamic>> start({required String noteId, required String title}) async {
    return _post('/api/app/notes/start', {'noteId': noteId, 'title': title});
  }

  Future<Map<String, dynamic>> end(String noteId) async {
    return _post('/api/app/notes/${Uri.encodeComponent(noteId)}/end', {});
  }

  Future<Map<String, dynamic>> fetch(String noteId) async {
    return _get('/api/app/notes/${Uri.encodeComponent(noteId)}');
  }

  Future<Map<String, dynamic>> _post(String path, Map<String, dynamic> body) async {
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
    if (response.statusCode < 200 || response.statusCode >= 300 || json['ok'] == false) {
      final detail = (json['error'] ?? json['message'] ?? 'Request failed').toString().trim();
      throw NotesApiException(
        detail.isEmpty || detail == '${response.statusCode}'
            ? 'Request failed (${response.statusCode})'
            : detail,
      );
    }
    return json;
  }
}
