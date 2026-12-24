import 'dart:convert';

import 'package:http/http.dart' as http;

import '../app_constants.dart';
import 'session_service.dart';

class AccountApi {
  AccountApi({SessionService? session}) : _session = session ?? SessionService();

  final SessionService _session;

  Future<Map<String, String>> _headers() async {
    final token = await _session.accessToken;
    return {
      'Accept': 'application/json',
      'Content-Type': 'application/json',
      if (token != null && token.isNotEmpty) 'Authorization': 'Bearer $token',
    };
  }

  Future<CrmPreference> fetchCrm() async {
    final headers = await _headers();
    if (!headers.containsKey('Authorization')) {
      return const CrmPreference();
    }
    final response = await http.get(
      Uri.parse('${AppConstants.baseUrl}/api/app/crm'),
      headers: headers,
    );
    if (response.statusCode != 200) return const CrmPreference();
    final json = jsonDecode(response.body);
    if (json is! Map) return const CrmPreference();
    return CrmPreference.fromJson(Map<String, dynamic>.from(json));
  }

  Future<String?> saveCrm({
    required String provider,
    String other = '',
  }) async {
    final headers = await _headers();
    if (!headers.containsKey('Authorization')) return 'Not signed in';
    final response = await http.put(
      Uri.parse('${AppConstants.baseUrl}/api/app/crm'),
      headers: headers,
      body: jsonEncode({
        'usesCrm': true,
        'crmProvider': provider,
        'crmOther': other,
      }),
    );
    if (response.statusCode == 401 || response.statusCode == 403) {
      return 'Please log in again';
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      return 'Could not save CRM (${response.statusCode})';
    }
    return null;
  }

  Future<String?> requestCustomCrm({
    required String crmName,
    String notes = '',
  }) async {
    final headers = await _headers();
    if (!headers.containsKey('Authorization')) return 'Not signed in';
    final response = await http.post(
      Uri.parse('${AppConstants.baseUrl}/api/app/crm-request'),
      headers: headers,
      body: jsonEncode({'crmName': crmName, 'notes': notes}),
    );
    if (response.statusCode == 401 || response.statusCode == 403) {
      return 'Please log in again';
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      try {
        final json = jsonDecode(response.body);
        if (json is Map && json['error'] is String) {
          return json['error'] as String;
        }
      } catch (_) {}
      return 'Could not send CRM request (${response.statusCode})';
    }
    return null;
  }

  Future<String?> deleteAccount() async {
    final headers = await _headers();
    if (!headers.containsKey('Authorization')) return 'Not signed in';
    final response = await http.delete(
      Uri.parse('${AppConstants.baseUrl}/api/app/account'),
      headers: headers,
    );
    if (response.statusCode == 401 || response.statusCode == 403) {
      return 'Please log in again';
    }
    if (response.statusCode < 200 || response.statusCode >= 300) {
      return 'Could not delete account (${response.statusCode})';
    }
    return null;
  }
}

class CrmPreference {
  const CrmPreference({
    this.usesCrm = false,
    this.provider = '',
    this.other = '',
  });

  final bool usesCrm;
  final String provider;
  final String other;

  factory CrmPreference.fromJson(Map<String, dynamic> json) {
    return CrmPreference(
      usesCrm: json['usesCrm'] == true,
      provider: '${json['crmProvider'] ?? ''}'.trim().toLowerCase(),
      other: '${json['crmOther'] ?? ''}'.trim(),
    );
  }
}
