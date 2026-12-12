import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/app_constants.dart';
import 'contact_store.dart';
import 'enrichment_review_page.dart';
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
  final _title = TextEditingController();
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
    ContactStore.instance.addListener(_syncFromStore);
    _load();
  }

  void _syncFromStore() {
    final contact = ContactStore.instance.find(widget.contactId);
    if (!mounted || contact == null) return;
    setState(() => _contact = contact);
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
      _title.text = contact.title;
      _note.text = contact.note;
    }
    setState(() => _ready = true);
  }

  @override
  void dispose() {
    ContactStore.instance.removeListener(_syncFromStore);
    _name.dispose();
    _phone.dispose();
    _email.dispose();
    _company.dispose();
    _title.dispose();
    _note.dispose();
    _player.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final contact = _contact;
    if (contact == null) return;
    final next = contact.copyWith(
      name: _name.text.trim(),
      phone: _phone.text.trim(),
      email: _email.text.trim(),
      company: _company.text.trim(),
      title: _title.text.trim(),
      note: _note.text.trim(),
    );
    await ContactStore.instance.update(next);
    if (!mounted) return;
    setState(() => _contact = next);
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Contact saved')));
  }

  ImageProvider? _avatarProvider(SavedContact contact) {
    final path = contact.photoPath;
    if (path != null && File(path).existsSync()) return FileImage(File(path));
    if (contact.photoUrl.isNotEmpty) return NetworkImage(contact.photoUrl);
    return null;
  }

  ImageProvider? _bannerProvider(SavedContact contact) {
    final path = contact.bannerPath;
    if (path != null && File(path).existsSync()) return FileImage(File(path));
    if (contact.bannerUrl.isNotEmpty) return NetworkImage(contact.bannerUrl);
    return null;
  }

  ImageProvider? _logoProvider(SavedContact contact) {
    final path = contact.logoPath;
    if (path != null && File(path).existsSync()) return FileImage(File(path));
    if (contact.logoUrl.isNotEmpty) return NetworkImage(contact.logoUrl);
    return null;
  }

  @override
  Widget build(BuildContext context) {
    final contact = _contact;
    final text = AppConstants.textColor(context);
    return Scaffold(
      backgroundColor: AppConstants.backgroundColor(context),
      body: !_ready
          ? const Center(child: CircularProgressIndicator())
          : contact == null
          ? const Center(child: Text('This contact is no longer saved.'))
          : CustomScrollView(
              slivers: [
                SliverAppBar(
                  expandedHeight: 200,
                  pinned: true,
                  backgroundColor: AppConstants.backgroundColor(context),
                  foregroundColor: text,
                  flexibleSpace: FlexibleSpaceBar(
                    background: Stack(
                      fit: StackFit.expand,
                      children: [
                        DecoratedBox(
                          decoration: BoxDecoration(
                            image: _bannerProvider(contact) != null
                                ? DecorationImage(
                                    image: _bannerProvider(contact)!,
                                    fit: BoxFit.cover,
                                  )
                                : null,
                            gradient: _bannerProvider(contact) == null
                                ? LinearGradient(
                                    begin: Alignment.topLeft,
                                    end: Alignment.bottomRight,
                                    colors: [
                                      AppConstants.cardColor(context),
                                      AppConstants.btnSecondaryColor(context),
                                    ],
                                  )
                                : null,
                          ),
                        ),
                        const DecoratedBox(
                          decoration: BoxDecoration(
                            gradient: LinearGradient(
                              begin: Alignment.topCenter,
                              end: Alignment.bottomCenter,
                              colors: [Colors.transparent, Color(0x99000000)],
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 32),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Transform.translate(
                          offset: const Offset(0, -36),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              CircleAvatar(
                                radius: 44,
                                backgroundColor: AppConstants.cardColor(
                                  context,
                                ),
                                backgroundImage: _avatarProvider(contact),
                                child: _avatarProvider(contact) == null
                                    ? Text(
                                        contact.initials,
                                        style: TextStyle(
                                          color: text,
                                          fontSize: 28,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      )
                                    : null,
                              ),
                              const Spacer(),
                              if (_logoProvider(contact) != null)
                                ClipRRect(
                                  borderRadius: BorderRadius.circular(10),
                                  child: Image(
                                    image: _logoProvider(contact)!,
                                    width: 48,
                                    height: 48,
                                    fit: BoxFit.contain,
                                  ),
                                ),
                            ],
                          ),
                        ),
                        Text(
                          contact.displayName,
                          style: TextStyle(
                            color: text,
                            fontSize: 28,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        if (contact.title.trim().isNotEmpty)
                          Text(
                            contact.title,
                            style: TextStyle(
                              color: AppConstants.textSecondaryColor(context),
                            ),
                          ),
                        Text(
                          contact.company,
                          style: TextStyle(
                            color: AppConstants.textSecondaryColor(context),
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                        if (contact.needsEnrichmentReview) ...[
                          const SizedBox(height: 12),
                          OutlinedButton(
                            onPressed: () {
                              Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) => EnrichmentReviewPage(
                                    contactId: contact.id,
                                  ),
                                ),
                              );
                            },
                            child: Text(
                              contact.enrichmentStatus == 'enriching'
                                  ? 'Enrichment in progress — review'
                                  : 'Review suggestions',
                            ),
                          ),
                        ],
                        const SizedBox(height: 16),
                        Wrap(
                          spacing: 8,
                          runSpacing: 8,
                          children: [
                            if (contact.phone.isNotEmpty)
                              ActionChip(
                                label: Text(contact.phone),
                                onPressed: () => launchUrl(
                                  Uri.parse('tel:${contact.phone}'),
                                ),
                              ),
                            if (contact.email.isNotEmpty)
                              ActionChip(
                                label: Text(contact.email),
                                onPressed: () => launchUrl(
                                  Uri.parse('mailto:${contact.email}'),
                                ),
                              ),
                            if (contact.linkedinUrl.isNotEmpty)
                              ActionChip(
                                label: const Text('LinkedIn'),
                                onPressed: () => launchUrl(
                                  Uri.parse(contact.linkedinUrl),
                                  mode: LaunchMode.externalApplication,
                                ),
                              ),
                            if (contact.website.isNotEmpty)
                              ActionChip(
                                label: const Text('Website'),
                                onPressed: () => launchUrl(
                                  Uri.parse(contact.website),
                                  mode: LaunchMode.externalApplication,
                                ),
                              ),
                          ],
                        ),
                        const SizedBox(height: 20),
                        _field('Name', _name, text),
                        _field('Title', _title, text),
                        _field('Phone', _phone, text),
                        _field('Email', _email, text),
                        _field('Company', _company, text),
                        _field('Note', _note, text, lines: 4),
                        if (contact.audioPath != null &&
                            File(contact.audioPath!).existsSync()) ...[
                          const SizedBox(height: 8),
                          FilledButton.icon(
                            style: FilledButton.styleFrom(
                              backgroundColor: AppConstants.btnSecondaryColor(
                                context,
                              ),
                              foregroundColor: text,
                              minimumSize: const Size.fromHeight(48),
                              shape: const StadiumBorder(),
                            ),
                            onPressed: () async {
                              if (_playing) {
                                await _player.pause();
                                setState(() => _playing = false);
                                return;
                              }
                              await _player.play(
                                DeviceFileSource(contact.audioPath!),
                              );
                              setState(() => _playing = true);
                            },
                            icon: Icon(
                              _playing ? Icons.pause : Icons.play_arrow,
                            ),
                            label: Text(
                              _playing ? 'Pause note' : 'Play voice note',
                            ),
                          ),
                        ],
                        const SizedBox(height: 16),
                        FilledButton(
                          onPressed: _save,
                          style: FilledButton.styleFrom(
                            backgroundColor: Colors.white,
                            foregroundColor: Colors.black,
                            minimumSize: const Size.fromHeight(48),
                            shape: const StadiumBorder(),
                          ),
                          child: const Text('Save'),
                        ),
                      ],
                    ),
                  ),
                ),
              ],
            ),
    );
  }

  Widget _field(
    String label,
    TextEditingController controller,
    Color text, {
    int lines = 1,
  }) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: TextField(
        controller: controller,
        maxLines: lines,
        style: TextStyle(color: text),
        decoration: InputDecoration(
          labelText: label,
          labelStyle: TextStyle(color: AppConstants.textSecondaryColor(context)),
          filled: true,
          fillColor: AppConstants.elevatedColor(context),
          border: OutlineInputBorder(
            borderRadius: BorderRadius.circular(14),
            borderSide: BorderSide.none,
          ),
        ),
      ),
    );
  }
}
