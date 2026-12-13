import 'dart:async';
import 'dart:io';

import '../../core/services/connectivity_service.dart';
import '../../core/services/session_service.dart';
import '../contacts/contact_store.dart';
import 'note_store.dart';
import 'notes_api.dart';
import 'saved_note.dart';

class NoteSync {
  NoteSync({
    NotesApi? api,
    ConnectivityService? connectivity,
    SessionService? session,
  }) : _api = api ?? NotesApi(),
       _connectivity = connectivity ?? ConnectivityService(),
       _session = session ?? SessionService();

  static final NoteSync instance = NoteSync();

  final NotesApi _api;
  final ConnectivityService _connectivity;
  final SessionService _session;
  bool _running = false;
  bool _queued = false;
  bool _queuedRetry = false;
  Timer? _timer;
  StreamSubscription<bool>? _onlineSub;

  void watch() {
    _onlineSub ??= _connectivity.onStatusChanged.listen((online) {
      if (online) flush(retryErrors: true);
    });
    _timer ??= Timer.periodic(const Duration(seconds: 8), (_) => flush());
    flush(retryErrors: true);
  }

  Future<void> flush({bool retryErrors = false}) async {
    if (_running) {
      _queued = true;
      if (retryErrors) _queuedRetry = true;
      return;
    }
    _running = true;
    try {
      await NoteStore.instance.ensureLoaded();
      await ContactStore.instance.ensureLoaded();
      final token = await _session.accessToken;
      if (token == null || token.isEmpty) return;
      if (!await _connectivity.hasConnection()) return;
      final notes = List<SavedNote>.from(NoteStore.instance.notes);
      for (final note in notes) {
        try {
          if (_needsUpload(note, retryErrors: retryErrors)) {
            await _upload(note);
          } else if (note.isProcessing && note.uploaded) {
            await _pull(note);
          }
          final latest = NoteStore.instance.find(note.id) ?? note;
          if (latest.speakersStale && latest.transcript.trim().isNotEmpty) {
            try {
              await _relabel(latest);
            } catch (_) {}
          }
        } on NotesApiException catch (error) {
          await NoteStore.instance.update(
            note.copyWith(status: 'error', error: error.message),
          );
        } catch (error) {
          await NoteStore.instance.update(
            note.copyWith(status: 'error', error: error.toString()),
          );
        }
      }
    } finally {
      _running = false;
      if (_queued) {
        final retry = _queuedRetry;
        _queued = false;
        _queuedRetry = false;
        await flush(retryErrors: retry);
      }
    }
  }

  bool _needsUpload(SavedNote note, {required bool retryErrors}) {
    if (note.isTextNote) return false;
    final path = note.audioPath ?? '';
    if (path.isEmpty || !File(path).existsSync()) return false;
    if (note.transcript.trim().isNotEmpty) return false;
    if (note.status == 'uploading' ||
        note.status == 'transcribing' ||
        note.status == 'summarizing') {
      return false;
    }
    if (note.isPending) return true;
    if (!retryErrors) return false;
    return note.isError ||
        note.isProcessing ||
        (note.isReady && note.transcript.trim().isEmpty);
  }

  Future<void> _upload(SavedNote note) async {
    final current = NoteStore.instance.find(note.id) ?? note;
    await NoteStore.instance.update(
      current.copyWith(status: 'uploading', error: ''),
    );
    final stopPolling = _watchRemote(note.id);
    try {
      final latest = NoteStore.instance.find(note.id) ?? current;
      final path = latest.audioPath ?? '';
      final remote = await _api.upload(
        noteId: latest.id,
        title: latest.title,
        audioPath: path,
        durationMs: latest.durationMs,
        contacts: _contactNames(latest),
      );
      stopPolling();
      final applied = NoteStore.instance.find(note.id) ?? latest;
      await _apply(applied, remote, uploaded: true);
    } finally {
      stopPolling();
    }
  }

  void Function() _watchRemote(String id) {
    var stopped = false;
    final timer = Timer.periodic(const Duration(seconds: 2), (_) async {
      if (stopped) return;
      try {
        final remote = await _api.fetch(id);
        if (stopped) return;
        final status = (remote['status'] ?? '').toString().trim();
        if (status != 'processing' &&
            status != 'transcribing' &&
            status != 'summarizing') {
          return;
        }
        final latest = NoteStore.instance.find(id);
        if (latest == null || latest.isReady || latest.isError) return;
        if (_statusRank(status) < _statusRank(latest.status)) return;
        await _apply(latest, remote, uploaded: latest.uploaded);
      } catch (_) {}
    });
    return () {
      stopped = true;
      timer.cancel();
    };
  }

  int _statusRank(String status) {
    switch (status) {
      case 'uploading':
        return 1;
      case 'processing':
        return 2;
      case 'transcribing':
        return 3;
      case 'summarizing':
        return 4;
      case 'ready':
        return 5;
      default:
        return 0;
    }
  }

  Future<void> _pull(SavedNote note) async {
    try {
      final remote = await _api.fetch(note.id);
      await _apply(note, remote, uploaded: true);
    } on NotesApiException catch (error) {
      if (error.message.toLowerCase().contains('not found')) {
        await NoteStore.instance.update(
          note.copyWith(uploaded: false, status: 'pending', error: ''),
        );
      }
    }
  }

  Future<void> _apply(
    SavedNote note,
    Map<String, dynamic> remote, {
    required bool uploaded,
  }) async {
    final status = (remote['status'] ?? 'processing').toString().trim();
    final insights = (remote['insights'] as List? ?? [])
        .map((item) => item.toString())
        .toList();
    final title = (remote['title'] as String?)?.trim() ?? '';
    await NoteStore.instance.update(
      note.copyWith(
        uploaded: uploaded,
        status: status.isEmpty ? 'processing' : status,
        title: note.titleEdited || title.isEmpty ? note.title : title,
        transcript: remote['transcript'] as String? ?? note.transcript,
        summary: note.summaryEdited
            ? note.summary
            : (remote['summary'] as String? ?? note.summary),
        insights: note.insightsEdited
            ? note.insights
            : (insights.isEmpty ? note.insights : insights),
        error: remote['error'] as String? ?? '',
      ),
    );
  }

  Future<void> _relabel(SavedNote note) async {
    final remote = await _api.relabel(note.id, _contactNames(note));
    final transcript = (remote['transcript'] as String?)?.trim() ?? '';
    if (transcript.isEmpty) return;
    await NoteStore.instance.update(
      note.copyWith(transcript: transcript, speakersStale: false),
    );
  }

  List<String> _contactNames(SavedNote note) {
    return ContactStore.instance.contacts
        .where((contact) => note.contactIds.contains(contact.id))
        .map((contact) => contact.displayName)
        .toList();
  }
}
