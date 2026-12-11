import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:path_provider/path_provider.dart';

import '../contacts/contact_store.dart';
import 'saved_note.dart';

class NoteStore extends ChangeNotifier {
  NoteStore({Directory? directory}) : _directory = directory;

  static final NoteStore instance = NoteStore();

  final Directory? _directory;
  final List<SavedNote> _notes = [];
  bool _loaded = false;

  List<SavedNote> get notes => List.unmodifiable(_notes);

  SavedNote? find(String id) {
    for (final note in _notes) {
      if (note.id == id) return note;
    }
    return null;
  }

  Future<void> ensureLoaded() async {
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
      _loaded = true;
    }
    await _releaseStuckNotes();
    notifyListeners();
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
        status: note.audioPath == null || note.audioPath!.isEmpty ? 'error' : 'ready',
        error:
            'Transcript unavailable. Cloud transcription was not connected when this was recorded. You can still play the audio.',
      );
      changed = true;
    }
    if (changed) await _write();
  }

  Future<SavedNote> create({String title = 'New note'}) async {
    await ensureLoaded();
    final note = SavedNote(
      id: DateTime.now().microsecondsSinceEpoch.toString(),
      title: title,
      contactIds: const [],
      status: 'recording',
      createdAt: DateTime.now(),
    );
    _notes.insert(0, note);
    await _write();
    notifyListeners();
    return note;
  }

  Future<void> update(SavedNote note) async {
    await ensureLoaded();
    final index = _notes.indexWhere((item) => item.id == note.id);
    if (index < 0) {
      _notes.insert(0, note);
    } else {
      _notes[index] = note;
    }
    await _write();
    notifyListeners();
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
    final current = find(id);
    _notes.removeWhere((item) => item.id == id);
    await _write();
    final path = current?.audioPath ?? '';
    if (path.isNotEmpty) {
      try {
        final file = File(path);
        if (await file.exists()) await file.delete();
      } catch (_) {}
    }
    notifyListeners();
  }

  Future<Directory> _root() async {
    final override = _directory;
    if (override != null) {
      if (!await override.exists()) await override.create(recursive: true);
      return override;
    }
    final base = await getApplicationDocumentsDirectory();
    final dir = Directory('${base.path}/tapna_notes');
    if (!await dir.exists()) await dir.create(recursive: true);
    return dir;
  }

  Future<File> _file() async {
    final root = await _root();
    return File('${root.path}/notes.json');
  }

  Future<void> _write() async {
    final file = await _file();
    await file.writeAsString(
      jsonEncode({'notes': _notes.map((item) => item.toJson()).toList()}),
    );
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
