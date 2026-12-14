import 'dart:async';

import 'package:flutter/scheduler.dart';
import 'package:flutter/widgets.dart';
import 'package:record/record.dart';

import '../contacts/contact_store.dart';
import '../contacts/saved_contact.dart';
import 'note_store.dart';
import 'note_sync.dart';
import 'saved_note.dart';

class NoteRecordingSession extends ChangeNotifier {
  NoteRecordingSession._();
  static final instance = NoteRecordingSession._();

  final _recorder = AudioRecorder();
  final _levels = <double>[];
  final _linked = <SavedContact>[];
  final levelsListenable = ValueNotifier<List<double>>(const []);

  Timer? _ticker;
  Timer? _amp;
  DateTime? _started;
  SavedNote? _note;
  String _title = 'New note';
  Duration _elapsed = Duration.zero;
  bool _paused = false;
  bool _busy = false;
  String? _error;
  bool _ampBusy = false;
  bool _notifyScheduled = false;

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

  bool get isActive => _note != null;
  SavedNote? get note => _note;
  String get title => _title;
  List<SavedContact> get linked => List.unmodifiable(_linked);
  List<double> get levels => List.unmodifiable(_levels);
  Duration get elapsed => _elapsed;
  bool get paused => _paused;
  bool get busy => _busy;
  String? get error => _error;

  String get clock {
    final minutes = _elapsed.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = _elapsed.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }

  /// Returns false when another note is already capturing (caller should drop the draft).
  Future<bool> start(SavedNote note) async {
    if (_note != null) {
      if (_note!.id == note.id) return true;
      return false;
    }
    _note = note;
    _title = note.title.trim().isEmpty ? 'New note' : note.title;
    _linked
      ..clear()
      ..addAll(
        ContactStore.instance.contacts.where(
          (contact) => note.contactIds.contains(contact.id),
        ),
      );
    _levels.clear();
    levelsListenable.value = const [];
    _elapsed = Duration.zero;
    _paused = false;
    _busy = false;
    _error = null;
    _safeNotify();
    await ContactStore.instance.ensureLoaded();
    await _beginCapture();
    return _note?.id == note.id;
  }

  Future<void> _beginCapture() async {
    final note = _note;
    if (note == null) return;
    final allowed = await _recorder.hasPermission();
    if (!allowed) {
      _error = 'Microphone permission is needed to record.';
      _safeNotify();
      return;
    }
    try {
      final media = await ContactStore.instance.mediaDirectory();
      final path = '${media.path}/note_${note.id}.m4a';
      await _recorder.start(
        const RecordConfig(encoder: AudioEncoder.aacLc),
        path: path,
      );
      _started = DateTime.now();
      _ticker?.cancel();
      _amp?.cancel();
      _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
        if (_paused || _started == null || _note == null) return;
        _elapsed = DateTime.now().difference(_started!);
        _safeNotify();
      });
      _amp = Timer.periodic(const Duration(milliseconds: 100), (_) async {
        if (_paused || _note == null || _ampBusy) return;
        _ampBusy = true;
        try {
          final amp = await _recorder.getAmplitude();
          final current = amp.current;
          final max = amp.max == 0 ? -40 : amp.max;
          final norm = ((current - max) / 40 + 1).clamp(0.0, 1.0);
          _levels.add(norm);
          if (_levels.length > 42) _levels.removeAt(0);
          // Waveform-only updates — do not rebuild the notes list.
          levelsListenable.value = List<double>.from(_levels);
        } catch (_) {
        } finally {
          _ampBusy = false;
        }
      });
      _safeNotify();
    } catch (_) {
      _error = 'Could not start recording.';
      _safeNotify();
    }
  }

  void setTitle(String value) {
    if (_title == value) return;
    _title = value;
  }

  void setLinked(List<SavedContact> contacts) {
    _linked
      ..clear()
      ..addAll(contacts);
    _safeNotify();
  }

  void removeLinked(SavedContact contact) {
    _linked.remove(contact);
    _safeNotify();
  }

  Future<void> togglePause() async {
    if (_note == null || _busy) return;
    final next = !_paused;
    _paused = next;
    _safeNotify();
    try {
      if (next) {
        await _recorder.pause();
      } else {
        await _recorder.resume();
        _started = DateTime.now().subtract(_elapsed);
      }
    } catch (_) {
      _paused = !next;
      _safeNotify();
    }
  }

  Future<bool> stop() async {
    if (_note == null || _busy) return false;
    _busy = true;
    _safeNotify();
    final note = _note!;
    try {
      final path = await _recorder.stop();
      _ticker?.cancel();
      _amp?.cancel();
      _ticker = null;
      _amp = null;
      final ids = _linked.map((item) => item.id).toList();
      final title = _title.trim().isEmpty ? 'New note' : _title.trim();
      if (path != null && path.isNotEmpty) {
        await NoteStore.instance.update(note.copyWith(title: title));
        await NoteStore.instance.attachAudioAndContacts(
          id: note.id,
          audioPath: path,
          contactIds: ids,
          durationMs: _elapsed.inMilliseconds,
          amplitude: List<double>.from(_levels),
          status: 'pending',
          error: '',
        );
      } else {
        // No file → do not leave a forever-"Recording" draft.
        await NoteStore.instance.delete(note.id);
        _clear();
        await NoteStore.instance.purgeOrphanRecordings();
        _error = 'Recording was empty and was discarded.';
        _safeNotify();
        return false;
      }
      _clear();
      await NoteStore.instance.purgeOrphanRecordings();
      unawaited(NoteSync.instance.flush(retryErrors: true));
      return true;
    } catch (_) {
      _error = 'Could not save the recording.';
      _busy = false;
      _safeNotify();
      return false;
    }
  }

  void _clear() {
    _ticker?.cancel();
    _amp?.cancel();
    _ticker = null;
    _amp = null;
    _started = null;
    _note = null;
    _title = 'New note';
    _linked.clear();
    _levels.clear();
    levelsListenable.value = const [];
    _elapsed = Duration.zero;
    _paused = false;
    _busy = false;
    _error = null;
    _safeNotify();
  }
}
