class EnrichmentCandidate {
  const EnrichmentCandidate({
    this.value = '',
    this.confidence = 0,
    this.source = '',
    this.accepted = false,
    this.name = '',
    this.logoUrl = '',
    this.pageUrl = '',
  });

  final String value;
  final double confidence;
  final String source;
  final bool accepted;
  final String name;
  final String logoUrl;
  final String pageUrl;

  EnrichmentCandidate copyWith({
    String? value,
    double? confidence,
    String? source,
    bool? accepted,
    String? name,
    String? logoUrl,
    String? pageUrl,
  }) {
    return EnrichmentCandidate(
      value: value ?? this.value,
      confidence: confidence ?? this.confidence,
      source: source ?? this.source,
      accepted: accepted ?? this.accepted,
      name: name ?? this.name,
      logoUrl: logoUrl ?? this.logoUrl,
      pageUrl: pageUrl ?? this.pageUrl,
    );
  }

  Map<String, dynamic> toJson() => {
    'value': value,
    'confidence': confidence,
    'source': source,
    'accepted': accepted,
    if (name.isNotEmpty) 'name': name,
    if (logoUrl.isNotEmpty) 'logoUrl': logoUrl,
    if (pageUrl.isNotEmpty) 'pageUrl': pageUrl,
  };

  factory EnrichmentCandidate.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const EnrichmentCandidate();
    return EnrichmentCandidate(
      value: (json['value'] as String? ?? '').trim(),
      confidence: (json['confidence'] as num?)?.toDouble() ?? 0,
      source: (json['source'] as String? ?? '').trim(),
      accepted: json['accepted'] == true,
      name: (json['name'] as String? ?? '').trim(),
      logoUrl: (json['logoUrl'] as String? ?? json['logo_url'] as String? ?? '')
          .trim(),
      pageUrl: (json['pageUrl'] as String? ?? '').trim(),
    );
  }
}

EnrichmentCandidate? _candidateFrom(dynamic value) {
  if (value is Map) {
    return EnrichmentCandidate.fromJson(Map<String, dynamic>.from(value));
  }
  return null;
}

class ContactEnrichment {
  const ContactEnrichment({
    this.linkedin,
    this.website,
    this.photo,
    this.logo,
    this.banner,
    this.title,
    this.about,
    this.location,
    this.suggestedCompany = '',
    this.companyCandidates = const [],
  });

  final EnrichmentCandidate? linkedin;
  final EnrichmentCandidate? website;
  final EnrichmentCandidate? photo;
  final EnrichmentCandidate? logo;
  final EnrichmentCandidate? banner;
  final EnrichmentCandidate? title;
  final EnrichmentCandidate? about;
  final EnrichmentCandidate? location;
  final String suggestedCompany;
  final List<EnrichmentCandidate> companyCandidates;

  bool get hasSuggestions =>
      (linkedin?.value.isNotEmpty ?? false) ||
      (website?.value.isNotEmpty ?? false) ||
      (photo?.value.isNotEmpty ?? false) ||
      (logo?.value.isNotEmpty ?? false) ||
      (banner?.value.isNotEmpty ?? false) ||
      (title?.value.isNotEmpty ?? false) ||
      (about?.value.isNotEmpty ?? false) ||
      (location?.value.isNotEmpty ?? false);

  ContactEnrichment copyWith({
    EnrichmentCandidate? linkedin,
    EnrichmentCandidate? website,
    EnrichmentCandidate? photo,
    EnrichmentCandidate? logo,
    EnrichmentCandidate? banner,
    EnrichmentCandidate? title,
    EnrichmentCandidate? about,
    EnrichmentCandidate? location,
    String? suggestedCompany,
    List<EnrichmentCandidate>? companyCandidates,
  }) {
    return ContactEnrichment(
      linkedin: linkedin ?? this.linkedin,
      website: website ?? this.website,
      photo: photo ?? this.photo,
      logo: logo ?? this.logo,
      banner: banner ?? this.banner,
      title: title ?? this.title,
      about: about ?? this.about,
      location: location ?? this.location,
      suggestedCompany: suggestedCompany ?? this.suggestedCompany,
      companyCandidates: companyCandidates ?? this.companyCandidates,
    );
  }

  Map<String, dynamic> toJson() => {
    'linkedin': linkedin?.toJson(),
    'website': website?.toJson(),
    'photo': photo?.toJson(),
    'logo': logo?.toJson(),
    'banner': banner?.toJson(),
    'title': title?.toJson(),
    'about': about?.toJson(),
    'location': location?.toJson(),
    'suggestedCompany': suggestedCompany,
    'companyCandidates': companyCandidates.map((c) => c.toJson()).toList(),
  };

  factory ContactEnrichment.fromJson(Map<String, dynamic>? json) {
    if (json == null) return const ContactEnrichment();
    final companies = json['companyCandidates'];
    return ContactEnrichment(
      linkedin: _candidateFrom(json['linkedin']),
      website: _candidateFrom(json['website']),
      photo: _candidateFrom(json['photo']),
      logo: _candidateFrom(json['logo']),
      banner: _candidateFrom(json['banner']),
      title: _candidateFrom(json['title']),
      about: _candidateFrom(json['about']),
      location: _candidateFrom(json['location']),
      suggestedCompany: (json['suggestedCompany'] as String? ?? '').trim(),
      companyCandidates: companies is List
          ? companies
                .whereType<Map>()
                .map(
                  (row) => EnrichmentCandidate.fromJson(
                    Map<String, dynamic>.from(row),
                  ),
                )
                .toList()
          : const [],
    );
  }
}

bool contactIsCardScan(String source) =>
    source == 'business_card' || source == 'event_badge';

String? _nonEmpty(dynamic value) {
  final text = (value as String?)?.trim();
  if (text == null || text.isEmpty) return null;
  return text;
}

String? _cardImagePathFromJson(Map<String, dynamic> json) {
  final stored = _nonEmpty(json['cardImagePath']);
  if (stored != null) return stored;
  final source = (json['source'] as String? ?? '').trim();
  if (contactIsCardScan(source)) return _nonEmpty(json['photoPath']);
  return null;
}

String? _photoPathFromJson(Map<String, dynamic> json) {
  final photo = _nonEmpty(json['photoPath']);
  final card = _cardImagePathFromJson(json);
  if (photo == null) return null;
  if (photo == card) return null;
  return photo;
}

class SavedContact {
  const SavedContact({
    required this.id,
    required this.name,
    required this.phone,
    required this.email,
    required this.company,
    required this.title,
    required this.note,
    required this.source,
    required this.createdAt,
    this.about = '',
    this.location = '',
    this.photoPath,
    this.cardImagePath,
    this.audioPath,
    this.website = '',
    this.linkedinUrl = '',
    this.country = 'NA',
    this.logoPath,
    this.logoUrl = '',
    this.bannerPath,
    this.bannerUrl = '',
    this.photoUrl = '',
    this.enrichmentStatus = 'idle',
    this.enrichmentStage = '',
    this.enrichment = const ContactEnrichment(),
    this.tags = const [],
    this.peerProfileId = '',
  });

  final String id;
  final String name;
  final String phone;
  final String email;
  final String company;
  final String title;
  final String note;
  final String about;
  final String location;
  final String source;
  final DateTime createdAt;
  final String? photoPath;
  final String? cardImagePath;
  final String? audioPath;
  final String website;
  final String linkedinUrl;
  final String country;
  final String? logoPath;
  final String logoUrl;
  final String? bannerPath;
  final String bannerUrl;
  final String photoUrl;
  final String enrichmentStatus;
  final String enrichmentStage;
  final ContactEnrichment enrichment;
  final List<String> tags;
  final String peerProfileId;

  String get displayName {
    final trimmed = name.trim();
    if (trimmed.isNotEmpty) return trimmed;
    return 'Unnamed contact';
  }

  String get initials {
    final parts = displayName
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .take(2)
        .toList();
    if (parts.isEmpty) return '?';
    return parts.map((p) => p[0].toUpperCase()).join();
  }

  String get whatsappNumber {
    final digits = phone.replaceAll(RegExp(r'[^\d+]'), '');
    return digits;
  }

  String get shortAbout {
    final text = about.trim();
    if (text.length <= 160) return text;
    return '${text.substring(0, 157).trimRight()}…';
  }

  bool get needsEnrichmentReview =>
      enrichmentStatus == 'enriching' ||
      enrichmentStatus == 'ready' ||
      enrichmentStatus == 'failed';

  String get sourceLabel {
    switch (source) {
      case 'qr':
        return 'QR code';
      case 'business_card':
        return 'Business card';
      case 'event_badge':
        return 'Event badge';
      case 'event':
        return 'Event';
      case 'note':
        return 'Note';
      case 'phonebook':
        return 'Phone book';
      case 'manual':
        return 'Manual';
      default:
        return 'Contact';
    }
  }

  SavedContact copyWith({
    String? name,
    String? phone,
    String? email,
    String? company,
    String? title,
    String? note,
    String? about,
    String? location,
    String? source,
    String? photoPath,
    String? cardImagePath,
    String? audioPath,
    String? website,
    String? linkedinUrl,
    String? country,
    String? logoPath,
    String? logoUrl,
    String? bannerPath,
    String? bannerUrl,
    String? photoUrl,
    String? enrichmentStatus,
    String? enrichmentStage,
    ContactEnrichment? enrichment,
    List<String>? tags,
    String? peerProfileId,
    bool clearPhoto = false,
    bool clearCardImage = false,
    bool clearAudio = false,
    bool clearLogo = false,
    bool clearBanner = false,
    bool clearPhotoUrl = false,
    bool clearLogoUrl = false,
    bool clearBannerUrl = false,
  }) {
    return SavedContact(
      id: id,
      name: name ?? this.name,
      phone: phone ?? this.phone,
      email: email ?? this.email,
      company: company ?? this.company,
      title: title ?? this.title,
      note: note ?? this.note,
      about: about ?? this.about,
      location: location ?? this.location,
      source: source ?? this.source,
      createdAt: createdAt,
      photoPath: clearPhoto ? null : (photoPath ?? this.photoPath),
      cardImagePath: clearCardImage
          ? null
          : (cardImagePath ?? this.cardImagePath),
      audioPath: clearAudio ? null : (audioPath ?? this.audioPath),
      website: website ?? this.website,
      linkedinUrl: linkedinUrl ?? this.linkedinUrl,
      country: country ?? this.country,
      logoPath: clearLogo ? null : (logoPath ?? this.logoPath),
      logoUrl: clearLogoUrl ? '' : (logoUrl ?? this.logoUrl),
      bannerPath: clearBanner ? null : (bannerPath ?? this.bannerPath),
      bannerUrl: clearBannerUrl ? '' : (bannerUrl ?? this.bannerUrl),
      photoUrl: clearPhotoUrl ? '' : (photoUrl ?? this.photoUrl),
      enrichmentStatus: enrichmentStatus ?? this.enrichmentStatus,
      enrichmentStage: enrichmentStage ?? this.enrichmentStage,
      enrichment: enrichment ?? this.enrichment,
      tags: tags ?? this.tags,
      peerProfileId: peerProfileId ?? this.peerProfileId,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'name': name,
      'phone': phone,
      'email': email,
      'company': company,
      'title': title,
      'note': note,
      'about': about,
      'location': location,
      'source': source,
      'createdAt': createdAt.toUtc().toIso8601String(),
      'photoPath': photoPath,
      'cardImagePath': cardImagePath,
      'audioPath': audioPath,
      'website': website,
      'linkedinUrl': linkedinUrl,
      'country': country,
      'logoPath': logoPath,
      'logoUrl': logoUrl,
      'bannerPath': bannerPath,
      'bannerUrl': bannerUrl,
      'photoUrl': photoUrl,
      'enrichmentStatus': enrichmentStatus,
      'enrichmentStage': enrichmentStage,
      'enrichment': enrichment.toJson(),
      'tags': tags,
      'peerProfileId': peerProfileId,
    };
  }

  factory SavedContact.fromJson(Map<String, dynamic> json) {
    return SavedContact(
      id: (json['id'] as String? ?? '').trim(),
      name: (json['name'] as String? ?? '').trim(),
      phone: (json['phone'] as String? ?? '').trim(),
      email: (json['email'] as String? ?? '').trim(),
      company: (json['company'] as String? ?? '').trim(),
      title: (json['title'] as String? ?? '').trim(),
      note: (json['note'] as String? ?? '').trim(),
      about: (json['about'] as String? ?? '').trim(),
      location: (json['location'] as String? ?? json['address'] as String? ?? '')
          .trim(),
      source: (json['source'] as String? ?? 'manual').trim(),
      createdAt:
          DateTime.tryParse(json['createdAt'] as String? ?? '') ??
          DateTime.now(),
      photoPath: _photoPathFromJson(json),
      cardImagePath: _cardImagePathFromJson(json),
      audioPath: (json['audioPath'] as String?)?.trim(),
      website: (json['website'] as String? ?? '').trim(),
      linkedinUrl: (json['linkedinUrl'] as String? ?? '').trim(),
      country: (json['country'] as String? ?? 'NA').trim().isEmpty
          ? 'NA'
          : (json['country'] as String? ?? 'NA').trim(),
      logoPath: (json['logoPath'] as String?)?.trim(),
      logoUrl: (json['logoUrl'] as String? ?? '').trim(),
      bannerPath: (json['bannerPath'] as String?)?.trim(),
      bannerUrl: (json['bannerUrl'] as String? ?? '').trim(),
      photoUrl: (json['photoUrl'] as String? ?? '').trim(),
      enrichmentStatus: (json['enrichmentStatus'] as String? ?? 'idle').trim(),
      enrichmentStage: (json['enrichmentStage'] as String? ?? '').trim(),
      enrichment: ContactEnrichment.fromJson(
        json['enrichment'] is Map
            ? Map<String, dynamic>.from(json['enrichment'] as Map)
            : null,
      ),
      tags: (json['tags'] as List? ?? [])
          .map((item) => item.toString().trim())
          .where((item) => item.isNotEmpty)
          .toList(),
      peerProfileId:
          (json['peerProfileId'] as String? ??
                  json['peer_profile_id'] as String? ??
                  '')
              .trim(),
    );
  }
}

class QrPayload {
  const QrPayload({
    required this.raw,
    required this.isVcard,
    required this.isUrl,
    required this.isLaunchable,
    required this.name,
    required this.phone,
    required this.email,
    required this.company,
    required this.title,
    required this.note,
    this.launchUri,
  });

  final String raw;
  final bool isVcard;
  final bool isUrl;
  final bool isLaunchable;
  final String name;
  final String phone;
  final String email;
  final String company;
  final String title;
  final String note;
  final Uri? launchUri;

  Uri? get uri => launchUri;
}

const _kLaunchableSchemes = {
  'http',
  'https',
  'mailto',
  'tel',
  'sms',
  'smsto',
  'geo',
  'whatsapp',
  'intent',
};

Uri? _normalizeLaunchUri(String text) {
  final trimmed = text.trim();
  if (trimmed.isEmpty) return null;
  final parsed = Uri.tryParse(trimmed);
  if (parsed != null &&
      parsed.hasScheme &&
      _kLaunchableSchemes.contains(parsed.scheme.toLowerCase())) {
    return parsed;
  }
  // Bare domain / www host → https
  final bare = RegExp(
    r'^(?:www\.)?[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?(?:\.[a-z0-9](?:[a-z0-9-]{0,61}[a-z0-9])?)+(?:[/?#].*)?$',
    caseSensitive: false,
  );
  if (bare.hasMatch(trimmed) && !trimmed.contains(' ')) {
    return Uri.tryParse(
      trimmed.toLowerCase().startsWith('http') ? trimmed : 'https://$trimmed',
    );
  }
  return null;
}

QrPayload parseQrPayload(String raw) {
  final text = raw.trim();
  if (text.toUpperCase().contains('BEGIN:VCARD')) {
    final fields = <String, String>{};
    for (final line in text.split(RegExp(r'\r?\n'))) {
      final separator = line.indexOf(':');
      if (separator <= 0) continue;
      final key = line.substring(0, separator).split(';').first.toUpperCase();
      final value = line
          .substring(separator + 1)
          .replaceAll(r'\n', '\n')
          .replaceAll(r'\,', ',')
          .trim();
      fields.putIfAbsent(key, () => value);
    }
    final phone = fields['TEL'] ?? '';
    final email = fields['EMAIL'] ?? '';
    final launch = phone.trim().isNotEmpty
        ? Uri.tryParse(
            phone.trim().toLowerCase().startsWith('tel:')
                ? phone.trim()
                : 'tel:${phone.trim()}',
          )
        : (email.trim().isNotEmpty
              ? Uri.tryParse(
                  email.trim().toLowerCase().startsWith('mailto:')
                      ? email.trim()
                      : 'mailto:${email.trim()}',
                )
              : null);
    return QrPayload(
      raw: text,
      isVcard: true,
      isUrl: false,
      isLaunchable: launch != null,
      launchUri: launch,
      name: fields['FN'] ?? '',
      phone: phone,
      email: email,
      company: fields['ORG'] ?? '',
      title: fields['TITLE'] ?? '',
      note: '',
    );
  }

  final launch = _normalizeLaunchUri(text);
  final isUrl =
      launch != null &&
      (launch.scheme == 'http' || launch.scheme == 'https');
  final firstLine = text.split(RegExp(r'\r?\n')).first.trim();
  return QrPayload(
    raw: text,
    isVcard: false,
    isUrl: isUrl,
    isLaunchable: launch != null,
    launchUri: launch,
    name: isUrl || launch != null ? '' : firstLine,
    phone: '',
    email: '',
    company: '',
    title: '',
    note: text,
  );
}
