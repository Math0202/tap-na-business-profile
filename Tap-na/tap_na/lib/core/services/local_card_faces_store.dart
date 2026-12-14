import 'dart:convert';

import 'package:shared_preferences/shared_preferences.dart';

import '../models/profile_data.dart';

/// Extra digital card faces stored on-device (create / duplicate / local edit).
class LocalCardFacesStore {
  LocalCardFacesStore._();
  static final LocalCardFacesStore instance = LocalCardFacesStore._();

  static String _key(String profileId) =>
      'local_card_faces_${profileId.isEmpty ? 'me' : profileId}';

  BusinessCardFace _fromJson(Map<String, dynamic> item) {
    String? opt(String key) {
      final value = item[key];
      if (value is String && value.trim().isNotEmpty) return value.trim();
      return null;
    }

    return BusinessCardFace(
      id: (item['id'] as String? ?? '').trim(),
      kind: (item['kind'] as String? ?? 'personal').trim(),
      label: (item['label'] as String? ?? '').trim(),
      shareSlug: (item['shareSlug'] as String? ?? '').trim(),
      publicUrl: (item['publicUrl'] as String? ?? '').trim(),
      name: opt('name'),
      title: opt('title'),
      company: opt('company'),
      phone: opt('phone'),
      email: opt('email'),
      bio: opt('bio'),
      website: opt('website'),
      address: opt('address'),
      country: opt('country'),
      avatarUrl: opt('avatarUrl'),
      bannerUrl: opt('bannerUrl'),
      localAvatarPath: opt('localAvatarPath'),
      localBannerPath: opt('localBannerPath'),
    );
  }

  Map<String, dynamic> _toJson(BusinessCardFace face) {
    return {
      'id': face.id,
      'kind': face.kind,
      'label': face.label,
      'shareSlug': face.shareSlug,
      'publicUrl': face.publicUrl,
      if (face.name != null) 'name': face.name,
      if (face.title != null) 'title': face.title,
      if (face.company != null) 'company': face.company,
      if (face.phone != null) 'phone': face.phone,
      if (face.email != null) 'email': face.email,
      if (face.bio != null) 'bio': face.bio,
      if (face.website != null) 'website': face.website,
      if (face.address != null) 'address': face.address,
      if (face.country != null) 'country': face.country,
      if (face.avatarUrl != null) 'avatarUrl': face.avatarUrl,
      if (face.bannerUrl != null) 'bannerUrl': face.bannerUrl,
      if (face.localAvatarPath != null) 'localAvatarPath': face.localAvatarPath,
      if (face.localBannerPath != null) 'localBannerPath': face.localBannerPath,
    };
  }

  Future<List<BusinessCardFace>> load(String profileId) async {
    final prefs = await SharedPreferences.getInstance();
    final raw = prefs.getString(_key(profileId));
    if (raw == null || raw.isEmpty) return const [];
    try {
      final list = jsonDecode(raw);
      if (list is! List) return const [];
      return [
        for (final item in list)
          if (item is Map) _fromJson(Map<String, dynamic>.from(item)),
      ].where((f) => f.id.isNotEmpty).toList();
    } catch (_) {
      return const [];
    }
  }

  Future<void> save(String profileId, List<BusinessCardFace> faces) async {
    final prefs = await SharedPreferences.getInstance();
    final payload = [for (final face in faces) _toJson(face)];
    await prefs.setString(_key(profileId), jsonEncode(payload));
  }
}
