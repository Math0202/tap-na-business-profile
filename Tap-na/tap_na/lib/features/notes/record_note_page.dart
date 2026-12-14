import 'package:flutter/material.dart';

import 'package:tap_na/core/add_tag_dialog.dart';
import 'package:tap_na/core/app_constants.dart';
import '../contacts/contact_store.dart';
import 'note_contacts.dart';
import 'note_recording_session.dart';
import 'note_store.dart';
import 'note_waveform.dart';
import 'saved_note.dart';

class RecordNotePage extends StatefulWidget {
  const RecordNotePage({super.key, required this.note});

  final SavedNote note;

  @override
  State<RecordNotePage> createState() => _RecordNotePageState();
}

class _RecordNotePageState extends State<RecordNotePage> {
  late final TextEditingController _title;
  final _session = NoteRecordingSession.instance;

  @override
  void initState() {
    super.initState();
    _title = TextEditingController(text: _session.title);
    _title.addListener(() => _session.setTitle(_title.text));
    ContactStore.instance.ensureLoaded();
    WidgetsBinding.instance.addPostFrameCallback((_) async {
      if (!mounted) return;
      if (!_session.isActive || _session.note?.id != widget.note.id) {
        final started = await _session.start(widget.note);
        if (!mounted) return;
        if (!started) {
          // Another capture owns the mic — drop this empty draft so it
          // cannot sit forever as "Recording".
          await NoteStore.instance.delete(widget.note.id);
          if (!mounted) return;
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('A recording is already in progress'),
            ),
          );
          Navigator.of(context).pop();
          return;
        }
        if (_title.text != _session.title) {
          _title.text = _session.title;
        }
      } else if (_title.text != _session.title) {
        _title.text = _session.title;
      }
    });
  }

  @override
  void dispose() {
    _title.dispose();
    super.dispose();
  }

  Future<void> _stop() async {
    final stopped = await _session.stop();
    if (!mounted || !stopped) return;
    Navigator.pop(context);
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
      latest.copyWith(
        tags: latest.tags.where((item) => item != tag).toList(),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final text = AppConstants.textColor(context);
    return ListenableBuilder(
      listenable: Listenable.merge([_session, NoteStore.instance]),
      builder: (context, _) {
        final linked = _session.linked;
        final note =
            NoteStore.instance.find(widget.note.id) ?? widget.note;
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
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(),
                      onPressed: () => Navigator.of(context).pop(),
                      icon: Icon(Icons.arrow_back, color: text),
                    ),
                  ),
                  TextField(
                    controller: _title,
                    style: TextStyle(
                      color: text,
                      fontSize: 28,
                      fontWeight: FontWeight.w700,
                    ),
                    decoration: const InputDecoration(
                      border: InputBorder.none,
                      hintText: 'New note',
                    ),
                  ),
                  const SizedBox(height: 8),
                  Wrap(
                    spacing: 8,
                    runSpacing: 8,
                    children: [
                      contactIconButton(
                        onTap: () async {
                          final picked = await showLinkContactsSheet(
                            context,
                            selectedIds: linked.map((item) => item.id).toList(),
                          );
                          if (!mounted) return;
                          _session.setLinked(picked);
                        },
                      ),
                      for (final contact in linked)
                        LinkedContactPill(
                          contact: contact,
                          onRemove: () => _session.removeLinked(contact),
                        ),
                      for (final tag in note.tags)
                        InputChip(
                          label: Text(tag),
                          onDeleted: () => _removeTag(note, tag),
                          deleteIconColor: AppConstants.textMutedColor(context),
                          backgroundColor: AppConstants.elevatedColor(context),
                          side: BorderSide(
                            color: AppConstants.borderColor(context),
                          ),
                          labelStyle: TextStyle(
                            color: text,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ActionChip(
                        onPressed: () => _addTag(note),
                        avatar: const Icon(Icons.add, size: 16),
                        label: const Text('Add tag'),
                        backgroundColor: AppConstants.elevatedColor(context),
                        side: BorderSide(
                          color: AppConstants.borderColor(context),
                        ),
                        labelStyle: TextStyle(
                          color: text,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                  if (_session.error != null) ...[
                    const SizedBox(height: 12),
                    Text(
                      _session.error!,
                      style: const TextStyle(color: Color(0xFFFCA5A5)),
                    ),
                  ],
                  const Spacer(),
                  GlassRecorderBar(
                    child: Row(
                      children: [
                        IconButton(
                          onPressed: _session.busy
                              ? null
                              : _session.togglePause,
                          icon: Icon(
                            _session.paused
                                ? Icons.play_arrow
                                : Icons.pause,
                            color: const Color(0xFF0A0A0A),
                          ),
                        ),
                        Expanded(
                          child: ValueListenableBuilder<List<double>>(
                            valueListenable: _session.levelsListenable,
                            builder: (context, levels, _) {
                              return NoteWaveform(levels: levels);
                            },
                          ),
                        ),
                        Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 8),
                          child: Text(
                            _session.clock,
                            style: const TextStyle(
                              color: Color(0xFF0A0A0A),
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                        ),
                        IconButton(
                          onPressed: _session.busy ? null : _stop,
                          icon: const Icon(
                            Icons.stop_circle,
                            color: Color(0xFFB91C1C),
                            size: 32,
                          ),
                        ),
                      ],
                    ),
                  ),
                  const Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: Text(
                      'Saves on this phone, then uploads and transcribes when you are online.',
                      textAlign: TextAlign.center,
                      style: TextStyle(
                        color: AppConstants.textMuted,
                        fontSize: 11,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
