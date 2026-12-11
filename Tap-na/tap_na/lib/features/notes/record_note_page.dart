import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_lucide_animated/flutter_lucide_animated.dart' as lucide;
import 'package:record/record.dart';

import '../../core/app_constants.dart';
import '../../core/tap_icon.dart';
import '../contacts/contact_store.dart';
import '../contacts/saved_contact.dart';
import 'note_contacts.dart';
import 'note_store.dart';
import 'note_sync.dart';
import 'note_waveform.dart';
import 'saved_note.dart';

class RecordNotePage extends StatefulWidget {
  const RecordNotePage({super.key, required this.note});

  final SavedNote note;

  @override
  State<RecordNotePage> createState() => _RecordNotePageState();
}

class _RecordNotePageState extends State<RecordNotePage> {
  final _title = TextEditingController(text: 'New note');
  final _recorder = AudioRecorder();
  final _levels = <double>[];
  final _linked = <SavedContact>[];
  Timer? _ticker;
  Timer? _amp;
  DateTime? _started;
  Duration _elapsed = Duration.zero;
  bool _paused = false;
  bool _busy = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    _boot();
  }

  @override
  void dispose() {
    _ticker?.cancel();
    _amp?.cancel();
    _title.dispose();
    _recorder.dispose();
    super.dispose();
  }

  Future<void> _boot() async {
    await ContactStore.instance.ensureLoaded();
    await _startLocal();
  }

  Future<void> _startLocal() async {
    final allowed = await _recorder.hasPermission();
    if (!allowed) {
      if (!mounted) return;
      setState(() => _error = 'Microphone permission is needed to record.');
      return;
    }
    final media = await ContactStore.instance.mediaDirectory();
    final path = '${media.path}/note_${widget.note.id}.m4a';
    await _recorder.start(const RecordConfig(encoder: AudioEncoder.aacLc), path: path);
    _started = DateTime.now();
    _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
      if (!mounted || _paused || _started == null) return;
      setState(() => _elapsed = DateTime.now().difference(_started!));
    });
    _amp = Timer.periodic(const Duration(milliseconds: 80), (_) async {
      if (!mounted || _paused) return;
      try {
        final amp = await _recorder.getAmplitude();
        final current = amp.current;
        final max = amp.max == 0 ? -40 : amp.max;
        final norm = ((current - max) / 40 + 1).clamp(0.0, 1.0);
        setState(() {
          _levels.add(norm);
          if (_levels.length > 42) _levels.removeAt(0);
        });
      } catch (_) {}
    });
  }

  Future<void> _togglePause() async {
    if (_paused) {
      await _recorder.resume();
      _started = DateTime.now().subtract(_elapsed);
    } else {
      await _recorder.pause();
    }
    if (!mounted) return;
    setState(() => _paused = !_paused);
  }

  Future<void> _stop() async {
    if (_busy) return;
    setState(() => _busy = true);
    try {
      final path = await _recorder.stop();
      _ticker?.cancel();
      _amp?.cancel();
      final ids = _linked.map((item) => item.id).toList();
      await NoteStore.instance.update(widget.note.copyWith(title: _title.text.trim().isEmpty ? 'New note' : _title.text.trim()));
      if (path != null && path.isNotEmpty) {
        await NoteStore.instance.attachAudioAndContacts(
          id: widget.note.id,
          audioPath: path,
          contactIds: ids,
          durationMs: _elapsed.inMilliseconds,
          amplitude: List<double>.from(_levels),
          status: 'pending',
          error: '',
        );
        await NoteSync.instance.flush(retryErrors: true);
      }
      if (!mounted) return;
      Navigator.pop(context);
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _error = 'Could not save the recording.';
        _busy = false;
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = AppConstants.textColor(context);
    final time =
        '${_elapsed.inMinutes.remainder(60).toString().padLeft(2, '0')}:${_elapsed.inSeconds.remainder(60).toString().padLeft(2, '0')}';
    return Scaffold(
      backgroundColor: AppConstants.backgroundColor(context),
      body: SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 0, 20, 108),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Align(
                    alignment: Alignment.centerLeft,
                    child: IconButton(
                      tooltip: 'Back',
                      onPressed: _busy ? null : () => Navigator.of(context).pop(),
                      icon: Icon(Icons.arrow_back, color: text),
                    ),
                  ),
                  TextField(
                    controller: _title,
                    style: TextStyle(color: text, fontSize: 28, fontWeight: FontWeight.w700),
                    decoration: const InputDecoration(
                      border: InputBorder.none,
                      hintText: 'New note',
                    ),
                  ),
                  const SizedBox(height: 8),
                  contactIconButton(
                    onTap: () async {
                      final picked = await showLinkContactsSheet(
                        context,
                        selectedIds: _linked.map((item) => item.id).toList(),
                      );
                      if (!mounted) return;
                      setState(() {
                        _linked
                          ..clear()
                          ..addAll(picked);
                      });
                    },
                  ),
                  if (_linked.isNotEmpty) ...[
                    const SizedBox(height: 12),
                    Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        for (final contact in _linked)
                          Chip(
                            label: Text(contact.displayName),
                            onDeleted: () => setState(() => _linked.remove(contact)),
                          ),
                      ],
                    ),
                  ],
                  if (_error != null) ...[
                    const SizedBox(height: 12),
                    Text(_error!, style: const TextStyle(color: Color(0xFFFCA5A5))),
                  ],
                  const Spacer(),
                  GlassRecorderBar(
                    child: Row(
                      children: [
                        IconButton(
                          onPressed: _busy ? null : _togglePause,
                          icon: TapIcon(_paused ? lucide.play : lucide.pause, color: const Color(0xFF0A0A0A)),
                        ),
                        Expanded(child: NoteWaveform(levels: _levels)),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          child: Text(
                            time,
                            style: const TextStyle(
                              color: Color(0xFF0A0A0A),
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        IconButton(
                          onPressed: _busy ? null : _stop,
                          icon: const Icon(Icons.stop_circle, color: Color(0xFFB91C1C), size: 32),
                        ),
                      ],
                    ),
                  ),
                  const Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: Text(
                      'Saves on this phone, then uploads and transcribes when you are online.',
                      textAlign: TextAlign.center,
                      style: TextStyle(color: AppConstants.textMuted, fontSize: 11),
                    ),
                  ),
                ],
              ),
            ),
      ),
    );
  }
}
