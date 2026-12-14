import 'dart:convert';

import 'package:http/http.dart' as http;

import '../app_constants.dart';
import '../models/profile_data.dart';

class ProfileFetchResult {
  const ProfileFetchResult({this.profile, this.unauthorized = false});

  final ProfileData? profile;
  final bool unauthorized;
}

class ProfileUpdateResult {
  const ProfileUpdateResult({this.profile, this.error, this.unauthorized = false});

  final ProfileData? profile;
  final String? error;
  final bool unauthorized;
}

class ProfileUploadResult {
  const ProfileUploadResult({this.url, this.error, this.unauthorized = false});

  final String? url;
  final String? error;
  final bool unauthorized;
}

class ProfileApiService {
  Future<ProfileUploadResult> uploadMedia({
    required String token,
    required String filePath,
    required String kind, // avatar | banner
  }) async {
    if (token.trim().isEmpty) {
      return const ProfileUploadResult(
        unauthorized: true,
        error: 'Not signed in',
      );
    }
    try {
      final request = http.MultipartRequest(
        'POST',
        Uri.parse('${AppConstants.baseUrl}/api/upload'),
      );
      request.headers['Authorization'] = 'Bearer $token';
      request.headers['Accept'] = 'application/json';
      request.fields['kind'] = kind;
      request.files.add(await http.MultipartFile.fromPath('file', filePath));
      final streamed = await request.send();
      final response = await http.Response.fromStream(streamed);
      if (response.statusCode == 401 || response.statusCode == 403) {
        return const ProfileUploadResult(
          unauthorized: true,
          error: 'Unauthorized',
        );
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        return ProfileUploadResult(
          error: 'Upload failed (${response.statusCode})',
        );
      }
      final json = jsonDecode(response.body);
      if (json is Map && json['url'] is String && json['url'].toString().trim().isNotEmpty) {
        return ProfileUploadResult(url: json['url'].toString().trim());
      }
      return const ProfileUploadResult(error: 'Upload returned no URL');
    } catch (err) {
      return ProfileUploadResult(error: 'Upload failed: $err');
    }
  }

  Future<ProfileUpdateResult> updateProfile({
    required String token,
    required Map<String, dynamic> body,
  }) async {
    if (token.trim().isEmpty) {
      return const ProfileUpdateResult(unauthorized: true, error: 'Not signed in');
    }

    final headers = {
      'Accept': 'application/json',
      'Content-Type': 'application/json',
      'Authorization': 'Bearer $token',
    };

    try {
      final response = await http.put(
        Uri.parse(AppConstants.profileApiFallbackEndpoint),
        headers: headers,
        body: jsonEncode(body),
      );
      if (response.statusCode == 401 || response.statusCode == 403) {
        return const ProfileUpdateResult(unauthorized: true, error: 'Unauthorized');
      }
      if (response.statusCode < 200 || response.statusCode >= 300) {
        return ProfileUpdateResult(
          error: 'Could not save profile (${response.statusCode})',
        );
      }
      try {
        final json = jsonDecode(response.body);
        if (json is Map<String, dynamic>) {
          final nested = json['profile'];
          if (nested is Map<String, dynamic>) {
            return ProfileUpdateResult(profile: ProfileData.fromApi(nested));
          }
          return ProfileUpdateResult(profile: ProfileData.fromApi(json));
        }
      } catch (_) {
        // Some saves return empty/OK without a profile body.
      }
      final refreshed = await fetchProfile(token: token);
      if (refreshed.profile != null) {
        return ProfileUpdateResult(profile: refreshed.profile);
      }
      return const ProfileUpdateResult(error: 'Saved, but could not reload profile');
    } catch (err) {
      return ProfileUpdateResult(error: 'Could not save profile: $err');
    }
  }

  Future<ProfileFetchResult> fetchProfile({String? token}) async {
    if (token == null || token.trim().isEmpty) {
      return const ProfileFetchResult();
    }

    final headers = {
      'Accept': 'application/json',
      'Authorization': 'Bearer $token',
    };

    try {
      final primary = await http.get(
        Uri.parse(AppConstants.profileApiEndpoint),
        headers: headers,
      );
      final parsed = _parse(primary);
      if (parsed.profile != null || parsed.unauthorized) {
        return parsed;
      }

      final fallback = await http.get(
        Uri.parse(AppConstants.profileApiFallbackEndpoint),
        headers: headers,
      );
      return _parse(fallback);
    } catch (_) {
      return const ProfileFetchResult();
    }
  }

  ProfileFetchResult _parse(http.Response response) {
    if (response.statusCode == 401 || response.statusCode == 403) {
      return const ProfileFetchResult(unauthorized: true);
    }
    if (response.statusCode != 200) {
      return const ProfileFetchResult();
    }
    try {
      final json = jsonDecode(response.body);
      if (json is! Map<String, dynamic>) {
        return const ProfileFetchResult();
      }
      return ProfileFetchResult(profile: ProfileData.fromApi(json));
    } catch (_) {
      return const ProfileFetchResult();
    }
  }
}
