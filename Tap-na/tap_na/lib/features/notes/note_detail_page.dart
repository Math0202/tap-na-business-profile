import 'dart:async';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';

import '../../core/app_constants.dart';
import '../contacts/contact_store.dart';
import 'note_contacts.dart';
import 'note_store.dart';
import 'note_sync.dart';
import 'note_waveform.dart';
import 'saved_note.dart';

class NoteDetailPage extends StatefulWidget {
  const NoteDetailPage({super.key, required this.noteId});

  final String noteId;

  @override
  State<NoteDetailPage> createState() => _NoteDetailPageState();
}

class _NoteDetailPageState extends State<NoteDetailPage> {
  final _player = AudioPlayer();
  final _title = TextEditingController();
  final _titleFocus = FocusNode();
  Timer? _poll;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  bool _playing = false;
  int _panel = 0;

  @override
  void initState() {
    super.initState();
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
    _titleFocus.addListener(() {
      if (!_titleFocus.hasFocus) _saveTitle();
    });
    _poll = Timer.periodic(
      const Duration(seconds: 4),
      (_) => NoteSync.instance.flush(),
    );
    _refresh();
  }

  @override
  void dispose() {
    _poll?.cancel();
    _title.dispose();
    _titleFocus.dispose();
    _player.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    final local = NoteStore.instance.find(widget.noteId);
    if (local == null) return;
    if (local.isPending ||
        local.isProcessing ||
        local.isError ||
        local.speakersStale) {
      await NoteSync.instance.flush(
        retryErrors: local.isPending || local.isError,
      );
    }
  }

  void _scheduleTitle(SavedNote note) {
    if (_titleFocus.hasFocus || _title.text == note.title) return;
    final next = note.title;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _titleFocus.hasFocus || _title.text == next) return;
      _title.value = TextEditingValue(
        text: next,
        selection: TextSelection.collapsed(offset: next.length),
      );
    });
  }

  Future<void> _saveTitle() async {
    final note = NoteStore.instance.find(widget.noteId);
    if (note == null) return;
    final next = _title.text.trim().isEmpty ? 'New note' : _title.text.trim();
    if (next == note.title) return;
    await NoteStore.instance.update(
      note.copyWith(title: next, titleEdited: true),
    );
  }

  Future<void> _linkContacts(SavedNote note) async {
    final picked = await showLinkContactsSheet(
      context,
      selectedIds: note.contactIds,
    );
    if (!mounted) return;
    final ids = picked.map((item) => item.id).toList();
    final changed = ids.join('|') != note.contactIds.join('|');
    if (!changed) return;
    await NoteStore.instance.update(
      note.copyWith(
        contactIds: ids,
        speakersStale: note.transcript.trim().isNotEmpty,
      ),
    );
    await NoteSync.instance.flush();
  }

  Future<void> _unlinkContact(SavedNote note, String contactId) async {
    final ids = note.contactIds.where((id) => id != contactId).toList();
    await NoteStore.instance.update(
      note.copyWith(
        contactIds: ids,
        speakersStale: note.transcript.trim().isNotEmpty,
      ),
    );
    await NoteSync.instance.flush();
  }

  Future<void> _toggle(SavedNote note) async {
    final path = note.audioPath;
    if (path == null || !File(path).existsSync()) return;
    if (_playing) {
      await _player.pause();
      if (mounted) setState(() => _playing = false);
      return;
    }
    await _player.play(DeviceFileSource(path));
    if (mounted) setState(() => _playing = true);
  }

  Future<void> _seek(SavedNote note, double fraction) async {
    final path = note.audioPath;
    if (path == null || !File(path).existsSync()) return;
    final total = _duration.inMilliseconds > 0
        ? _duration.inMilliseconds
        : note.durationMs;
    if (total <= 0) return;
    if (_player.state == PlayerState.stopped) {
      await _player.setSource(DeviceFileSource(path));
    }
    await _player.seek(Duration(milliseconds: (total * fraction).round()));
    if (mounted) {
      setState(
        () => _position = Duration(milliseconds: (total * fraction).round()),
      );
    }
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
            backgroundColor: AppConstants.backgroundColor(context),
            body: SafeArea(
              child: Padding(
                padding: const EdgeInsets.only(top: kToolbarHeight),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Align(
                      alignment: Alignment.centerLeft,
                      child: IconButton(
                        tooltip: 'Back',
                        onPressed: () => Navigator.of(context).pop(),
                        icon: Icon(Icons.arrow_back, color: text),
                      ),
                    ),
                    const Expanded(
                      child: Center(child: Text('Note not found')),
                    ),
                  ],
                ),
              ),
            ),
          );
        }
        _scheduleTitle(note);
        final contacts = ContactStore.instance.contacts
            .where((contact) => note.contactIds.contains(contact.id))
            .toList();
        return Scaffold(
          backgroundColor: AppConstants.backgroundColor(context),
          body: SafeArea(
            child: Padding(
              padding: const EdgeInsets.only(top: kToolbarHeight),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Align(
                    alignment: Alignment.centerLeft,
                    child: IconButton(
                      tooltip: 'Back',
                      onPressed: () => Navigator.of(context).pop(),
                      icon: Icon(Icons.arrow_back, color: text),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                    child: TextField(
                      controller: _title,
                      focusNode: _titleFocus,
                      style: TextStyle(
                        color: text,
                        fontSize: 28,
                        fontWeight: FontWeight.w800,
                      ),
                      decoration: const InputDecoration(
                        border: InputBorder.none,
                        isCollapsed: true,
                      ),
                      textInputAction: TextInputAction.done,
                      onSubmitted: (_) => _saveTitle(),
                    ),
                  ),
                  if (contacts.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 0),
                      child: Column(
                        children: [
                          for (final contact in contacts) ...[
                            LinkedContactCard(
                              contact: contact,
                              onRemove: () => _unlinkContact(note, contact.id),
                            ),
                            const SizedBox(height: 8),
                          ],
                        ],
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                    child: contactIconButton(onTap: () => _linkContacts(note)),
                  ),
                  if (note.activityLabel != null)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                      child: Row(
                        children: [
                          SizedBox(
                            width: 14,
                            height: 14,
                            child: CircularProgressIndicator(
                              strokeWidth: 2,
                              color: AppConstants.textMutedColor(context),
                            ),
                          ),
                          const SizedBox(width: 8),
                          Text(
                            note.activityLabel!,
                            style: const TextStyle(
                              color: AppConstants.textMuted,
                            ),
                          ),
                        ],
                      ),
                    ),
                  if (note.error.isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                      child: Text(
                        note.error,
                        style: const TextStyle(color: Color(0xFFFCA5A5)),
                      ),
                    ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(16, 0, 16, 8),
                    child: _PanelButtons(
                      selected: _panel,
                      color: text,
                      onSelected: (index) => setState(() => _panel = index),
                    ),
                  ),
                  Expanded(child: _panelBody(note, text)),
                  _playerBar(note),
                ],
              ),
            ),
          ),
        );
      },
    );
  }

  Widget _panelBody(SavedNote note, Color text) {
    if (_panel == 0) {
      if (note.insights.isEmpty)
        return _scrollText('Insights will appear here.', text);
      return ListView(
        padding: const EdgeInsets.all(20),
        children: [
          for (final line in note.insights)
            Padding(
              padding: const EdgeInsets.only(bottom: 10),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Icon(
                    Icons.check_circle,
                    size: 16,
                    color: text.withValues(alpha: 0.7),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: Text(
                      line,
                      style: TextStyle(color: text, fontSize: 15, height: 1.4),
                    ),
                  ),
                ],
              ),
            ),
        ],
      );
    }
    if (_panel == 1) {
      return _scrollText(
        note.summary.isEmpty ? 'Summary will appear here.' : note.summary,
        text,
      );
    }
    return _scrollText(
      note.transcript.isEmpty
          ? 'Transcript will appear here.'
          : note.transcript,
      text,
    );
  }

  Widget _playerBar(SavedNote note) {
    final totalMs = _duration.inMilliseconds > 0
        ? _duration.inMilliseconds
        : note.durationMs;
    final progress = totalMs <= 0
        ? 0.0
        : (_position.inMilliseconds / totalMs).clamp(0.0, 1.0);
    final shown = _playing || _position > Duration.zero
        ? _position
        : Duration(milliseconds: note.durationMs);
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 8, 16, 108),
      child: GlassRecorderBar(
        child: Row(
          children: [
            Material(
              color: const Color(0xFF0A0A0A),
              shape: const CircleBorder(),
              child: SizedBox(
                width: 48,
                height: 48,
                child: IconButton(
                  onPressed: () => _toggle(note),
                  icon: Icon(
                    _playing ? Icons.pause : Icons.play_arrow,
                    color: Colors.white,
                  ),
                ),
              ),
            ),
            Expanded(
              child: LayoutBuilder(
                builder: (context, constraints) {
                  void seekAt(double dx) {
                    final width = constraints.maxWidth;
                    if (width <= 0 || totalMs <= 0) return;
                    final fraction = (dx / width).clamp(0.0, 1.0);
                    setState(() {
                      _position = Duration(
                        milliseconds: (totalMs * fraction).round(),
                      );
                    });
                  }

                  return GestureDetector(
                    behavior: HitTestBehavior.opaque,
                    onTapDown: (details) {
                      final width = constraints.maxWidth;
                      if (width <= 0) return;
                      final fraction = (details.localPosition.dx / width).clamp(
                        0.0,
                        1.0,
                      );
                      seekAt(details.localPosition.dx);
                      _seek(note, fraction);
                    },
                    onHorizontalDragUpdate: (details) =>
                        seekAt(details.localPosition.dx),
                    onHorizontalDragEnd: (_) {
                      if (totalMs <= 0) return;
                      _seek(note, _position.inMilliseconds / totalMs);
                    },
                    child: NoteWaveform(
                      levels: note.amplitude,
                      progress: progress,
                      height: 36,
                    ),
                  );
                },
              ),
            ),
            Text(
              _clock(shown),
              style: const TextStyle(
                color: Color(0xFF0A0A0A),
                fontWeight: FontWeight.w700,
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _scrollText(String value, Color color) {
    return SingleChildScrollView(
      padding: const EdgeInsets.all(20),
      child: Text(
        value,
        style: TextStyle(color: color, height: 1.45, fontSize: 15),
      ),
    );
  }

  String _clock(Duration value) {
    final minutes = value.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = value.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }
}

class _PanelButtons extends StatelessWidget {
  const _PanelButtons({
    required this.selected,
    required this.color,
    required this.onSelected,
  });

  final int selected;
  final Color color;
  final ValueChanged<int> onSelected;

  static const _labels = ['Insights', 'Summary', 'Transcript'];
  static const _icons = [
    Icons.lightbulb_outline,
    Icons.article_outlined,
    Icons.notes,
  ];

  @override
  Widget build(BuildContext context) {
    final background = AppConstants.backgroundColor(context);
    return Row(
      children: [
        for (var i = 0; i < _labels.length; i++)
          Expanded(
            child: Padding(
              padding: EdgeInsets.only(left: i == 0 ? 0 : 6),
              child: Material(
                color: i == selected ? color : Colors.transparent,
                shape: StadiumBorder(
                  side: BorderSide(color: color.withValues(alpha: 0.35)),
                ),
                child: InkWell(
                  customBorder: const StadiumBorder(),
                  onTap: () => onSelected(i),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      vertical: 10,
                      horizontal: 6,
                    ),
                    child: Row(
                      mainAxisAlignment: MainAxisAlignment.center,
                      children: [
                        Icon(
                          _icons[i],
                          size: 16,
                          color: i == selected ? background : color,
                        ),
                        const SizedBox(width: 4),
                        Flexible(
                          child: Text(
                            _labels[i],
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: TextStyle(
                              color: i == selected ? background : color,
                              fontSize: 12,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
      ],
    );
  }
}
