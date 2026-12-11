import 'dart:io';
import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_lucide_animated/flutter_lucide_animated.dart' as lucide;

import '../../core/app_constants.dart';
import '../../core/tap_icon.dart';
import '../contacts/contact_store.dart';
import '../contacts/saved_contact.dart';
import 'note_detail_page.dart';
import 'note_store.dart';
import 'note_sync.dart';
import 'record_note_page.dart';
import 'saved_note.dart';

const _weekdays = ['Monday', 'Tuesday', 'Wednesday', 'Thursday', 'Friday', 'Saturday', 'Sunday'];
const _months = ['Jan', 'Feb', 'Mar', 'Apr', 'May', 'Jun', 'Jul', 'Aug', 'Sep', 'Oct', 'Nov', 'Dec'];

class NotesPage extends StatefulWidget {
  const NotesPage({super.key});

  @override
  State<NotesPage> createState() => _NotesPageState();
}

class _NotesPageState extends State<NotesPage> {
  final _navigatorKey = GlobalKey<NavigatorState>();

  @override
  Widget build(BuildContext context) {
    return NavigatorPopHandler(
      onPopWithResult: (result) {
        final shell = Scaffold.maybeOf(context);
        if (shell != null && shell.isDrawerOpen) {
          shell.closeDrawer();
          return;
        }
        _navigatorKey.currentState?.pop(result);
      },
      child: Navigator(
        key: _navigatorKey,
        onGenerateRoute: (settings) {
          return MaterialPageRoute<void>(
            settings: settings,
            builder: (_) => const _NotesList(),
          );
        },
      ),
    );
  }
}

class _NotesList extends StatefulWidget {
  const _NotesList();

  @override
  State<_NotesList> createState() => _NotesListState();
}

class _NotesListState extends State<_NotesList> {
  final _search = TextEditingController();

  @override
  void initState() {
    super.initState();
    NoteStore.instance.ensureLoaded();
    ContactStore.instance.ensureLoaded();
    NoteSync.instance.watch();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = AppConstants.textColor(context);
    return Scaffold(
      backgroundColor: AppConstants.backgroundColor(context),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: Listenable.merge([NoteStore.instance, ContactStore.instance]),
          builder: (context, _) {
            final query = _search.text.trim().toLowerCase();
            final notes = NoteStore.instance.notes
                .where((note) => query.isEmpty || note.title.toLowerCase().contains(query))
                .toList();
            final groups = _groupByDay(notes);
            return Stack(
              children: [
                Column(
                  crossAxisAlignment: CrossAxisAlignment.stretch,
                  children: [
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 8, 20, 0),
                      child: Text(
                        textAlign: TextAlign.center,
                        'My AI Notes',
                        style: TextStyle(color: text, fontSize: 20, fontWeight: FontWeight.w700),
                      ),
                    ),
                    Padding(
                      padding: const EdgeInsets.fromLTRB(20, 12, 20, 8),
                      child: DecoratedBox(
                        decoration: BoxDecoration(
                          color: AppConstants.cardColor(context),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(color: AppConstants.borderColor(context)),
                        ),
                        child: TextField(
                          controller: _search,
                          onChanged: (_) => setState(() {}),
                          style: TextStyle(color: text),
                          decoration: InputDecoration(
                            hintText: 'Search notes',
                            hintStyle: TextStyle(color: AppConstants.textSecondaryColor(context)),
                            prefixIcon: Icon(Icons.search, color: text),
                            border: InputBorder.none,
                            contentPadding: const EdgeInsets.symmetric(vertical: 14),
                          ),
                        ),
                      ),
                    ),
                    Expanded(
                      child: notes.isEmpty
                          ? Center(
                              child: Text(
                                query.isEmpty
                                    ? 'Your recorded notes will show up here.'
                                    : 'No notes match that search.',
                                style: TextStyle(color: AppConstants.textSecondaryColor(context)),
                              ),
                            )
                          : ListView(
                              padding: const EdgeInsets.fromLTRB(20, 8, 20, 180),
                              children: [
                                for (final group in groups) ...[
                                  Padding(
                                    padding: const EdgeInsets.fromLTRB(4, 12, 4, 8),
                                    child: Text(
                                      group.label,
                                      style: TextStyle(
                                        color: AppConstants.textSecondaryColor(context),
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                  for (final note in group.notes) ...[
                                    _NoteTile(note: note),
                                    const SizedBox(height: 8),
                                  ],
                                ],
                              ],
                            ),
                    ),
                  ],
                ),
                Positioned(
                  left: 0,
                  right: 0,
                  bottom: 96,
                  child: Center(child: _RecordNowButton(onPressed: _record)),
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
    await Navigator.of(context).push(
      MaterialPageRoute<void>(builder: (_) => RecordNotePage(note: note)),
    );
  }
}

class _RecordNowButton extends StatelessWidget {
  const _RecordNowButton({required this.onPressed});

  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        boxShadow: const [
          BoxShadow(color: Color(0x40000000), blurRadius: 30, offset: Offset(0, 10)),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(999),
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
          child: Material(
            color: Colors.transparent,
            child: InkWell(
              onTap: onPressed,
              customBorder: const StadiumBorder(),
              child: Ink(
                decoration: BoxDecoration(
                  borderRadius: BorderRadius.circular(999),
                  gradient: const LinearGradient(
                    begin: Alignment.topLeft,
                    end: Alignment.bottomRight,
                    colors: [Color(0x8CFFFFFF), Color(0x2EFFFFFF), Color(0x47FFFFFF)],
                    stops: [0, 0.42, 1],
                  ),
                  border: Border.all(color: const Color(0x73FFFFFF)),
                ),
                child: const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 22, vertical: 14),
                  child: Row(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Icon(Icons.mic, color: Color(0xFF0A0A0A)),
                      SizedBox(width: 8),
                      Text(
                        'Record now',
                        style: TextStyle(
                          color: Color(0xFF0A0A0A),
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _DayGroup {
  const _DayGroup(this.label, this.notes);
  final String label;
  final List<SavedNote> notes;
}

List<_DayGroup> _groupByDay(List<SavedNote> notes) {
  final groups = <_DayGroup>[];
  for (final note in notes) {
    final label = _dayLabel(note.createdAt.toLocal());
    if (groups.isEmpty || groups.last.label != label) {
      groups.add(_DayGroup(label, [note]));
    } else {
      groups.last.notes.add(note);
    }
  }
  return groups;
}

String _dayLabel(DateTime local) {
  final now = DateTime.now();
  final today = DateTime(now.year, now.month, now.day);
  final day = DateTime(local.year, local.month, local.day);
  if (day == today) return 'Today';
  if (day == today.subtract(const Duration(days: 1))) return 'Yesterday';
  return '${_weekdays[local.weekday - 1]} - ${local.day} ${_months[local.month - 1]} ${local.year}';
}

class _NoteTile extends StatelessWidget {
  const _NoteTile({required this.note});

  final SavedNote note;

  @override
  Widget build(BuildContext context) {
    final text = AppConstants.textColor(context);
    final when = note.createdAt.toLocal();
    final time =
        '${when.hour.toString().padLeft(2, '0')}:${when.minute.toString().padLeft(2, '0')}';
    final contacts = ContactStore.instance.contacts
        .where((contact) => note.contactIds.contains(contact.id))
        .toList();
    return Dismissible(
      key: ValueKey(note.id),
      direction: DismissDirection.endToStart,
      onDismissed: (_) => NoteStore.instance.delete(note.id),
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 20),
        decoration: BoxDecoration(
          color: const Color(0xFFB91C1C),
          borderRadius: BorderRadius.circular(16),
        ),
        child: const Icon(Icons.delete, color: Colors.white),
      ),
      child: Material(
        color: AppConstants.cardColor(context),
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: () {
            Navigator.of(context).push(
              MaterialPageRoute<void>(builder: (_) => NoteDetailPage(noteId: note.id)),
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
                        style: TextStyle(color: text, fontWeight: FontWeight.w700, fontSize: 16),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        time,
                        style: TextStyle(
                          color: AppConstants.textSecondaryColor(context),
                          fontSize: 13,
                        ),
                      ),
                    ],
                  ),
                ),
                if (contacts.isNotEmpty) _AvatarStack(contacts: contacts),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _AvatarStack extends StatelessWidget {
  const _AvatarStack({required this.contacts});

  final List<SavedContact> contacts;

  @override
  Widget build(BuildContext context) {
    final shown = contacts.take(4).toList();
    const size = 28.0;
    const overlap = 16.0;
    final width = size + (shown.length - 1) * overlap;
    return SizedBox(
      width: width,
      height: size,
      child: Stack(
        children: [
          for (var i = 0; i < shown.length; i++)
            Positioned(left: i * overlap, child: _MiniAvatar(contact: shown[i], size: size)),
        ],
      ),
    );
  }
}

class _MiniAvatar extends StatelessWidget {
  const _MiniAvatar({required this.contact, required this.size});

  final SavedContact contact;
  final double size;

  @override
  Widget build(BuildContext context) {
    final photo = contact.photoPath;
    final hasPhoto = photo != null && photo.isNotEmpty && File(photo).existsSync();
    return CircleAvatar(
      radius: size / 2,
      backgroundColor: AppConstants.btnSecondaryColor(context),
      backgroundImage: hasPhoto ? FileImage(File(photo)) : null,
      child: hasPhoto
          ? null
          : TapIcon(lucide.user, size: 14, color: AppConstants.textColor(context)),
    );
  }
}
