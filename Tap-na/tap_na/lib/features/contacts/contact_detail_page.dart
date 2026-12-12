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
  final _about = TextEditingController();
  final _location = TextEditingController();
  final _note = TextEditingController();
  final _website = TextEditingController();
  final _linkedin = TextEditingController();
  final _player = AudioPlayer();
  SavedContact? _contact;
  bool _ready = false;
  bool _playing = false;
  bool _editing = false;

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
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      setState(() => _contact = contact);
      if (!_editing) _fillControllers(contact);
    });
  }

  void _fillControllers(SavedContact contact) {
    _name.text = contact.name;
    _phone.text = contact.phone;
    _email.text = contact.email;
    _company.text = contact.company;
    _title.text = contact.title;
    _about.text = contact.about;
    _location.text = contact.location;
    _note.text = contact.note;
    _website.text = contact.website;
    _linkedin.text = contact.linkedinUrl;
  }

  Future<void> _load() async {
    await ContactStore.instance.ensureLoaded();
    final contact = ContactStore.instance.find(widget.contactId);
    if (!mounted) return;
    _contact = contact;
    if (contact != null) _fillControllers(contact);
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
    _about.dispose();
    _location.dispose();
    _note.dispose();
    _website.dispose();
    _linkedin.dispose();
    _player.dispose();
    super.dispose();
  }

  Future<void> _save() async {
    final contact = _contact;
    if (contact == null) return;
    final about = _about.text.trim();
    final next = contact.copyWith(
      name: _name.text.trim(),
      phone: _phone.text.trim(),
      email: _email.text.trim(),
      company: _company.text.trim(),
      title: _title.text.trim(),
      about: about.length > 160 ? '${about.substring(0, 157)}…' : about,
      location: _location.text.trim(),
      note: _note.text.trim(),
      website: _website.text.trim(),
      linkedinUrl: _linkedin.text.trim(),
    );
    await ContactStore.instance.update(next);
    if (!mounted) return;
    setState(() {
      _contact = next;
      _editing = false;
    });
    ScaffoldMessenger.of(
      context,
    ).showSnackBar(const SnackBar(content: Text('Contact saved')));
  }

  ImageProvider? _avatarProvider(SavedContact contact) {
    final path = contact.photoPath;
    if (path != null && File(path).existsSync()) return FileImage(File(path));
    if (contact.photoUrl.isNotEmpty) return NetworkImage(contact.photoUrl);
    final logoPath = contact.logoPath;
    if (logoPath != null && File(logoPath).existsSync()) {
      return FileImage(File(logoPath));
    }
    if (contact.logoUrl.isNotEmpty) return NetworkImage(contact.logoUrl);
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

  Future<void> _open(Uri uri) async {
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  Future<void> _meetingInvite(SavedContact contact) async {
    final email = contact.email.trim();
    if (email.isEmpty) return;
    final subject = Uri.encodeComponent('Meeting with ${contact.displayName}');
    final body = Uri.encodeComponent(
      'Hi ${contact.displayName},\n\n'
      'Would you be available for a meeting?\n\n'
      'Thanks',
    );
    await _open(Uri.parse('mailto:$email?subject=$subject&body=$body'));
  }

  @override
  Widget build(BuildContext context) {
    final contact = _contact;
    final text = AppConstants.textColor(context);
    final muted = AppConstants.textSecondaryColor(context);
    return Scaffold(
      backgroundColor: AppConstants.backgroundColor(context),
      body: !_ready
          ? const Center(child: CircularProgressIndicator())
          : contact == null
          ? const Center(child: Text('This contact is no longer saved.'))
          : CustomScrollView(
              slivers: [
                SliverAppBar(
                  expandedHeight: 180,
                  pinned: true,
                  backgroundColor: AppConstants.backgroundColor(context),
                  foregroundColor: text,
                  actions: [
                    TextButton(
                      onPressed: () {
                        if (_editing) {
                          _save();
                        } else {
                          setState(() => _editing = true);
                        }
                      },
                      child: Text(_editing ? 'Save' : 'Edit'),
                    ),
                  ],
                  flexibleSpace: FlexibleSpaceBar(
                    background: DecoratedBox(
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
                      child: const DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [Colors.transparent, Color(0x99000000)],
                          ),
                        ),
                      ),
                    ),
                  ),
                ),
                SliverToBoxAdapter(
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(20, 0, 20, 40),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Transform.translate(
                          offset: const Offset(0, -40),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              CircleAvatar(
                                radius: 52,
                                backgroundColor: AppConstants.cardColor(
                                  context,
                                ),
                                backgroundImage: _avatarProvider(contact),
                                child: _avatarProvider(contact) == null
                                    ? Text(
                                        contact.initials,
                                        style: TextStyle(
                                          color: text,
                                          fontSize: 30,
                                          fontWeight: FontWeight.w800,
                                        ),
                                      )
                                    : null,
                              ),
                              const Spacer(),
                              if (_logoProvider(contact) != null &&
                                  _avatarProvider(contact) !=
                                      _logoProvider(contact))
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
                            fontSize: 26,
                            fontWeight: FontWeight.w800,
                          ),
                        ),
                        if (contact.title.trim().isNotEmpty)
                          Text(contact.title, style: TextStyle(color: muted)),
                        Text(
                          contact.company,
                          style: TextStyle(
                            color: muted,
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
                        if (contact.shortAbout.isNotEmpty) ...[
                          const SizedBox(height: 16),
                          Container(
                            width: double.infinity,
                            padding: const EdgeInsets.all(14),
                            decoration: BoxDecoration(
                              color: AppConstants.elevatedColor(context),
                              borderRadius: BorderRadius.circular(16),
                              border: Border.all(
                                color: AppConstants.borderColor(context),
                              ),
                            ),
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'ABOUT',
                                  style: TextStyle(
                                    color: muted,
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 0.8,
                                  ),
                                ),
                                const SizedBox(height: 6),
                                Text(
                                  contact.shortAbout,
                                  style: TextStyle(color: text, height: 1.35),
                                ),
                              ],
                            ),
                          ),
                        ],
                        const SizedBox(height: 16),
                        if (contact.whatsappNumber.isNotEmpty)
                          _linkRow(
                            context,
                            icon: Icons.chat,
                            label: 'WhatsApp',
                            detail: contact.phone,
                            onTap: () => _open(
                              Uri.parse(
                                'https://wa.me/${contact.whatsappNumber.replaceAll('+', '')}',
                              ),
                            ),
                          ),
                        if (contact.linkedinUrl.isNotEmpty)
                          _linkRow(
                            context,
                            icon: Icons.work_outline,
                            label: 'LinkedIn',
                            detail: contact.linkedinUrl,
                            onTap: () => _open(Uri.parse(contact.linkedinUrl)),
                          ),
                        if (contact.phone.isNotEmpty)
                          _linkRow(
                            context,
                            icon: Icons.call,
                            label: 'Call',
                            detail: contact.phone,
                            onTap: () =>
                                _open(Uri.parse('tel:${contact.phone}')),
                          ),
                        if (contact.email.isNotEmpty)
                          _linkRow(
                            context,
                            icon: Icons.email_outlined,
                            label: 'Email',
                            detail: contact.email,
                            onTap: () =>
                                _open(Uri.parse('mailto:${contact.email}')),
                          ),
                        if (contact.email.isNotEmpty)
                          _linkRow(
                            context,
                            icon: Icons.event_available,
                            label: 'Meeting',
                            detail: 'Send meeting invite',
                            onTap: () => _meetingInvite(contact),
                          ),
                        if (contact.website.isNotEmpty)
                          _linkRow(
                            context,
                            icon: Icons.language,
                            label: 'Website',
                            detail: contact.website,
                            onTap: () => _open(Uri.parse(contact.website)),
                          ),
                        if (contact.location.isNotEmpty)
                          _linkRow(
                            context,
                            icon: Icons.location_on_outlined,
                            label: 'Location',
                            detail: contact.location,
                            onTap: () => _open(
                              Uri.parse(
                                'https://www.google.com/maps/search/?api=1&query=${Uri.encodeComponent(contact.location)}',
                              ),
                            ),
                          ),
                        if (_editing) ...[
                          const SizedBox(height: 20),
                          Text(
                            'Edit fields',
                            style: TextStyle(
                              color: text,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          const SizedBox(height: 8),
                          _field('Name', _name, text),
                          _field('Position', _title, text),
                          _field('Company', _company, text),
                          _field('Phone', _phone, text),
                          _field('Email', _email, text),
                          _field('About', _about, text, lines: 3),
                          _field('Location', _location, text),
                          _field('Website', _website, text),
                          _field('LinkedIn', _linkedin, text),
                          _field('Private note', _note, text, lines: 3),
                        ],
                        if (contact.audioPath != null &&
                            File(contact.audioPath!).existsSync()) ...[
                          const SizedBox(height: 12),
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
                      ],
                    ),
                  ),
                ),
              ],
            ),
    );
  }

  Widget _linkRow(
    BuildContext context, {
    required IconData icon,
    required String label,
    required String detail,
    required VoidCallback onTap,
  }) {
    final text = AppConstants.textColor(context);
    final muted = AppConstants.textSecondaryColor(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: AppConstants.elevatedColor(context),
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(
              children: [
                Icon(icon, color: text, size: 22),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        label,
                        style: TextStyle(
                          color: text,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      Text(
                        detail,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(color: muted, fontSize: 12),
                      ),
                    ],
                  ),
                ),
                Icon(Icons.chevron_right, color: muted),
              ],
            ),
          ),
        ),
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
      padding: const EdgeInsets.only(bottom: 10),
      child: TextField(
        controller: controller,
        maxLines: lines,
        style: TextStyle(color: text),
        decoration: InputDecoration(
          labelText: label,
          labelStyle: TextStyle(
            color: AppConstants.textSecondaryColor(context),
          ),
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
