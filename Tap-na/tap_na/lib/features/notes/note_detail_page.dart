import 'dart:async';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';

import 'package:tap_na/core/add_tag_dialog.dart';
import 'package:tap_na/core/app_constants.dart';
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
  final _body = TextEditingController();
  final _bodyFocus = FocusNode();
  final _insights = TextEditingController();
  final _insightsFocus = FocusNode();
  final _summary = TextEditingController();
  final _summaryFocus = FocusNode();
  Timer? _poll;
  Duration _position = Duration.zero;
  Duration _duration = Duration.zero;
  bool _playing = false;
  bool _playerExpanded = false;
  Offset? _playerOffset;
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
    _bodyFocus.addListener(() {
      if (!_bodyFocus.hasFocus) unawaited(_saveBody());
    });
    _insightsFocus.addListener(() {
      if (!_insightsFocus.hasFocus) _saveInsights();
    });
    _summaryFocus.addListener(() {
      if (!_summaryFocus.hasFocus) _saveSummary();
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
    _body.dispose();
    _bodyFocus.dispose();
    _insights.dispose();
    _insightsFocus.dispose();
    _summary.dispose();
    _summaryFocus.dispose();
    _player.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    final local = NoteStore.instance.find(widget.noteId);
    if (local == null || local.isTextNote) return;
    await NoteSync.instance.ensureAudio(widget.noteId);
    if (local.isPending ||
        local.isProcessing ||
        local.isError ||
        local.speakersStale) {
      await NoteSync.instance.flush(
        retryErrors: local.isPending || local.isError,
      );
    }
  }

  void _scheduleFields(SavedNote note) {
    _scheduleTitle(note);
    _scheduleBody(note);
    if (note.isVoiceNote) {
      _scheduleInsights(note);
      _scheduleSummary(note);
    }
  }

  void _scheduleBody(SavedNote note) {
    if (_bodyFocus.hasFocus || _body.text == note.body) return;
    final next = note.body;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _bodyFocus.hasFocus || _body.text == next) return;
      _body.value = TextEditingValue(
        text: next,
        selection: TextSelection.collapsed(offset: next.length),
      );
    });
  }

  Future<void> _saveBody() async {
    final note = NoteStore.instance.find(widget.noteId);
    if (note == null || !note.isTextNote) return;
    final next = _body.text;
    if (next == note.body) return;
    await NoteStore.instance.update(note.copyWith(body: next));
  }

  void _scheduleTitle(SavedNote note) {
    if (_titleFocus.hasFocus || _title.text == note.displayTitle) return;
    final next = note.displayTitle;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _titleFocus.hasFocus || _title.text == next) return;
      _title.value = TextEditingValue(
        text: next,
        selection: TextSelection.collapsed(offset: next.length),
      );
    });
  }

  void _scheduleInsights(SavedNote note) {
    final next = note.insights.join('\n');
    if (_insightsFocus.hasFocus || _insights.text == next) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _insightsFocus.hasFocus || _insights.text == next) {
        return;
      }
      _insights.value = TextEditingValue(
        text: next,
        selection: TextSelection.collapsed(offset: next.length),
      );
    });
  }

  void _scheduleSummary(SavedNote note) {
    if (_summaryFocus.hasFocus || _summary.text == note.summary) return;
    final next = note.summary;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted || _summaryFocus.hasFocus || _summary.text == next) return;
      _summary.value = TextEditingValue(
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

  Future<void> _saveInsights() async {
    final note = NoteStore.instance.find(widget.noteId);
    if (note == null) return;
    final next = _insights.text
        .split('\n')
        .map((line) => line.trim())
        .where((line) => line.isNotEmpty)
        .toList();
    if (listEquals(next, note.insights)) return;
    await NoteStore.instance.update(
      note.copyWith(insights: next, insightsEdited: true),
    );
  }

  Future<void> _saveSummary() async {
    final note = NoteStore.instance.find(widget.noteId);
    if (note == null) return;
    final next = _summary.text.trim();
    if (next == note.summary) return;
    await NoteStore.instance.update(
      note.copyWith(summary: next, summaryEdited: true),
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

  Future<void> _addTag(SavedNote note) async {
    final tag = await showAddTagDialog(context);
    if (tag == null || tag.isEmpty || !mounted) return;
    final latest = NoteStore.instance.find(note.id) ?? note;
    if (latest.tags.map((t) => t.toLowerCase()).contains(tag.toLowerCase())) {
      return;
    }
    await NoteStore.instance.update(
      latest.copyWith(tags: [...latest.tags, tag]),
    );
  }

  Future<void> _removeTag(SavedNote note, String tag) async {
    final latest = NoteStore.instance.find(note.id) ?? note;
    await NoteStore.instance.update(
      latest.copyWith(tags: latest.tags.where((item) => item != tag).toList()),
    );
  }

  List<Widget> _tagChips(BuildContext context, SavedNote note) {
    final text = AppConstants.textColor(context);
    return [
      for (final tag in note.tags)
        InputChip(
          label: Text(tag),
          onDeleted: () => _removeTag(note, tag),
          deleteIconColor: AppConstants.textMutedColor(context),
          backgroundColor: AppConstants.elevatedColor(context),
          side: BorderSide(color: AppConstants.borderColor(context)),
          labelStyle: TextStyle(color: text, fontWeight: FontWeight.w600),
        ),
      ActionChip(
        onPressed: () => _addTag(note),
        avatar: const Icon(Icons.add, size: 16),
        label: const Text('Add tag'),
        backgroundColor: AppConstants.elevatedColor(context),
        side: BorderSide(color: AppConstants.borderColor(context)),
        labelStyle: TextStyle(color: text, fontWeight: FontWeight.w600),
      ),
    ];
  }

  Future<void> _toggle(SavedNote note) async {
    var path = note.audioPath;
    if (path == null || !File(path).existsSync()) {
      await NoteSync.instance.ensureAudio(note.id);
      path = NoteStore.instance.find(note.id)?.audioPath;
    }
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
                  const Expanded(child: Center(child: Text('Note not found'))),
                ],
              ),
            ),
          );
        }
        _scheduleFields(note);
        final contacts = ContactStore.instance.contacts
            .where((contact) => note.contactIds.contains(contact.id))
            .toList();
        if (note.isTextNote) {
          return Scaffold(
            backgroundColor: AppConstants.backgroundColor(context),
            body: SafeArea(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.stretch,
                children: [
                  Align(
                    alignment: Alignment.centerLeft,
                    child: IconButton(
                      tooltip: 'Back',
                      onPressed: () {
                        unawaited(_saveBody());
                        Navigator.of(context).pop();
                      },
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
                        hintText: 'Title',
                      ),
                      textInputAction: TextInputAction.done,
                      onSubmitted: (_) => _saveTitle(),
                    ),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                    child: Wrap(
                      spacing: 8,
                      runSpacing: 8,
                      children: [
                        contactIconButton(onTap: () => _linkContacts(note)),
                        for (final contact in contacts)
                          LinkedContactPill(
                            contact: contact,
                            onRemove: () => _unlinkContact(note, contact.id),
                          ),
                        ..._tagChips(context, note),
                      ],
                    ),
                  ),
                  Expanded(
                    child: Padding(
                      padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
                      child: TextField(
                        controller: _body,
                        focusNode: _bodyFocus,
                        maxLines: null,
                        expands: true,
                        textAlignVertical: TextAlignVertical.top,
                        style: TextStyle(
                          color: text,
                          fontSize: 16,
                          height: 1.45,
                        ),
                        decoration: InputDecoration(
                          border: InputBorder.none,
                          hintText: 'Write your note…',
                          hintStyle: TextStyle(
                            color: AppConstants.textMutedColor(context),
                          ),
                        ),
                      ),
                    ),
                  ),
                ],
              ),
            ),
          );
        }
        return Scaffold(
          backgroundColor: AppConstants.backgroundColor(context),
          body: SafeArea(
            child: LayoutBuilder(
              builder: (context, constraints) {
                final playerOffset =
                    _playerOffset ??
                    _clampPlayerOffset(
                      Offset(
                        constraints.maxWidth - 72,
                        constraints.maxHeight - 88,
                      ),
                      constraints.biggest,
                      expanded: _playerExpanded,
                    );
                return Stack(
                  children: [
                    Column(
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
                        Padding(
                          padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                          child: Wrap(
                            spacing: 8,
                            runSpacing: 8,
                            children: [
                              contactIconButton(
                                onTap: () => _linkContacts(note),
                              ),
                              for (final contact in contacts)
                                LinkedContactPill(
                                  contact: contact,
                                  onRemove: () =>
                                      _unlinkContact(note, contact.id),
                                ),
                              ..._tagChips(context, note),
                            ],
                          ),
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
                            onSelected: (index) {
                              if (_panel == 0) {
                                unawaited(_saveInsights());
                              } else if (_panel == 1) {
                                unawaited(_saveSummary());
                              }
                              setState(() => _panel = index);
                            },
                          ),
                        ),
                        Expanded(child: _panelBody(note, text)),
                      ],
                    ),
                    if (_playerExpanded)
                      Positioned.fill(
                        child: GestureDetector(
                          behavior: HitTestBehavior.opaque,
                          onTap: () => setState(() => _playerExpanded = false),
                          child: const ColoredBox(color: Colors.transparent),
                        ),
                      ),
                    Positioned(
                      left: playerOffset.dx,
                      top: playerOffset.dy,
                      child: _FloatingNotePlayer(
                        note: note,
                        expanded: _playerExpanded,
                        playing: _playing,
                        position: _position,
                        duration: _duration,
                        maxWidth: constraints.maxWidth,
                        onTogglePlay: () => _toggle(note),
                        onExpand: () {
                          setState(() {
                            _playerExpanded = true;
                            _playerOffset = _clampPlayerOffset(
                              playerOffset,
                              constraints.biggest,
                              expanded: true,
                            );
                          });
                        },
                        onCollapse: () {
                          setState(() {
                            _playerExpanded = false;
                            _playerOffset = _clampPlayerOffset(
                              playerOffset,
                              constraints.biggest,
                              expanded: false,
                            );
                          });
                        },
                        onSeek: (fraction) => _seek(note, fraction),
                        onSeekPreview: (fraction) {
                          final totalMs = _duration.inMilliseconds > 0
                              ? _duration.inMilliseconds
                              : note.durationMs;
                          if (totalMs <= 0) return;
                          setState(() {
                            _position = Duration(
                              milliseconds: (totalMs * fraction).round(),
                            );
                          });
                        },
                        onDrag: (delta) {
                          setState(() {
                            _playerOffset = _clampPlayerOffset(
                              playerOffset + delta,
                              constraints.biggest,
                              expanded: _playerExpanded,
                            );
                          });
                        },
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        );
      },
    );
  }

  Widget _panelBody(SavedNote note, Color text) {
    if (_panel == 0) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: TextField(
          controller: _insights,
          focusNode: _insightsFocus,
          maxLines: null,
          expands: true,
          textAlignVertical: TextAlignVertical.top,
          style: TextStyle(color: text, fontSize: 15, height: 1.4),
          decoration: InputDecoration(
            border: InputBorder.none,
            hintText: 'Insights will appear here.',
            hintStyle: TextStyle(
              color: AppConstants.textMutedColor(context),
              fontSize: 15,
              height: 1.4,
            ),
          ),
        ),
      );
    }
    if (_panel == 1) {
      return Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
        child: TextField(
          controller: _summary,
          focusNode: _summaryFocus,
          maxLines: null,
          expands: true,
          textAlignVertical: TextAlignVertical.top,
          style: TextStyle(color: text, fontSize: 15, height: 1.45),
          decoration: InputDecoration(
            border: InputBorder.none,
            hintText: 'Summary will appear here.',
            hintStyle: TextStyle(
              color: AppConstants.textMutedColor(context),
              fontSize: 15,
              height: 1.45,
            ),
          ),
        ),
      );
    }
    return _scrollText(
      note.transcript.isEmpty
          ? 'Transcript will appear here.'
          : note.transcript,
      text,
    );
  }

  Offset _clampPlayerOffset(Offset value, Size area, {required bool expanded}) {
    final width = expanded
        ? (area.width - 32).clamp(180.0, area.width - 16)
        : 56.0;
    final height = 56.0;
    final maxX = (area.width - width).clamp(0.0, double.infinity);
    final maxY = (area.height - height).clamp(0.0, double.infinity);
    return Offset(value.dx.clamp(0.0, maxX), value.dy.clamp(0.0, maxY));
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
}

class _FloatingNotePlayer extends StatelessWidget {
  const _FloatingNotePlayer({
    required this.note,
    required this.expanded,
    required this.playing,
    required this.position,
    required this.duration,
    required this.maxWidth,
    required this.onTogglePlay,
    required this.onExpand,
    required this.onCollapse,
    required this.onSeek,
    required this.onSeekPreview,
    required this.onDrag,
  });

  final SavedNote note;
  final bool expanded;
  final bool playing;
  final Duration position;
  final Duration duration;
  final double maxWidth;
  final VoidCallback onTogglePlay;
  final VoidCallback onExpand;
  final VoidCallback onCollapse;
  final ValueChanged<double> onSeek;
  final ValueChanged<double> onSeekPreview;
  final ValueChanged<Offset> onDrag;

  @override
  Widget build(BuildContext context) {
    final totalMs = duration.inMilliseconds > 0
        ? duration.inMilliseconds
        : note.durationMs;
    final progress = totalMs <= 0
        ? 0.0
        : (position.inMilliseconds / totalMs).clamp(0.0, 1.0);
    final shown = playing || position > Duration.zero
        ? position
        : Duration(milliseconds: note.durationMs);
    final expandedWidth = (maxWidth - 32).clamp(180.0, maxWidth - 16);

    return GestureDetector(
      onPanUpdate: (details) => onDrag(details.delta),
      child: AnimatedContainer(
        duration: const Duration(milliseconds: 280),
        curve: Curves.easeOutCubic,
        width: expanded ? expandedWidth : 56,
        height: 56,
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(999),
          boxShadow: const [
            BoxShadow(
              color: Color(0x40000000),
              blurRadius: 30,
              offset: Offset(0, 10),
            ),
          ],
        ),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(999),
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(999),
              gradient: const LinearGradient(
                begin: Alignment.topLeft,
                end: Alignment.bottomRight,
                colors: [
                  Color(0x8CFFFFFF),
                  Color(0x2EFFFFFF),
                  Color(0x47FFFFFF),
                ],
                stops: [0, 0.42, 1],
              ),
              border: Border.all(color: const Color(0x73FFFFFF)),
            ),
            child: Padding(
              padding: EdgeInsets.symmetric(
                horizontal: expanded ? 8 : 8,
                vertical: 8,
              ),
              child: ClipRect(
                child: Row(
                  children: [
                    Material(
                      color: const Color(0xFF0A0A0A),
                      shape: const CircleBorder(),
                      child: SizedBox(
                        width: 40,
                        height: 40,
                        child: IconButton(
                          padding: EdgeInsets.zero,
                          onPressed: () {
                            if (expanded) {
                              onTogglePlay();
                            } else {
                              onExpand();
                              onTogglePlay();
                            }
                          },
                          icon: Icon(
                            playing ? Icons.pause : Icons.play_arrow,
                            color: Colors.white,
                            size: 22,
                          ),
                        ),
                      ),
                    ),
                    if (expanded) ...[
                      const SizedBox(width: 8),
                      Expanded(
                        child: LayoutBuilder(
                          builder: (context, constraints) {
                            void seekAt(double dx) {
                              final width = constraints.maxWidth;
                              if (width <= 0 || totalMs <= 0) return;
                              onSeekPreview((dx / width).clamp(0.0, 1.0));
                            }

                            return GestureDetector(
                              behavior: HitTestBehavior.opaque,
                              onTapDown: (details) {
                                final width = constraints.maxWidth;
                                if (width <= 0 || totalMs <= 0) return;
                                final fraction =
                                    (details.localPosition.dx / width).clamp(
                                      0.0,
                                      1.0,
                                    );
                                seekAt(details.localPosition.dx);
                                onSeek(fraction);
                              },
                              onHorizontalDragUpdate: (details) =>
                                  seekAt(details.localPosition.dx),
                              onHorizontalDragEnd: (_) {
                                if (totalMs <= 0) return;
                                onSeek(position.inMilliseconds / totalMs);
                              },
                              child: NoteWaveform(
                                levels: note.amplitude,
                                progress: progress,
                                height: 28,
                              ),
                            );
                          },
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        _clock(shown),
                        style: const TextStyle(
                          color: Color(0xFF0A0A0A),
                          fontWeight: FontWeight.w700,
                          fontSize: 12,
                        ),
                      ),
                    ],
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }

  static String _clock(Duration value) {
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
