import 'dart:async';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_lucide_animated/flutter_lucide_animated.dart' as lucide;

import '../../core/app_constants.dart';
import '../../core/tap_icon.dart';
import '../contacts/contact_store.dart';
import 'note_store.dart';
import 'note_waveform.dart';
import 'notes_api.dart';
import 'saved_note.dart';

class NoteDetailPage extends StatefulWidget {
  const NoteDetailPage({super.key, required this.noteId});

  final String noteId;

  @override
  State<NoteDetailPage> createState() => _NoteDetailPageState();
}

class _NoteDetailPageState extends State<NoteDetailPage> with SingleTickerProviderStateMixin {
  final _player = AudioPlayer();
  final _api = NotesApi();
  late final TabController _tabs;
  Timer? _poll;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  bool _playing = false;

  @override
  void initState() {
    super.initState();
    _tabs = TabController(length: 2, vsync: this);
    NoteStore.instance.ensureLoaded();
    ContactStore.instance.ensureLoaded();
    _player.onPositionChanged.listen((value) {
      if (mounted) setState(() => _position = value);
    });
    _player.onDurationChanged.listen((value) {
      if (mounted) setState(() => _duration = value);
    });
    _player.onPlayerComplete.listen((_) {
      if (mounted) setState(() => _playing = false);
    });
    _poll = Timer.periodic(const Duration(seconds: 4), (_) => _refresh());
    _refresh();
  }

  @override
  void dispose() {
    _poll?.cancel();
    _tabs.dispose();
    _player.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    final local = NoteStore.instance.find(widget.noteId);
    if (local == null || !local.isProcessing) return;
    if (local.meetingId.trim().isEmpty) {
      await NoteStore.instance.update(
        local.copyWith(
          status: local.audioPath == null || local.audioPath!.isEmpty ? 'error' : 'ready',
          error:
              'Transcript unavailable. Cloud transcription was not connected when this was recorded. You can still play the audio.',
        ),
      );
      return;
    }
    try {
      final remote = await _api.fetch(widget.noteId);
      final status = (remote['status'] ?? '').toString();
      if (status.isEmpty) return;
      final insights = (remote['insights'] as List? ?? []).map((item) => item.toString()).toList();
      await NoteStore.instance.update(
        local.copyWith(
          status: status,
          title: (remote['title'] as String?)?.trim().isNotEmpty == true
              ? remote['title'] as String
              : local.title,
          transcript: remote['transcript'] as String? ?? local.transcript,
          summary: remote['summary'] as String? ?? local.summary,
          insights: insights.isEmpty ? local.insights : insights,
          error: remote['error'] as String? ?? '',
        ),
      );
    } on NotesApiException catch (error) {
      if (error.message.toLowerCase().contains('not found')) {
        await NoteStore.instance.update(
          local.copyWith(
            status: 'ready',
            error:
                'Transcript unavailable. Cloud transcription was not connected when this was recorded. You can still play the audio.',
          ),
        );
      }
    } catch (_) {}
  }

  Future<void> _toggle(SavedNote note) async {
    final path = note.audioPath;
    if (path == null || !File(path).existsSync()) return;
    if (_playing) {
      await _player.pause();
      setState(() => _playing = false);
      return;
    }
    await _player.play(DeviceFileSource(path));
    setState(() => _playing = true);
  }

  @override
  Widget build(BuildContext context) {
    final text = AppConstants.textColor(context);
    return ListenableBuilder(
      listenable: Listenable.merge([NoteStore.instance, ContactStore.instance]),
      builder: (context, _) {
        final note = NoteStore.instance.find(widget.noteId);
        if (note == null) {
          return Scaffold(
            appBar: AppBar(),
            body: const Center(child: Text('Note not found')),
          );
        }
        final contacts = ContactStore.instance.contacts
            .where((contact) => note.contactIds.contains(contact.id))
            .toList();
        final progress = _duration.inMilliseconds == 0
            ? 0.0
            : (_position.inMilliseconds / _duration.inMilliseconds).clamp(0.0, 1.0);
        return Scaffold(
          backgroundColor: AppConstants.backgroundColor(context),
          appBar: AppBar(
            backgroundColor: Colors.transparent,
            foregroundColor: text,
            elevation: 0,
          ),
          body: SafeArea(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                  child: Text(
                    note.title,
                    style: TextStyle(color: text, fontSize: 28, fontWeight: FontWeight.w800),
                  ),
                ),
                if (contacts.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                    child: Wrap(
                      spacing: 8,
                      children: [
                        for (final contact in contacts) Chip(label: Text(contact.displayName)),
                      ],
                    ),
                  ),
                if (note.insights.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text('Insights', style: TextStyle(color: text, fontWeight: FontWeight.w700)),
                        const SizedBox(height: 6),
                        for (final line in note.insights)
                          Padding(
                            padding: const EdgeInsets.only(bottom: 6),
                            child: Row(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                const Icon(Icons.check_circle, size: 16, color: AppConstants.textMuted),
                                const SizedBox(width: 8),
                                Expanded(child: Text(line, style: TextStyle(color: text, fontSize: 14))),
                              ],
                            ),
                          ),
                      ],
                    ),
                  ),
                if (note.isProcessing)
                  const Padding(
                    padding: EdgeInsets.symmetric(horizontal: 20),
                    child: Text('Transcribing with RealtimeKit…', style: TextStyle(color: AppConstants.textMuted)),
                  ),
                if (note.error.isNotEmpty)
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 20),
                    child: Text(note.error, style: const TextStyle(color: Color(0xFFFCA5A5))),
                  ),
                TabBar(
                  controller: _tabs,
                  labelColor: text,
                  tabs: const [
                    Tab(text: 'Summary'),
                    Tab(text: 'Transcript'),
                  ],
                ),
                Expanded(
                  child: TabBarView(
                    controller: _tabs,
                    children: [
                      _scrollText(note.summary.isEmpty ? 'Summary will appear here.' : note.summary, text),
                      _scrollText(note.transcript.isEmpty ? 'Transcript will appear here.' : note.transcript, text),
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
                  child: GlassRecorderBar(
                    child: Row(
                      children: [
                        IconButton(
                          onPressed: () => _toggle(note),
                          icon: TapIcon(_playing ? lucide.pause : lucide.play, color: const Color(0xFF0A0A0A)),
                        ),
                        Expanded(
                          child: Column(
                            children: [
                              NoteWaveform(levels: note.amplitude, progress: progress),
                              Slider(
                                value: progress,
                                onChanged: (value) async {
                                  final total = _duration.inMilliseconds;
                                  if (total <= 0) return;
                                  await _player.seek(Duration(milliseconds: (total * value).round()));
                                },
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  Widget _scrollText(String value, Color color) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Text(value, style: TextStyle(color: color, height: 1.45, fontSize: 15)),
    );
  }
}
