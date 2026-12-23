class SavedNote {
  const SavedNote({
    required this.id,
    required this.title,
    required this.contactIds,
    required this.status,
    required this.createdAt,
    this.kind = 'voice',
    this.body = '',
    this.audioPath,
    this.durationMs = 0,
    this.amplitude = const [],
    this.transcript = '',
    this.summary = '',
    this.insights = const [],
    this.meetingId = '',
    this.sessionId = '',
    this.authToken = '',
    this.error = '',
    this.uploaded = false,
    this.titleEdited = false,
    this.summaryEdited = false,
    this.insightsEdited = false,
    this.speakersStale = false,
    this.tags = const [],
  });

  final String id;
  final String title;
  final List<String> contactIds;
  final String status;
  final DateTime createdAt;

  /// `text` = typed note; `voice` = AI voice note.
  final String kind;
  final String body;
  final String? audioPath;
  final int durationMs;
  final List<double> amplitude;
  final String transcript;
  final String summary;
  final List<String> insights;
  final String meetingId;
  final String sessionId;
  final String authToken;
  final String error;
  final bool uploaded;
  final bool titleEdited;
  final bool summaryEdited;
  final bool insightsEdited;
  final bool speakersStale;
  final List<String> tags;

  bool get isTextNote => kind == 'text';
  bool get isVoiceNote => !isTextNote;
  bool get isReady => status == 'ready';
  bool get isProcessing =>
      status == 'processing' ||
      status == 'transcribing' ||
      status == 'summarizing' ||
      status == 'uploading';
  bool get isPending => status == 'pending';
  bool get isError => status == 'error';

  static bool usableTitle(String value) {
    final current = value.replaceAll(RegExp(r'\s+'), ' ').trim();
    if (current.isEmpty) return false;
    final lower = current.toLowerCase().replaceAll(RegExp(r'[:.]+$'), '');
    if (lower == 'new note' ||
        lower == 'summary' ||
        lower == 'title' ||
        lower == 'voice note') {
      return false;
    }
    if (RegExp(r"^(here is|here's|here’s) a summary\b").hasMatch(lower)) {
      return false;
    }
    if (RegExp(r"^(i cannot|i can't|i can’t|unfortunately)\b").hasMatch(lower)) {
      return false;
    }
    if (RegExp(r'^no (information|input|speech|voice note)\b').hasMatch(lower)) {
      return false;
    }
    return current.split(' ').length <= 8;
  }

  String get displayTitle {
    final current = title.trim();
    if (titleEdited) return current.isEmpty ? 'New note' : current;
    if (usableTitle(current)) return current;
    final source = summary.trim().isNotEmpty
        ? summary.trim()
        : transcript.trim();
    if (source.isEmpty) return current.isEmpty ? 'New note' : current;
    final words = source.replaceAll(RegExp(r'\s+'), ' ').split(' ');
    final generated = words.take(6).join(' ').trim();
    return generated.isEmpty
        ? (current.isEmpty ? 'New note' : current)
        : generated;
  }

  String? get activityLabel {
    switch (status) {
      case 'recording':
        return 'Recording';
      case 'pending':
      case 'uploading':
        return 'Processing';
      case 'processing':
      case 'transcribing':
        return 'Transcribing';
      case 'summarizing':
        return 'Summarizing';
      default:
        return null;
    }
  }

  SavedNote copyWith({
    String? title,
    List<String>? contactIds,
    String? status,
    DateTime? createdAt,
    String? kind,
    String? body,
    String? audioPath,
    int? durationMs,
    List<double>? amplitude,
    String? transcript,
    String? summary,
    List<String>? insights,
    String? meetingId,
    String? sessionId,
    String? authToken,
    String? error,
    bool? uploaded,
    bool? titleEdited,
    bool? summaryEdited,
    bool? insightsEdited,
    bool? speakersStale,
    List<String>? tags,
    bool clearAudio = false,
  }) {
    return SavedNote(
      id: id,
      title: title ?? this.title,
      contactIds: contactIds ?? this.contactIds,
      status: status ?? this.status,
      createdAt: createdAt ?? this.createdAt,
      kind: kind ?? this.kind,
      body: body ?? this.body,
      audioPath: clearAudio ? null : (audioPath ?? this.audioPath),
      durationMs: durationMs ?? this.durationMs,
      amplitude: amplitude ?? this.amplitude,
      transcript: transcript ?? this.transcript,
      summary: summary ?? this.summary,
      insights: insights ?? this.insights,
      meetingId: meetingId ?? this.meetingId,
      sessionId: sessionId ?? this.sessionId,
      authToken: authToken ?? this.authToken,
      error: error ?? this.error,
      uploaded: uploaded ?? this.uploaded,
      titleEdited: titleEdited ?? this.titleEdited,
      summaryEdited: summaryEdited ?? this.summaryEdited,
      insightsEdited: insightsEdited ?? this.insightsEdited,
      speakersStale: speakersStale ?? this.speakersStale,
      tags: tags ?? this.tags,
    );
  }

  Map<String, dynamic> toJson() {
    return {
      'id': id,
      'title': title,
      'contactIds': contactIds,
      'status': status,
      'kind': kind,
      'body': body,
      'createdAt': createdAt.toUtc().toIso8601String(),
      'audioPath': audioPath,
      'durationMs': durationMs,
      'amplitude': amplitude,
      'transcript': transcript,
      'summary': summary,
      'insights': insights,
      'meetingId': meetingId,
      'sessionId': sessionId,
      'authToken': authToken,
      'error': error,
      'uploaded': uploaded,
      'titleEdited': titleEdited,
      'summaryEdited': summaryEdited,
      'insightsEdited': insightsEdited,
      'speakersStale': speakersStale,
      'tags': tags,
    };
  }

  factory SavedNote.fromJson(Map<String, dynamic> json) {
    final rawKind = (json['kind'] as String? ?? '').trim();
    final kind = rawKind == 'text' || rawKind == 'voice'
        ? rawKind
        : ((json['audioPath'] as String?)?.trim().isNotEmpty == true
              ? 'voice'
              : (json['status'] as String? ?? '') == 'ready' &&
                    (json['transcript'] as String? ?? '').isEmpty &&
                    (json['summary'] as String? ?? '').isEmpty
              ? 'text'
              : 'voice');
    return SavedNote(
      id: (json['id'] as String? ?? '').trim(),
      title: (json['title'] as String? ?? 'New note').trim().isEmpty
          ? 'New note'
          : (json['title'] as String).trim(),
      contactIds: (json['contactIds'] as List? ?? [])
          .map((item) => item.toString())
          .where((item) => item.isNotEmpty)
          .toList(),
      status: (json['status'] as String? ?? 'ready').trim(),
      kind: kind,
      body: (json['body'] as String? ?? '').trim(),
      createdAt:
          DateTime.tryParse(json['createdAt'] as String? ?? '') ??
          DateTime.now(),
      audioPath: (json['audioPath'] as String?)?.trim(),
      durationMs: (json['durationMs'] as num?)?.toInt() ?? 0,
      amplitude: (json['amplitude'] as List? ?? [])
          .map((item) => (item as num).toDouble())
          .toList(),
      transcript: json['transcript'] as String? ?? '',
      summary: json['summary'] as String? ?? '',
      insights: (json['insights'] as List? ?? [])
          .map((item) => item.toString())
          .toList(),
      meetingId: json['meetingId'] as String? ?? '',
      sessionId: json['sessionId'] as String? ?? '',
      authToken: json['authToken'] as String? ?? '',
      error: json['error'] as String? ?? '',
      uploaded: json['uploaded'] == true,
      titleEdited: json['titleEdited'] == true,
      summaryEdited: json['summaryEdited'] == true,
      insightsEdited: json['insightsEdited'] == true,
      speakersStale: json['speakersStale'] == true,
      tags: (json['tags'] as List? ?? [])
          .map((item) => item.toString().trim())
          .where((item) => item.isNotEmpty)
          .toList(),
    );
  }
}
