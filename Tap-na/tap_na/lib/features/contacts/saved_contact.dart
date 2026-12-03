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
    this.photoPath,
    this.audioPath,
  });

  final String id;
  final String name;
  final String phone;
  final String email;
  final String company;
  final String title;
  final String note;
  final String source;
  final DateTime createdAt;
  final String? photoPath;
  final String? audioPath;

  String get displayName {
    final trimmed = name.trim();
    if (trimmed.isNotEmpty) return trimmed;
    return 'Unnamed contact';
  }

  String get sourceLabel {
    switch (source) {
      case 'qr':
        return 'QR code';
      case 'business_card':
        return 'Business card';
      case 'event_badge':
        return 'Event badge';
      case 'note':
        return 'Note';
      case 'phonebook':
        return 'Phone book';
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
    String? source,
    String? photoPath,
    String? audioPath,
    bool clearPhoto = false,
    bool clearAudio = false,
  }) {
    return SavedContact(
      id: id,
      name: name ?? this.name,
      phone: phone ?? this.phone,
      email: email ?? this.email,
      company: company ?? this.company,
      title: title ?? this.title,
      note: note ?? this.note,
      source: source ?? this.source,
      createdAt: createdAt,
      photoPath: clearPhoto ? null : (photoPath ?? this.photoPath),
      audioPath: clearAudio ? null : (audioPath ?? this.audioPath),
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
      'source': source,
      'createdAt': createdAt.toUtc().toIso8601String(),
      'photoPath': photoPath,
      'audioPath': audioPath,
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
      source: (json['source'] as String? ?? 'manual').trim(),
      createdAt:
          DateTime.tryParse(json['createdAt'] as String? ?? '') ?? DateTime.now(),
      photoPath: (json['photoPath'] as String?)?.trim(),
      audioPath: (json['audioPath'] as String?)?.trim(),
    );
  }
}

class QrPayload {
  const QrPayload({
    required this.raw,
    required this.isVcard,
    required this.isUrl,
    required this.name,
    required this.phone,
    required this.email,
    required this.company,
    required this.title,
    required this.note,
  });

  final String raw;
  final bool isVcard;
  final bool isUrl;
  final String name;
  final String phone;
  final String email;
  final String company;
  final String title;
  final String note;

  Uri? get uri => isUrl ? Uri.tryParse(raw.trim()) : null;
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
    return QrPayload(
      raw: text,
      isVcard: true,
      isUrl: false,
      name: fields['FN'] ?? '',
      phone: fields['TEL'] ?? '',
      email: fields['EMAIL'] ?? '',
      company: fields['ORG'] ?? '',
      title: fields['TITLE'] ?? '',
      note: '',
    );
  }

  final uri = Uri.tryParse(text);
  final isUrl = uri != null &&
      uri.hasScheme &&
      (uri.scheme == 'http' || uri.scheme == 'https');
  final firstLine = text.split(RegExp(r'\r?\n')).first.trim();
  return QrPayload(
    raw: text,
    isVcard: false,
    isUrl: isUrl,
    name: isUrl ? '' : firstLine,
    phone: '',
    email: '',
    company: '',
    title: '',
    note: text,
  );
}
