import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_contacts/flutter_contacts.dart';
import 'package:flutter_lucide_animated/flutter_lucide_animated.dart' as lucide;
import 'package:record/record.dart';

import '../../core/app_constants.dart';
import '../../core/tap_icon.dart';
import '../contacts/contact_store.dart';
import '../contacts/saved_contact.dart';

class NotesPage extends StatefulWidget {
  const NotesPage({super.key});

  @override
  State<NotesPage> createState() => _NotesPageState();
}

class _NotesPageState extends State<NotesPage> {
  final AudioRecorder _recorder = AudioRecorder();
  Timer? _ticker;
  DateTime? _started;
  SavedContact? _selected;
  bool _recording = false;
  bool _busy = false;
  String? _error;

  @override
  void dispose() {
    _ticker?.cancel();
    _recorder.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final elapsed = _started == null
        ? '00:00'
        : _format(DateTime.now().difference(_started!));
    return Scaffold(
      backgroundColor: AppConstants.bg,
      body: SafeArea(
        child: Padding(
          padding: const EdgeInsets.fromLTRB(24, 24, 24, 24),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              const Text(
                'AI Note taker',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 28,
                  fontWeight: FontWeight.w700,
                ),
              ),
              const SizedBox(height: 8),
              const Text(
                'Record a note, then attach it to a contact.',
                style: TextStyle(color: AppConstants.textSecondary),
              ),
              if (_error != null) ...[
                const SizedBox(height: 16),
                Text(_error!, style: const TextStyle(color: Color(0xFFFCA5A5))),
              ],
              const Spacer(),
              if (_recording) ...[
                const TapIcon(lucide.mic, color: Colors.white, size: 36, loop: true),
                const SizedBox(height: 8),
                Text(
                  elapsed,
                  textAlign: TextAlign.center,
                  style: const TextStyle(
                    color: Colors.white,
                    fontSize: 40,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 20),
                Text(
                  _selected == null
                      ? 'Who is this note about?'
                      : 'Note for ${_selected!.displayName}',
                  textAlign: TextAlign.center,
                  style: const TextStyle(color: Colors.white, fontSize: 16),
                ),
                const SizedBox(height: 12),
                OutlinedButton(
                  style: _outline,
                  onPressed: _busy ? null : _pickContact,
                  child: const Text('Choose contact'),
                ),
                const SizedBox(height: 12),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: Colors.black,
                    minimumSize: const Size.fromHeight(56),
                    shape: const StadiumBorder(),
                  ),
                  onPressed: _busy ? null : _stop,
                  child: const Text('Stop and save'),
                ),
              ] else
                FilledButton.icon(
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: Colors.black,
                    minimumSize: const Size.fromHeight(64),
                    shape: const StadiumBorder(),
                    textStyle: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  onPressed: _busy ? null : _start,
                  icon: const TapIcon(lucide.mic),
                  label: const Text('Record now'),
                ),
              const Spacer(),
            ],
          ),
        ),
      ),
    );
  }

  ButtonStyle get _outline => OutlinedButton.styleFrom(
    foregroundColor: Colors.white,
    side: const BorderSide(color: AppConstants.border),
    minimumSize: const Size.fromHeight(48),
    shape: const StadiumBorder(),
  );

  Future<void> _start() async {
    setState(() {
      _busy = true;
      _error = null;
    });
    try {
      final allowed = await _recorder.hasPermission();
      if (!allowed) {
        if (!mounted) return;
        setState(() => _error = 'Microphone permission is needed to record.');
        return;
      }
      final media = await ContactStore.instance.mediaDirectory();
      final path =
          '${media.path}/note_${DateTime.now().millisecondsSinceEpoch}.m4a';
      await _recorder.start(
        const RecordConfig(encoder: AudioEncoder.aacLc),
        path: path,
      );
      if (!mounted) return;
      setState(() {
        _recording = true;
        _started = DateTime.now();
        _selected = null;
      });
      _ticker?.cancel();
      _ticker = Timer.periodic(const Duration(seconds: 1), (_) {
        if (mounted) setState(() {});
      });
    } catch (_) {
      if (!mounted) return;
      setState(() => _error = 'Could not start recording.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickContact() async {
    final picked = await showNoteContactChooser(context);
    if (!mounted || picked == null) return;
    setState(() => _selected = picked);
  }

  Future<void> _stop() async {
    var contact = _selected;
    if (contact == null) {
      contact = await showNoteContactChooser(context);
      if (!mounted) return;
      if (contact == null) {
        setState(() => _error = 'Choose a contact before saving the note.');
        return;
      }
      setState(() => _selected = contact);
    }
    setState(() => _busy = true);
    try {
      final path = await _recorder.stop();
      _ticker?.cancel();
      if (path != null && path.isNotEmpty) {
        await ContactStore.instance.attachAudio(contact.id, path);
      }
      if (!mounted) return;
      setState(() {
        _recording = false;
        _started = null;
        _selected = null;
        _error = null;
      });
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(
          backgroundColor: AppConstants.card,
          content: Text('Note saved on ${contact.displayName}'),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      setState(() => _error = 'Could not save the recording.');
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  String _format(Duration duration) {
    final minutes = duration.inMinutes.remainder(60).toString().padLeft(2, '0');
    final seconds = duration.inSeconds.remainder(60).toString().padLeft(2, '0');
    return '$minutes:$seconds';
  }
}

Future<SavedContact?> showNoteContactChooser(BuildContext context) {
  return showModalBottomSheet<SavedContact>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppConstants.card,
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (context) => const _ContactChooser(),
  );
}

class _ContactChooser extends StatefulWidget {
  const _ContactChooser();

  @override
  State<_ContactChooser> createState() => _ContactChooserState();
}

enum _ChooserStep { menu, app, phone, create }

class _ContactChooserState extends State<_ContactChooser> {
  _ChooserStep _step = _ChooserStep.menu;
  List<SavedContact> _appContacts = const [];
  List<Contact> _phoneContacts = const [];
  bool _loading = false;
  String? _error;
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _email = TextEditingController();
  final _company = TextEditingController();

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _email.dispose();
    _company.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 16, 20, 20 + bottom),
      child: SizedBox(
        height: 420,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Row(
              children: [
                if (_step != _ChooserStep.menu)
                  IconButton(
                    onPressed: () => setState(() {
                      _step = _ChooserStep.menu;
                      _error = null;
                    }),
                    icon: const TapIcon(lucide.arrow_left, color: Colors.white),
                  ),
                const Expanded(
                  child: Text(
                    'Who is this note about?',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
            const SizedBox(height: 8),
            if (_error != null)
              Text(_error!, style: const TextStyle(color: Color(0xFFFCA5A5))),
            Expanded(child: _body()),
          ],
        ),
      ),
    );
  }

  Widget _body() {
    if (_loading) {
      return const Center(child: CircularProgressIndicator(color: Colors.white));
    }
    switch (_step) {
      case _ChooserStep.menu:
        return Column(
          children: [
            _choice('In-app contacts', lucide.users, _openApp),
            const SizedBox(height: 8),
            _choice('Phone book', lucide.id_card, _openPhone),
            const SizedBox(height: 8),
            _choice('Create new contact', lucide.user_round_plus, () {
              setState(() => _step = _ChooserStep.create);
            }),
          ],
        );
      case _ChooserStep.app:
        if (_appContacts.isEmpty) {
          return const Center(
            child: Text(
              'No contacts saved in the app yet.',
              style: TextStyle(color: AppConstants.textSecondary),
            ),
          );
        }
        return ListView.builder(
          itemCount: _appContacts.length,
          itemBuilder: (context, index) {
            final contact = _appContacts[index];
            return ListTile(
              title: Text(
                contact.displayName,
                style: const TextStyle(color: Colors.white),
              ),
              subtitle: Text(
                contact.phone,
                style: const TextStyle(color: AppConstants.textSecondary),
              ),
              onTap: () => Navigator.pop(context, contact),
            );
          },
        );
      case _ChooserStep.phone:
        if (_phoneContacts.isEmpty) {
          return const Center(
            child: Text(
              'No phone book contacts found.',
              style: TextStyle(color: AppConstants.textSecondary),
            ),
          );
        }
        return ListView.builder(
          itemCount: _phoneContacts.length,
          itemBuilder: (context, index) {
            final contact = _phoneContacts[index];
            final name = (contact.displayName ?? '').trim();
            return ListTile(
              title: Text(
                name.isEmpty ? 'Unnamed contact' : name,
                style: const TextStyle(color: Colors.white),
              ),
              onTap: () => _savePhone(contact),
            );
          },
        );
      case _ChooserStep.create:
        return ListView(
          children: [
            _input('Name', _name),
            _input('Phone', _phone),
            _input('Email', _email),
            _input('Company', _company),
            const SizedBox(height: 8),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: Colors.white,
                foregroundColor: Colors.black,
                shape: const StadiumBorder(),
              ),
              onPressed: _create,
              child: const Text('Save contact'),
            ),
          ],
        );
    }
  }

  Widget _choice(String label, lucide.LucideAnimatedIconData icon, VoidCallback onTap) {
    return Material(
      color: AppConstants.btnSecondary,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 14),
          child: Row(
            children: [
              TapIcon(icon, color: Colors.white),
              const SizedBox(width: 12),
              Text(
                label,
                style: const TextStyle(
                  color: Colors.white,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _input(String label, TextEditingController controller) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: TextField(
        controller: controller,
        style: const TextStyle(color: Colors.white),
        decoration: InputDecoration(
          labelText: label,
          labelStyle: const TextStyle(color: AppConstants.textSecondary),
        ),
      ),
    );
  }

  Future<void> _openApp() async {
    setState(() => _loading = true);
    await ContactStore.instance.ensureLoaded();
    if (!mounted) return;
    setState(() {
      _appContacts = ContactStore.instance.contacts;
      _step = _ChooserStep.app;
      _loading = false;
    });
  }

  Future<void> _openPhone() async {
    setState(() {
      _loading = true;
      _error = null;
    });
    try {
      final status = await FlutterContacts.permissions.request(
        PermissionType.read,
      );
      if (status != PermissionStatus.granted &&
          status != PermissionStatus.limited) {
        if (!mounted) return;
        setState(() {
          _loading = false;
          _error = 'Allow contacts access to pick someone from the phone book.';
          _step = _ChooserStep.menu;
        });
        return;
      }
      final people = await FlutterContacts.getAll(
        properties: {
          ContactProperty.name,
          ContactProperty.phone,
          ContactProperty.email,
          ContactProperty.organization,
        },
      );
      if (!mounted) return;
      setState(() {
        _phoneContacts = people;
        _step = _ChooserStep.phone;
        _loading = false;
      });
    } catch (_) {
      if (!mounted) return;
      setState(() {
        _loading = false;
        _error = 'Could not open the phone book.';
        _step = _ChooserStep.menu;
      });
    }
  }

  Future<void> _savePhone(Contact contact) async {
    final saved = await ContactStore.instance.create(
      source: 'phonebook',
      name: contact.displayName ?? '',
      phone: contact.phones.isEmpty ? '' : contact.phones.first.number,
      email: contact.emails.isEmpty ? '' : contact.emails.first.address,
      company: contact.organizations.isEmpty
          ? ''
          : (contact.organizations.first.name ?? ''),
      title: contact.organizations.isEmpty
          ? ''
          : (contact.organizations.first.jobTitle ?? ''),
    );
    if (!mounted) return;
    Navigator.pop(context, saved);
  }

  Future<void> _create() async {
    if (_name.text.trim().isEmpty) {
      setState(() => _error = 'Add a name for the new contact.');
      return;
    }
    final saved = await ContactStore.instance.create(
      source: 'manual',
      name: _name.text,
      phone: _phone.text,
      email: _email.text,
      company: _company.text,
    );
    if (!mounted) return;
    Navigator.pop(context, saved);
  }
}
