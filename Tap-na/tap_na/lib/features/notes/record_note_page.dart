import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_lucide_animated/flutter_lucide_animated.dart' as lucide;
import 'package:record/record.dart';
import 'package:webview_flutter/webview_flutter.dart';
import 'package:webview_flutter_android/webview_flutter_android.dart';

import '../../core/app_constants.dart';
import '../../core/tap_icon.dart';
import '../contacts/contact_store.dart';
import '../contacts/saved_contact.dart';
import 'note_contacts.dart';
import 'note_store.dart';
import 'note_waveform.dart';
import 'notes_api.dart';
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
  final _api = NotesApi();
  final _levels = <double>[];
  final _linked = <SavedContact>[];
  Timer? _ticker;
  Timer? _amp;
  DateTime? _started;
  Duration _elapsed = Duration.zero;
  bool _paused = false;
  bool _busy = false;
  String? _error;
  String? _joinUrl;
  WebViewController? _join;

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
    try {
      final started = await _api.start(noteId: widget.note.id, title: _title.text.trim());
      final token = (started['authToken'] ?? '').toString();
      if (token.isNotEmpty && mounted) {
        final url =
            '${AppConstants.baseUrl}/notes-join.html?authToken=${Uri.encodeComponent(token)}';
        final controller = WebViewController()
          ..setJavaScriptMode(JavaScriptMode.unrestricted)
          ..setBackgroundColor(Colors.transparent);
        final platform = controller.platform;
        if (platform is AndroidWebViewController) {
          platform.setOnPlatformPermissionRequest((request) => request.grant());
        }
        await controller.loadRequest(Uri.parse(url));
        await NoteStore.instance.update(
          widget.note.copyWith(
            meetingId: (started['meetingId'] ?? '').toString(),
            sessionId: (started['sessionId'] ?? '').toString(),
            authToken: token,
          ),
        );
        if (!mounted) return;
        setState(() {
          _join = controller;
          _joinUrl = url;
        });
      }
    } on NotesApiException catch (error) {
      if (!mounted) return;
      setState(() => _error = error.message);
    } catch (_) {}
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
      await _join?.runJavaScript(
        "window.tapnaMeeting && window.tapnaMeeting.self.enableAudio && window.tapnaMeeting.self.enableAudio()",
      );
      _started = DateTime.now().subtract(_elapsed);
    } else {
      await _recorder.pause();
      await _join?.runJavaScript(
        "window.tapnaMeeting && window.tapnaMeeting.self.disableAudio && window.tapnaMeeting.self.disableAudio()",
      );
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
      await _join?.runJavaScript(
        "window.tapnaMeeting && window.tapnaMeeting.leave && window.tapnaMeeting.leave()",
      );
      try {
        await _api.end(widget.note.id);
      } catch (_) {}
      final ids = _linked.map((item) => item.id).toList();
      await NoteStore.instance.update(widget.note.copyWith(title: _title.text.trim().isEmpty ? 'New note' : _title.text.trim()));
      if (path != null && path.isNotEmpty) {
        final latest = NoteStore.instance.find(widget.note.id);
        final hasMeeting = (latest?.meetingId ?? '').trim().isNotEmpty;
        await NoteStore.instance.attachAudioAndContacts(
          id: widget.note.id,
          audioPath: path,
          contactIds: ids,
          durationMs: _elapsed.inMilliseconds,
          amplitude: List<double>.from(_levels),
          status: hasMeeting ? 'processing' : 'ready',
          error: hasMeeting
              ? ''
              : 'Transcript unavailable. Cloud transcription was not connected when this was recorded. You can still play the audio.',
        );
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
      appBar: AppBar(
        backgroundColor: Colors.transparent,
        foregroundColor: text,
        elevation: 0,
        title: const Text('New note'),
      ),
      body: Stack(
        children: [
          if (_join != null)
            Offstage(
              offstage: true,
              child: SizedBox(width: 1, height: 1, child: WebViewWidget(controller: _join!)),
            ),
          SafeArea(
            child: Padding(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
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
                  if (_joinUrl == null && _error == null)
                    const Padding(
                      padding: EdgeInsets.only(top: 8),
                      child: Text(
                        'Saving a local copy. Cloud transcription starts when RealtimeKit is configured.',
                        textAlign: TextAlign.center,
                        style: TextStyle(color: AppConstants.textMuted, fontSize: 11),
                      ),
                    ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}
