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
    if (_running) return;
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
    }
  }

  bool _needsUpload(SavedNote note, {required bool retryErrors}) {
    final path = note.audioPath ?? '';
    if (path.isEmpty || !File(path).existsSync()) return false;
    if (note.transcript.trim().isNotEmpty) return false;
    if (note.isPending) return true;
    if (!retryErrors) return false;
    return note.isError ||
        note.isProcessing ||
        (note.isReady && note.transcript.trim().isEmpty);
  }

  Future<void> _upload(SavedNote note) async {
    final path = note.audioPath ?? '';
    final remote = await _api.upload(
      noteId: note.id,
      title: note.title,
      audioPath: path,
      durationMs: note.durationMs,
      contacts: _contactNames(note),
    );
    await _apply(note, remote, uploaded: true);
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
        summary: remote['summary'] as String? ?? note.summary,
        insights: insights.isEmpty ? note.insights : insights,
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
