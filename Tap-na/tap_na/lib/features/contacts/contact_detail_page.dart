import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';

import '../../core/app_constants.dart';
import 'contact_store.dart';
import 'saved_contact.dart';

class ContactDetailPage extends StatefulWidget {
  const ContactDetailPage({super.key, required this.contactId});

  final String contactId;

  @override
  State<ContactDetailPage> createState() => _ContactDetailPageState();
}

class _ContactDetailPageState extends State<ContactDetailPage> {
  final _name = TextEditingController();
  final _phone = TextEditingController();
  final _email = TextEditingController();
  final _company = TextEditingController();
  final _note = TextEditingController();
  final _player = AudioPlayer();
  SavedContact? _contact;
  bool _ready = false;
  bool _playing = false;

  @override
  void initState() {
    super.initState();
    _player.onPlayerComplete.listen((_) {
      if (mounted) setState(() => _playing = false);
    });
    _load();
  }

  Future<void> _load() async {
    await ContactStore.instance.ensureLoaded();
    final contact = ContactStore.instance.find(widget.contactId);
    if (!mounted) return;
    _contact = contact;
    if (contact != null) {
      _name.text = contact.name;
      _phone.text = contact.phone;
      _email.text = contact.email;
      _company.text = contact.company;
      _note.text = contact.note;
    }
    setState(() => _ready = true);
  }

  @override
  void dispose() {
    _name.dispose();
    _phone.dispose();
    _email.dispose();
    _company.dispose();
    _note.dispose();
    _player.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final contact = _contact;
    return Scaffold(
      backgroundColor: AppConstants.bg,
      appBar: AppBar(
        backgroundColor: AppConstants.bg,
        foregroundColor: Colors.white,
        title: Text(contact?.displayName ?? 'Contact'),
      ),
      body: !_ready
          ? const Center(child: CircularProgressIndicator(color: Colors.white))
          : contact == null
          ? const Center(
              child: Text(
                'This contact is no longer saved.',
                style: TextStyle(color: AppConstants.textSecondary),
              ),
            )
          : ListView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
              children: [
                if (contact.photoPath != null &&
                    File(contact.photoPath!).existsSync())
                  ClipRRect(
                    borderRadius: BorderRadius.circular(16),
                    child: Image.file(
                      File(contact.photoPath!),
                      height: 180,
                      width: double.infinity,
                      fit: BoxFit.cover,
                    ),
                  ),
                const SizedBox(height: 12),
                Text(
                  contact.sourceLabel,
                  style: const TextStyle(
                    color: AppConstants.textMuted,
                    fontSize: 12,
                  ),
                ),
                const SizedBox(height: 12),
                _field('Name', _name),
                _field('Phone', _phone),
                _field('Email', _email),
                _field('Company', _company),
                _field('Note', _note, lines: 4),
                if (contact.audioPath != null &&
                    File(contact.audioPath!).existsSync()) ...[
                  const SizedBox(height: 8),
                  FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: AppConstants.btnSecondary,
                      foregroundColor: Colors.white,
                      minimumSize: const Size.fromHeight(48),
                      shape: const StadiumBorder(),
                    ),
                    onPressed: () => _toggleAudio(contact.audioPath!),
                    icon: Icon(
                      _playing ? Icons.pause : Icons.play_arrow,
                      color: Colors.white,
                    ),
                    label: Text(_playing ? 'Stop note' : 'Play note'),
                  ),
                ],
                const SizedBox(height: 16),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: Colors.black,
                    minimumSize: const Size.fromHeight(48),
                    shape: const StadiumBorder(),
                  ),
                  onPressed: _save,
                  child: const Text('Save'),
                ),
                TextButton(
                  onPressed: _delete,
                  child: const Text(
                    'Delete contact',
                    style: TextStyle(color: Color(0xFFFCA5A5)),
                  ),
                ),
              ],
            ),
    );
  }

  Widget _field(
    String label,
    TextEditingController controller, {
    int lines = 1,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextField(
        controller: controller,
        minLines: lines,
        maxLines: lines,
        style: const TextStyle(color: Colors.white),
        decoration: InputDecoration(
          labelText: label,
          labelStyle: const TextStyle(color: AppConstants.textSecondary),
          enabledBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: AppConstants.border),
          ),
          focusedBorder: OutlineInputBorder(
            borderRadius: BorderRadius.circular(12),
            borderSide: const BorderSide(color: Colors.white),
          ),
        ),
      ),
    );
  }

  Future<void> _save() async {
    final contact = _contact;
    if (contact == null) return;
    final next = contact.copyWith(
      name: _name.text.trim(),
      phone: _phone.text.trim(),
      email: _email.text.trim(),
      company: _company.text.trim(),
      note: _note.text.trim(),
    );
    await ContactStore.instance.update(next);
    if (!mounted) return;
    setState(() => _contact = next);
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        backgroundColor: AppConstants.card,
        content: Text('Contact saved'),
      ),
    );
  }

  Future<void> _delete() async {
    final contact = _contact;
    if (contact == null) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) {
        return AlertDialog(
          backgroundColor: AppConstants.card,
          title: const Text(
            'Delete contact?',
            style: TextStyle(color: Colors.white),
          ),
          content: const Text(
            'This removes the contact saved in Tap Na.',
            style: TextStyle(color: AppConstants.textSecondary),
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            TextButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Delete'),
            ),
          ],
        );
      },
    );
    if (confirmed != true) return;
    await ContactStore.instance.delete(contact.id);
    if (!mounted) return;
    Navigator.pop(context);
  }

  Future<void> _toggleAudio(String path) async {
    if (_playing) {
      await _player.stop();
      if (mounted) setState(() => _playing = false);
      return;
    }
    await _player.play(DeviceFileSource(path));
    if (mounted) setState(() => _playing = true);
  }
}
