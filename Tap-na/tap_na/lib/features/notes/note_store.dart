import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:path_provider/path_provider.dart';

import '../contacts/contact_store.dart';
import 'note_recording_session.dart';
import 'saved_note.dart';

class NoteStore extends ChangeNotifier {
  NoteStore({Directory? directory}) : _directory = directory;

  static final NoteStore instance = NoteStore();

  final Directory? _directory;
  final List<SavedNote> _notes = [];
  bool _loaded = false;
  bool _notifyScheduled = false;
  String _profileId = '';

  void _safeNotify() {
    if (_notifyScheduled) return;
    _notifyScheduled = true;
    final phase = SchedulerBinding.instance.schedulerPhase;
    final defer =
        phase == SchedulerPhase.transientCallbacks ||
        phase == SchedulerPhase.midFrameMicrotasks ||
        phase == SchedulerPhase.persistentCallbacks;
    void fire() {
      _notifyScheduled = false;
      notifyListeners();
    }

    if (defer) {
      WidgetsBinding.instance.addPostFrameCallback((_) => fire());
    } else {
      scheduleMicrotask(fire);
    }
  }

  List<SavedNote> get notes {
    final copy = List<SavedNote>.from(_notes)
      ..sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return List.unmodifiable(copy);
  }

  SavedNote? find(String id) {
    for (final note in _notes) {
      if (note.id == id) return note;
    }
    return null;
  }

  Future<void> bindProfile(String profileId) async {
    if (_directory != null) {
      await ensureLoaded();
      return;
    }
    final next = profileId.trim();
    if (_loaded && _profileId == next) return;
    _profileId = next;
    _loaded = false;
    _notes.clear();
    if (next.isEmpty) {
      _safeNotify();
      return;
    }
    await ensureLoaded();
  }

  Future<void> ensureLoaded() async {
    if (_directory == null && _profileId.isEmpty) {
      _loaded = true;
      _safeNotify();
      return;
    }
    if (!_loaded) {
      final file = await _file();
      if (await file.exists()) {
        try {
          final decoded = jsonDecode(await file.readAsString());
          final rows = decoded is Map ? decoded['notes'] : null;
          if (rows is List) {
            _notes
              ..clear()
              ..addAll(
                rows.whereType<Map>().map(
                  (row) => SavedNote.fromJson(Map<String, dynamic>.from(row)),
                ),
              );
          }
        } catch (_) {}
      }
      _notes.sort((a, b) => b.createdAt.compareTo(a.createdAt));
      var reset = false;
      for (var i = 0; i < _notes.length; i++) {
        final note = _notes[i];
        if (note.uploaded) continue;
        if (note.status != 'uploading' &&
            note.status != 'transcribing' &&
            note.status != 'summarizing') {
          continue;
        }
        _notes[i] = note.copyWith(status: 'pending', error: '');
        reset = true;
      }
      if (reset) await _write();
      _loaded = true;
    }
    await _releaseStuckNotes();
    _safeNotify();
  }

  Future<void> _releaseStuckNotes() async {
    var changed = false;
    final cutoff = DateTime.now().subtract(const Duration(minutes: 15));
    for (var i = 0; i < _notes.length; i++) {
      final note = _notes[i];
      if (!note.isProcessing || note.uploaded) continue;
      final hasMeeting = note.meetingId.trim().isNotEmpty;
      final stale = !note.createdAt.isAfter(cutoff);
      if (hasMeeting && !stale) continue;
      _notes[i] = note.copyWith(
        status: note.audioPath == null || note.audioPath!.isEmpty
            ? 'error'
            : 'ready',
        error:
            'Transcript unavailable. Cloud transcription was not connected when this was recorded. You can still play the audio.',
      );
      changed = true;
    }
    if (changed) await _write();
    // Drop abandoned drafts left at "recording" (crash, double-create, back-out).
    _purgeOrphanRecordings();
  }

  /// Removes voice drafts stuck on `recording` that are not the live session.
  Future<int> purgeOrphanRecordings({String? keepId}) async {
    await ensureLoaded();
    return _purgeOrphanRecordings(keepId: keepId);
  }

  int _purgeOrphanRecordings({String? keepId}) {
    final keep = (keepId ?? NoteRecordingSession.instance.note?.id ?? '')
        .trim();
    final orphans = _notes
        .where(
          (note) =>
              note.isVoiceNote &&
              note.status == 'recording' &&
              note.id != keep &&
              (note.audioPath == null || note.audioPath!.trim().isEmpty),
        )
        .map((note) => note.id)
        .toList();
    if (orphans.isEmpty) return 0;
    for (final id in orphans) {
      detach(id);
    }
    return orphans.length;
  }

  List<SavedNote> forContact(String contactId) {
    final id = contactId.trim();
    if (id.isEmpty) return const [];
    return _notes.where((note) => note.contactIds.contains(id)).toList();
  }

  Future<SavedNote> create({
    String title = 'New note',
    List<String> contactIds = const [],
    String status = 'recording',
    String kind = 'voice',
    String body = '',
  }) async {
    await ensureLoaded();
    final note = SavedNote(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      title: title,
      contactIds: contactIds
          .map((item) => item.trim())
          .where((item) => item.isNotEmpty)
          .toList(),
      status: status,
      kind: kind == 'text' ? 'text' : 'voice',
      body: body,
      createdAt: DateTime.now(),
    );
    _notes.insert(0, note);
    await _write();
    _safeNotify();
    return note;
  }

  Future<void> update(SavedNote note) async {
    await ensureLoaded();
    final index = _notes.indexWhere((item) => item.id == note.id);
    if (index < 0) {
      _notes.add(note);
    } else {
      _notes[index] = note;
    }
    _notes.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    await _write();
    _safeNotify();
  }

  Future<SavedNote?> attachAudioAndContacts({
    required String id,
    required String audioPath,
    required List<String> contactIds,
    required int durationMs,
    required List<double> amplitude,
    String status = 'processing',
    String error = '',
  }) async {
    await ensureLoaded();
    final current = find(id);
    if (current == null) return null;
    final copied = await _copyMedia(audioPath, 'note_$id');
    final next = current.copyWith(
      audioPath: copied,
      contactIds: contactIds,
      durationMs: durationMs,
      amplitude: amplitude,
      status: status,
      error: error,
    );
    await update(next);
    for (final contactId in contactIds) {
      if (copied != null) {
        await ContactStore.instance.attachAudio(contactId, copied);
      }
    }
    return next;
  }

  Future<void> delete(String id) async {
    await ensureLoaded();
    final current = detach(id);
    await purgeAudio(current?.audioPath);
  }

  SavedNote? detach(String id) {
    final index = _notes.indexWhere((item) => item.id == id);
    if (index < 0) return null;
    final note = _notes.removeAt(index);
    _safeNotify();
    _write();
    return note;
  }

  void restore(SavedNote note) {
    _notes.removeWhere((item) => item.id == note.id);
    _notes.add(note);
    _notes.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    _safeNotify();
    _write();
  }

  Future<void> purgeAudio(String? path) async {
    final value = path?.trim() ?? '';
    if (value.isEmpty) return;
    try {
      final file = File(value);
      if (await file.exists()) await file.delete();
    } catch (_) {}
  }

  String _safeTenant(String id) =>
      id.replaceAll(RegExp(r'[^A-Za-z0-9_-]'), '_');

  Future<Directory> _root() async {
    final override = _directory;
    if (override != null) {
      if (!await override.exists()) await override.create(recursive: true);
      return override;
    }
    final base = await getApplicationDocumentsDirectory();
    final tenant = _profileId.isEmpty ? 'unbound' : _safeTenant(_profileId);
    final dir = Directory('${base.path}/tapna_notes/$tenant');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  Future<File> _file() async {
    final root = await _root();
    return File('${root.path}/notes.json');
  }

  Future<void>? _writeChain;

  Future<void> _write() {
    final snapshot = _notes.map((item) => item.toJson()).toList();
    final next = (_writeChain ?? Future<void>.value()).then((_) async {
      try {
        final file = await _file();
        await file.writeAsString(jsonEncode({'notes': snapshot}));
      } catch (_) {}
    });
    _writeChain = next;
    return next;
  }

  Future<String?> writeRemoteAudio(String id, List<int> bytes) async {
    if (id.trim().isEmpty || bytes.isEmpty) return null;
    await ensureLoaded();
    final root = await _root();
    final media = Directory('${root.path}/media');
    if (!await media.exists()) await media.create(recursive: true);
    final dest = File('${media.path}/note_${id.trim()}.m4a');
    await dest.writeAsBytes(bytes, flush: true);
    final current = find(id);
    if (current != null) {
      await update(current.copyWith(audioPath: dest.path));
    }
    return dest.path;
  }

  Future<String?> _copyMedia(String? sourcePath, String name) async {
    final path = sourcePath?.trim() ?? '';
    if (path.isEmpty) return null;
    final source = File(path);
    if (!await source.exists()) return path;
    final root = await _root();
    final media = Directory('${root.path}/media');
    if (!await media.exists()) await media.create(recursive: true);
    final dot = path.lastIndexOf('.');
    final slash = path.lastIndexOf(Platform.pathSeparator);
    final ext = dot > slash ? path.substring(dot) : '';
    final dest = File('${media.path}/$name$ext');
    if (source.absolute.path == dest.absolute.path) return dest.path;
    await source.copy(dest.path);
    return dest.path;
  }
}
