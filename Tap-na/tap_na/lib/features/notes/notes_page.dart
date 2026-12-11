import 'package:flutter/material.dart';

import '../../core/app_constants.dart';
import 'note_detail_page.dart';
import 'note_store.dart';
import 'note_sync.dart';
import 'record_note_page.dart';
import 'saved_note.dart';

class NotesPage extends StatefulWidget {
  const NotesPage({super.key});

  @override
  State<NotesPage> createState() => _NotesPageState();
}

class _NotesPageState extends State<NotesPage> {
  @override
  void initState() {
    super.initState();
    NoteStore.instance.ensureLoaded();
    NoteSync.instance.watch();
  }

  @override
  Widget build(BuildContext context) {
    final text = AppConstants.textColor(context);
    return Scaffold(
      backgroundColor: AppConstants.backgroundColor(context),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: NoteStore.instance,
          builder: (context, _) {
            final notes = NoteStore.instance.notes;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
                  child: Text(
                    textAlign: TextAlign.center,
                    'My AI Notes',
                    style: TextStyle(
                      color: text,
                      fontSize: 28,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Expanded(
                  child: notes.isEmpty
                      ? Center(
                          child: Text(
                            'Your recorded notes will show up here.',
                            style: TextStyle(
                              color: AppConstants.textSecondaryColor(context),
                            ),
                          ),
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
                          itemCount: notes.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 8),
                          itemBuilder: (context, index) =>
                              _NoteTile(note: notes[index]),
                        ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 24),
                  child: FilledButton(
                    style: FilledButton.styleFrom(
                      backgroundColor: Colors.white,
                      foregroundColor: Colors.black,
                      minimumSize: const Size.fromHeight(56),
                      shape: const StadiumBorder(),
                      textStyle: const TextStyle(
                        fontSize: 18,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    onPressed: _record,
                    child: const Text('Record now'),
                  ),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Future<void> _record() async {
    final note = await NoteStore.instance.create();
    if (!mounted) return;
    await Navigator.of(
      context,
    ).push(MaterialPageRoute<void>(builder: (_) => RecordNotePage(note: note)));
  }
}

class _NoteTile extends StatelessWidget {
  const _NoteTile({required this.note});

  final SavedNote note;

  @override
  Widget build(BuildContext context) {
    final text = AppConstants.textColor(context);
    final when = note.createdAt.toLocal();
    final stamp =
        '${when.year}-${when.month.toString().padLeft(2, '0')}-${when.day.toString().padLeft(2, '0')}  ${when.hour.toString().padLeft(2, '0')}:${when.minute.toString().padLeft(2, '0')}';
    return Material(
      color: AppConstants.cardColor(context),
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () {
          Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => NoteDetailPage(noteId: note.id),
            ),
          );
        },
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      note.title,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: text,
                        fontWeight: FontWeight.w700,
                        fontSize: 16,
                      ),
                    ),
                    const SizedBox(height: 4),
                    Text(
                      note.isProcessing
                          ? 'Processing · $stamp'
                          : note.isPending
                          ? 'Saved on this phone · $stamp'
                          : note.error.isNotEmpty
                          ? 'Audio saved · $stamp'
                          : stamp,
                      style: TextStyle(
                        color: AppConstants.textSecondaryColor(context),
                        fontSize: 13,
                      ),
                    ),
                  ],
                ),
              ),
              Icon(
                Icons.chevron_right,
                color: AppConstants.textMutedColor(context),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
