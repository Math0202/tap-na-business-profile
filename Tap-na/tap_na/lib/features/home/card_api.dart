import 'dart:convert';

import 'package:http/http.dart' as http;

import '../../core/app_constants.dart';

class CardRequestException implements Exception {
  CardRequestException(this.message);

  final String message;

  @override
  String toString() => message;
}

Future<Map<String, dynamic>> postCardJson(
  String path,
  Map<String, dynamic> body,
) async {
  final response = await http.post(
    Uri.parse('${AppConstants.baseUrl}$path'),
    headers: const {
      'Accept': 'application/json',
      'Content-Type': 'application/json',
    },
    body: jsonEncode(body),
  );

  Map<String, dynamic> json = {};
  try {
    final decoded = jsonDecode(response.body);
    if (decoded is Map<String, dynamic>) {
      json = decoded;
    } else if (decoded is Map) {
      json = Map<String, dynamic>.from(decoded);
    }
  } catch (_) {}

  if (response.statusCode < 200 || response.statusCode >= 300 || json['ok'] == false) {
    final message = json['error'] ?? json['message'];
    throw CardRequestException(
      message == null || message.toString().trim().isEmpty
          ? 'Request failed'
          : message.toString(),
    );
  }
  return json;
}
