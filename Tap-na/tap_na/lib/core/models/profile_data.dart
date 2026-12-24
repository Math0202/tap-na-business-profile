import 'dart:convert';

import '../app_constants.dart';

class ProfileData {
  ProfileData({
    required this.name,
    required this.title,
    required this.company,
    required this.publicProfileUrl,
    required this.raw,
    this.shareSlug = '',
    this.appQrUrl = '',
    this.cardType = 'personal',
    this.profileImageUrl,
    this.localImagePath,
    this.bio = '',
    this.links = const [],
    DateTime? lastUpdated,
  }) : lastUpdated = lastUpdated ?? DateTime.now();

  final String name;
  final String title;
  final String company;
  final String publicProfileUrl;
  final String shareSlug;
  final String appQrUrl;
  final String cardType;
  final String? profileImageUrl;
  final String? localImagePath;
  final String bio;
  final List<ProfileLink> links;
  final Map<String, dynamic> raw;
  final DateTime lastUpdated;

  bool get isVenue => cardType == 'table';
  String get safeName => name.trim().isNotEmpty ? name : 'Tap Na User';
  String get safeCompany => company.trim().isNotEmpty ? company : 'Tap Na';
  String get ownerHomeUrl => AppConstants.ownerHomeUrl(isVenue: isVenue);
  String get qrShareUrl {
    final appUrl = appQrUrl.trim();
    if (appUrl.isNotEmpty) return appUrl;
    final slug = (raw['appShareSlug'] as String? ?? '').trim();
    if (slug.isNotEmpty) {
      return '${AppConstants.appPublicOrigin}/p/$slug?via=qr';
    }
    return publicProfileUrl.trim();
  }

  String get phone => _fieldOrLink('phone');
  String get email => _fieldOrLink('email');

  /// Digital card faces for the Cards tab (personal / table linked NFC cards).
  List<BusinessCardFace> get businessCardFaces =>
      BusinessCardFace.facesFor(this);

  String get profileId {
    for (final key in ['id', 'remoteProfileId']) {
      final value = raw[key];
      if (value == null) continue;
      final text = value.toString().trim();
      if (text.isNotEmpty && text != 'null') return text;
    }
    return '';
  }

  String _fieldOrLink(String key) {
    final fromRaw = (raw[key] as String? ?? '').trim();
    if (fromRaw.isNotEmpty) return fromRaw;
    for (final link in links) {
      if (link.label == key) return link.url;
    }
    return '';
  }

  ProfileData copyWith({
    String? name,
    String? title,
    String? company,
    String? publicProfileUrl,
    String? shareSlug,
    String? appQrUrl,
    String? cardType,
    String? profileImageUrl,
    String? localImagePath,
    String? bio,
    List<ProfileLink>? links,
    Map<String, dynamic>? raw,
    DateTime? lastUpdated,
  }) {
    return ProfileData(
      name: name ?? this.name,
      title: title ?? this.title,
      company: company ?? this.company,
      publicProfileUrl: publicProfileUrl ?? this.publicProfileUrl,
      shareSlug: shareSlug ?? this.shareSlug,
      appQrUrl: appQrUrl ?? this.appQrUrl,
      cardType: cardType ?? this.cardType,
      profileImageUrl: profileImageUrl ?? this.profileImageUrl,
      localImagePath: localImagePath ?? this.localImagePath,
      bio: bio ?? this.bio,
      links: links ?? this.links,
      raw: raw ?? this.raw,
      lastUpdated: lastUpdated ?? this.lastUpdated,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'name': name,
      'title': title,
      'company': company,
      'publicProfileUrl': publicProfileUrl,
      'shareSlug': shareSlug,
      'appQrUrl': appQrUrl,
      'cardType': cardType,
      'profileImageUrl': profileImageUrl,
      'localImagePath': localImagePath,
      'bio': bio,
      'links': links.map((item) => item.toJson()).toList(),
      'raw': raw,
      'lastUpdated': lastUpdated.toUtc().toIso8601String(),
    };
  }

  factory ProfileData.fromJson(Map<String, dynamic> json) {
    final raw = Map<String, dynamic>.from(_asMap(json['raw']) ?? json);
    if (json['publicProfileUrl'] != null) {
      raw['publicProfileUrl'] = json['publicProfileUrl'];
    }
    if (json['shareSlug'] != null) {
      raw['shareSlug'] = json['shareSlug'];
    }
    if (json['appQrUrl'] != null) {
      raw['appQrUrl'] = json['appQrUrl'];
    }
    return ProfileData.fromApi(raw).copyWith(
      localImagePath: json['localImagePath'] as String?,
      lastUpdated:
          DateTime.tryParse(json['lastUpdated'] as String? ?? '') ??
          DateTime.now(),
    );
  }

  factory ProfileData.fromApi(Map<String, dynamic> json) {
    final nested = _asMap(json['profile']);
    final profile = nested ?? json;
    final shareSlug = (json['shareSlug'] as String? ??
            profile['shareSlug'] as String? ??
            '')
        .trim();
    final publicUrl =
        (json['publicProfileUrl'] as String? ??
                profile['publicProfileUrl'] as String? ??
                '')
            .trim();
    final appQrUrl =
        (json['appQrUrl'] as String? ?? profile['appQrUrl'] as String? ?? '')
            .trim();
    return ProfileData(
      name: (profile['name'] as String? ?? '').trim(),
      title: (profile['title'] as String? ?? '').trim(),
      company: (profile['company'] as String? ?? '').trim(),
      shareSlug: shareSlug,
      appQrUrl: appQrUrl,
      cardType: (profile['cardType'] as String? ?? 'personal').trim(),
      publicProfileUrl: publicUrl.isNotEmpty
          ? publicUrl
          : _fallbackPublicUrl(shareSlug, profile),
      profileImageUrl: _absoluteImageUrl(
        _firstNonEmpty([
          profile['avatar'] as String?,
          profile['profileImageUrl'] as String?,
          profile['logo'] as String?,
        ]),
      ),
      bio: (profile['bio'] as String? ?? '').trim(),
      links: _extractLinks(profile),
      raw: Map<String, dynamic>.from(profile),
    );
  }

  static String encode(ProfileData profile) => jsonEncode(profile.toJson());

  static ProfileData decode(String value) => ProfileData.fromJson(
    jsonDecode(value) as Map<String, dynamic>,
  );

  Map<String, dynamic> toSpaLocalStorage() {
    final payload = Map<String, dynamic>.from(raw);
    payload['name'] = name;
    payload['title'] = title;
    payload['company'] = company;
    payload['shareSlug'] = shareSlug;
    if (profileImageUrl != null && profileImageUrl!.isNotEmpty) {
      payload['avatar'] = profileImageUrl;
    }
    return payload;
  }
}

class ProfileLink {
  const ProfileLink({required this.label, required this.url});

  final String label;
  final String url;

  Map<String, dynamic> toJson() => {'label': label, 'url': url};

  factory ProfileLink.fromJson(Map<String, dynamic> json) {
    return ProfileLink(
      label: (json['label'] as String? ?? '').trim(),
      url: (json['url'] as String? ?? '').trim(),
    );
  }
}

/// Compact face shown in the Cards stack (one per linked personal/table card).
class BusinessCardFace {
  const BusinessCardFace({
    required this.id,
    required this.kind,
    required this.label,
    required this.publicUrl,
    required this.shareSlug,
    this.name,
    this.title,
    this.company,
    this.phone,
    this.email,
    this.bio,
    this.website,
    this.address,
    this.country,
    this.avatarUrl,
    this.bannerUrl,
    this.localAvatarPath,
    this.localBannerPath,
  });

  final String id;
  final String kind;
  final String label;
  final String publicUrl;
  final String shareSlug;

  /// Optional per-card overrides (used by Create / local Edit).
  final String? name;
  final String? title;
  final String? company;
  final String? phone;
  final String? email;
  final String? bio;
  final String? website;
  final String? address;
  final String? country;
  final String? avatarUrl;
  final String? bannerUrl;
  final String? localAvatarPath;
  final String? localBannerPath;

  bool get isTable => kind == 'table';
  bool get isLocal => id.startsWith('local:');

  BusinessCardFace copyWith({
    String? id,
    String? kind,
    String? label,
    String? publicUrl,
    String? shareSlug,
    String? name,
    String? title,
    String? company,
    String? phone,
    String? email,
    String? bio,
    String? website,
    String? address,
    String? country,
    String? avatarUrl,
    String? bannerUrl,
    String? localAvatarPath,
    String? localBannerPath,
    bool clearLocalAvatarPath = false,
    bool clearLocalBannerPath = false,
  }) {
    return BusinessCardFace(
      id: id ?? this.id,
      kind: kind ?? this.kind,
      label: label ?? this.label,
      publicUrl: publicUrl ?? this.publicUrl,
      shareSlug: shareSlug ?? this.shareSlug,
      name: name ?? this.name,
      title: title ?? this.title,
      company: company ?? this.company,
      phone: phone ?? this.phone,
      email: email ?? this.email,
      bio: bio ?? this.bio,
      website: website ?? this.website,
      address: address ?? this.address,
      country: country ?? this.country,
      avatarUrl: avatarUrl ?? this.avatarUrl,
      bannerUrl: bannerUrl ?? this.bannerUrl,
      localAvatarPath: clearLocalAvatarPath
          ? null
          : (localAvatarPath ?? this.localAvatarPath),
      localBannerPath: clearLocalBannerPath
          ? null
          : (localBannerPath ?? this.localBannerPath),
    );
  }

  static List<BusinessCardFace> facesFor(ProfileData profile) {
    final rawCards = profile.raw['cards'];
    final faces = <BusinessCardFace>[];
    final seenSlugs = <String>{};

    if (rawCards is List) {
      for (final item in rawCards) {
        if (item is! Map) continue;
        final map = Map<String, dynamic>.from(item);
        final status = (map['status'] as String? ?? '').trim();
        if (status.isNotEmpty && status != 'linked') continue;
        final kind = (map['kind'] as String? ?? '').trim() == 'table'
            ? 'table'
            : 'personal';
        final slug = (map['slug'] as String? ?? '').trim();
        if (slug.isEmpty || seenSlugs.contains(slug)) continue;
        seenSlugs.add(slug);
        faces.add(
          BusinessCardFace(
            id: '$kind:$slug',
            kind: kind,
            label: '', // numbered after merge/sort
            shareSlug: slug,
            publicUrl: slug.length == 6
                ? '${AppConstants.baseUrl}/c/$slug'
                : profile.publicProfileUrl.trim(),
          ),
        );
      }
    }

    if (faces.isEmpty) {
      final slug = profile.shareSlug.trim();
      final url = profile.publicProfileUrl.trim().isNotEmpty
          ? profile.publicProfileUrl.trim()
          : (slug.length == 6 ? '${AppConstants.baseUrl}/c/$slug' : '');
      faces.add(
        BusinessCardFace(
          id: 'profile:${profile.profileId.isEmpty ? 'me' : profile.profileId}',
          kind: profile.isVenue ? 'table' : 'personal',
          label: '',
          shareSlug: slug,
          publicUrl: url,
        ),
      );
    }

    // Prefer personal first, then table; keep stable slug order within kind.
    faces.sort((a, b) {
      if (a.kind != b.kind) return a.kind == 'personal' ? -1 : 1;
      return a.shareSlug.compareTo(b.shareSlug);
    });

    return numberLabels(faces);
  }

  /// Applies `Digital Business card N` labels in list order.
  static List<BusinessCardFace> numberLabels(List<BusinessCardFace> faces) {
    return [
      for (var i = 0; i < faces.length; i++)
        faces[i].copyWith(label: 'Digital Business card ${i + 1}'),
    ];
  }
}

String _fallbackPublicUrl(String shareSlug, Map<String, dynamic> profile) {
  if (shareSlug.length == 6) return '${AppConstants.baseUrl}/c/$shareSlug';
  final appSlug = (profile['appShareSlug'] as String? ?? '').trim();
  if (appSlug.isNotEmpty) {
    return '${AppConstants.appPublicOrigin}/p/$appSlug';
  }
  return '';
}

Map<String, dynamic>? _asMap(dynamic value) {
  if (value is Map<String, dynamic>) return value;
  if (value is Map) return Map<String, dynamic>.from(value);
  return null;
}

String? _firstNonEmpty(List<String?> values) {
  for (final value in values) {
    if (value != null && value.trim().isNotEmpty) return value.trim();
  }
  return null;
}

String? _absoluteImageUrl(String? raw) {
  if (raw == null) return null;
  var value = raw.trim();
  if (value.isEmpty || value.startsWith('data:')) return null;
  if (value == 'personal.png') value = '/images/personal.png';
  if (value.startsWith('//')) return 'https:$value';
  if (value.startsWith('http://') || value.startsWith('https://')) return value;
  if (value.startsWith('/')) return '${AppConstants.baseUrl}$value';
  return '${AppConstants.baseUrl}/$value';
}

List<ProfileLink> _extractLinks(Map<String, dynamic> profile) {
  const keys = [
    'website',
    'whatsapp',
    'linkedin',
    'youtube',
    'x',
    'facebook',
    'instagram',
    'tiktok',
    'email',
    'phone',
  ];
  final links = <ProfileLink>[];
  for (final key in keys) {
    final value = (profile[key] as String? ?? '').trim();
    if (value.isNotEmpty) {
      links.add(ProfileLink(label: key, url: value));
    }
  }
  final stored = profile['links'];
  if (stored is List) {
    for (final item in stored) {
      final map = _asMap(item);
      if (map == null) continue;
      final link = ProfileLink.fromJson(map);
      if (link.url.isNotEmpty) links.add(link);
    }
  }
  return links;
}
