import 'package:flutter/material.dart';

import '../../core/app_constants.dart';
import '../contacts/contact_store.dart';
import 'note_contacts.dart';
import 'note_recording_session.dart';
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
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (!_session.isActive || _session.note?.id != widget.note.id) {
        _session.start(widget.note).then((_) {
          if (!mounted) return;
          if (_title.text != _session.title) {
            _title.text = _session.title;
          }
        });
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

  @override
  Widget build(BuildContext context) {
    final text = AppConstants.textColor(context);
    return ListenableBuilder(
      listenable: _session,
      builder: (context, _) {
        final linked = _session.linked;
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
