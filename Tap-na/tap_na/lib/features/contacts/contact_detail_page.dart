import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:flutter_lucide_animated/flutter_lucide_animated.dart' as lucide;
import 'package:url_launcher/url_launcher.dart';

import '../../core/app_constants.dart';
import '../../core/tap_icon.dart';
import '../home/brand_icons.dart';
import 'contact_media.dart';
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

  String _websiteDetail(String url) {
    return url
        .replaceFirst(RegExp(r'^https?://', caseSensitive: false), '')
        .replaceFirst(RegExp(r'/+$'), '');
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
          : SafeArea(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(0, 0, 0, 24),
                children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(8, 4, 8, 0),
                    child: Row(
                      children: [
                        IconButton(
                          onPressed: () => Navigator.of(context).pop(),
                          icon: Icon(Icons.arrow_back, color: text),
                        ),
                        const Spacer(),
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
                    ),
                  ),
                  SizedBox(
                    width: double.infinity,
                    child: Stack(
                      alignment: Alignment.topLeft,
                      children: [
                        Positioned(
                          top: 0,
                          left: 0,
                          right: 0,
                          height: 200,
                          child: _ContactBanner(contact: contact),
                        ),
                        const Positioned(
                          top: 0,
                          left: 0,
                          right: 0,
                          height: 200,
                          child: IgnorePointer(child: _ContactBannerFade()),
                        ),
                        Padding(
                          padding: const EdgeInsets.fromLTRB(24, 128, 24, 0),
                          child: Row(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              _ContactAvatar(contact: contact),
                              const SizedBox(width: 16),
                              Expanded(
                                child: Padding(
                                  padding: const EdgeInsets.only(bottom: 8),
                                  child: Column(
                                    crossAxisAlignment:
                                        CrossAxisAlignment.start,
                                    mainAxisSize: MainAxisSize.min,
                                    children: [
                                      Text(
                                        contact.displayName,
                                        maxLines: 1,
                                        overflow: TextOverflow.ellipsis,
                                        style: TextStyle(
                                          color: text,
                                          fontSize: 20,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                      if (contact.title.trim().isNotEmpty)
                                        Text(
                                          contact.title.trim(),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color:
                                                AppConstants.textSecondaryColor(
                                                  context,
                                                ),
                                            fontSize: 14,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                      if (contact.company.trim().isNotEmpty)
                                        Text(
                                          contact.company.trim(),
                                          maxLines: 1,
                                          overflow: TextOverflow.ellipsis,
                                          style: TextStyle(
                                            color: AppConstants
                                                .textMutedColor(context),
                                            fontSize: 14,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (contact.needsEnrichmentReview)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
                      child: OutlinedButton(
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
                              ? (contact.enrichmentStage.trim().isNotEmpty
                                    ? contact.enrichmentStage
                                    : 'Enrichment in progress')
                              : 'Review suggestions',
                        ),
                      ),
                    ),
                  if (contact.about.trim().isNotEmpty)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(24, 20, 24, 0),
                      child: Container(
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: AppConstants.cardColor(context),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: AppConstants.borderColor(context),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Row(
                              children: [
                                TapIcon(
                                  lucide.book_text,
                                  color: AppConstants.isDark(context)
                                      ? AppConstants.textSecondary
                                      : AppConstants.textMutedColor(context),
                                  size: 18,
                                ),
                                const SizedBox(width: 8),
                                Text(
                                  'ABOUT',
                                  style: TextStyle(
                                    color: AppConstants.isDark(context)
                                        ? AppConstants.textSecondary
                                        : AppConstants.textMutedColor(context),
                                    fontSize: 11,
                                    fontWeight: FontWeight.w700,
                                    letterSpacing: 0.8,
                                  ),
                                ),
                              ],
                            ),
                            const SizedBox(height: 8),
                            Text(
                              contact.about.trim(),
                              style: TextStyle(
                                color: AppConstants.isDark(context)
                                    ? const Color(0xFFE4E4E7)
                                    : AppConstants.textColor(context),
                                fontSize: 14,
                                height: 1.45,
                              ),
                            ),
                          ],
                        ),
                      ),
                    ),
                  if (contact.whatsappNumber.isNotEmpty ||
                      contact.linkedinUrl.isNotEmpty) ...[
                    const SizedBox(height: 16),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      child: _ContactSocialIcons(
                        whatsapp: contact.whatsappNumber.isNotEmpty
                            ? contact.whatsappNumber
                            : null,
                        linkedin: contact.linkedinUrl.trim().isNotEmpty
                            ? contact.linkedinUrl.trim()
                            : null,
                      ),
                    ),
                  ],
                  const SizedBox(height: 16),
                  Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 24),
                    child: Row(
                      children: [
                        _ContactActionButton(
                          iconKey: 'phone',
                          label: 'Call',
                          enabled: contact.phone.trim().isNotEmpty,
                          onTap: () => _open(
                            Uri.parse(
                              'tel:${contact.phone.replaceAll(' ', '')}',
                            ),
                          ),
                        ),
                        const SizedBox(width: 8),
                        _ContactActionButton(
                          iconKey: 'email',
                          label: 'Email',
                          enabled: contact.email.trim().isNotEmpty,
                          onTap: () =>
                              _open(Uri.parse('mailto:${contact.email}')),
                        ),
                        const SizedBox(width: 8),
                        _ContactActionButton(
                          icon: lucide.calendar_days,
                          label: 'Meeting',
                          enabled: contact.email.trim().isNotEmpty,
                          onTap: () => _meetingInvite(contact),
                        ),
                      ],
                    ),
                  ),
                  if (contact.website.trim().isNotEmpty) ...[
                    const SizedBox(height: 16),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      child: _ContactLinkRow(
                        iconKey: 'website',
                        label: 'Website',
                        detail: _websiteDetail(contact.website),
                        onTap: () {
                          final raw = contact.website.trim();
                          final href = raw.startsWith('http')
                              ? raw
                              : 'https://$raw';
                          _open(Uri.parse(href));
                        },
                      ),
                    ),
                  ],
                  if (contact.location.trim().isNotEmpty) ...[
                    SizedBox(
                      height: contact.website.trim().isEmpty ? 16 : 12,
                    ),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      child: _ContactLinkRow(
                        iconKey: 'location',
                        label: 'Location',
                        detail: contact.location.trim(),
                        onTap: () => _open(
                          Uri.parse(
                            'https://www.google.com/maps/search/?api=1&query=${Uri.encodeComponent(contact.location.trim())}',
                          ),
                        ),
                      ),
                    ),
                  ],
                  if (contact.note.trim().isNotEmpty && !_editing)
                    Padding(
                      padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
                      child: Container(
                        width: double.infinity,
                        padding: const EdgeInsets.all(16),
                        decoration: BoxDecoration(
                          color: AppConstants.cardColor(context),
                          borderRadius: BorderRadius.circular(16),
                          border: Border.all(
                            color: AppConstants.borderColor(context),
                          ),
                        ),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            Text(
                              'PRIVATE NOTE',
                              style: TextStyle(
                                color: AppConstants.textMutedColor(context),
                                fontSize: 11,
                                fontWeight: FontWeight.w700,
                                letterSpacing: 0.8,
                              ),
                            ),
                            const SizedBox(height: 8),
                            Text(
                              contact.note.trim(),
                              style: TextStyle(color: text, height: 1.45),
                            ),
                          ],
                        ),
                      ),
                    ),
                  if (contact.audioPath != null &&
                      File(contact.audioPath!).existsSync())
                    Padding(
                      padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
                      child: FilledButton.icon(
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
                        icon: Icon(_playing ? Icons.pause : Icons.play_arrow),
                        label: Text(
                          _playing ? 'Pause note' : 'Play voice note',
                        ),
                      ),
                    ),
                  if (_editing) ...[
                    const SizedBox(height: 20),
                    Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 24),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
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
                      ),
                    ),
                  ],
                ],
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

class _ContactBanner extends StatelessWidget {
  const _ContactBanner({required this.contact});

  final SavedContact contact;

  @override
  Widget build(BuildContext context) {
    final provider = contactBannerProvider(contact);
    final fallback = AppConstants.elevatedColor(context);
    if (provider == null) {
      return ColoredBox(color: fallback);
    }
    return ClipRect(
      child: SizedBox.expand(
        child: Image(
          image: provider,
          fit: BoxFit.fitHeight,
          alignment: Alignment.center,
          errorBuilder: (_, _, _) => ColoredBox(color: fallback),
        ),
      ),
    );
  }
}

class _ContactBannerFade extends StatelessWidget {
  const _ContactBannerFade();

  @override
  Widget build(BuildContext context) {
    final bg = AppConstants.backgroundColor(context);
    return DecoratedBox(
      decoration: BoxDecoration(
        gradient: LinearGradient(
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
          colors: [
            bg.withValues(alpha: 0.15),
            bg.withValues(alpha: 0.18),
            bg.withValues(alpha: 0.34),
            bg.withValues(alpha: 0.55),
            bg.withValues(alpha: 0.76),
            bg.withValues(alpha: 0.92),
            bg,
          ],
          stops: const [0, 0.28, 0.46, 0.62, 0.76, 0.88, 1],
        ),
      ),
    );
  }
}

class _ContactAvatar extends StatelessWidget {
  const _ContactAvatar({required this.contact});

  final SavedContact contact;

  @override
  Widget build(BuildContext context) {
    final image = contactAvatarProvider(contact);
    final dark = AppConstants.isDark(context);
    return Container(
      width: 136,
      height: 136,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: AppConstants.btnSecondaryColor(context),
        border: Border.all(
          color: AppConstants.avatarBorderColor(context),
          width: 3,
        ),
        image: image == null
            ? null
            : DecorationImage(image: image, fit: BoxFit.cover),
      ),
      child: image == null
          ? Center(
              child: Text(
                contact.initials,
                style: TextStyle(
                  color: dark ? Colors.white : AppConstants.textColor(context),
                  fontSize: 40,
                  fontWeight: FontWeight.w800,
                ),
              ),
            )
          : null,
    );
  }
}

class _ContactSocialIcons extends StatelessWidget {
  const _ContactSocialIcons({this.whatsapp, this.linkedin});

  final String? whatsapp;
  final String? linkedin;

  @override
  Widget build(BuildContext context) {
    final items = <({String key, String href})>[
      if (whatsapp != null)
        (
          key: 'whatsapp',
          href: 'https://wa.me/${whatsapp!.replaceAll(RegExp(r'[^\d]'), '')}',
        ),
      if (linkedin != null) (key: 'linkedin', href: linkedin!),
    ];
    if (items.isEmpty) return const SizedBox.shrink();
    return LayoutBuilder(
      builder: (context, constraints) {
        final diameter = constraints.maxWidth / 5;
        return Row(
          mainAxisAlignment: MainAxisAlignment.spaceEvenly,
          children: [
            for (final item in items)
              Material(
                color: Colors.white,
                shape: const CircleBorder(),
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: () => launchUrl(
                    Uri.parse(item.href),
                    mode: LaunchMode.externalApplication,
                  ),
                  child: SizedBox(
                    width: diameter,
                    height: diameter,
                    child: Center(
                      child: BrandMark(
                        iconKey: item.key,
                        size: diameter * 0.45,
                      ),
                    ),
                  ),
                ),
              ),
          ],
        );
      },
    );
  }
}

class _ContactActionButton extends StatelessWidget {
  const _ContactActionButton({
    required this.label,
    required this.enabled,
    required this.onTap,
    this.iconKey,
    this.icon,
  });

  final String label;
  final bool enabled;
  final VoidCallback onTap;
  final String? iconKey;
  final lucide.LucideAnimatedIconData? icon;

  @override
  Widget build(BuildContext context) {
    final dark = AppConstants.isDark(context);
    final color = enabled
        ? (dark ? Colors.white : AppConstants.textColor(context))
        : (dark
              ? AppConstants.textMuted
              : AppConstants.textMutedColor(context));
    return Expanded(
      child: Material(
        color: dark
            ? AppConstants.card
            : AppConstants.btnSecondaryColor(context),
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          borderRadius: BorderRadius.circular(16),
          onTap: enabled ? onTap : null,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 6),
            child: Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (icon != null)
                  TapIcon(icon!, size: 18, color: color)
                else
                  BrandMark(
                    iconKey: iconKey ?? 'phone',
                    size: 18,
                    color: color,
                  ),
                const SizedBox(width: 6),
                Flexible(
                  child: Text(
                    label,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: color,
                      fontSize: 13,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _ContactLinkRow extends StatelessWidget {
  const _ContactLinkRow({
    required this.iconKey,
    required this.label,
    required this.detail,
    required this.onTap,
  });

  final String iconKey;
  final String label;
  final String detail;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final dark = AppConstants.isDark(context);
    final muted = dark
        ? AppConstants.textMuted
        : AppConstants.textMutedColor(context);
    return Material(
      color: AppConstants.cardColor(context),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(
          color: dark ? Colors.transparent : AppConstants.borderColor(context),
        ),
      ),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              Container(
                width: 48,
                height: 48,
                decoration: const BoxDecoration(
                  color: Colors.white,
                  shape: BoxShape.circle,
                ),
                alignment: Alignment.center,
                child: BrandMark(iconKey: iconKey),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      label.toUpperCase(),
                      style: TextStyle(
                        color: muted,
                        fontSize: 10,
                        letterSpacing: 0.6,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      detail,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: dark
                            ? const Color(0xFFE4E4E7)
                            : AppConstants.textColor(context),
                        fontSize: 14,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                ),
              ),
              TapIcon(lucide.chevron_right, color: muted),
            ],
          ),
        ),
      ),
    );
  }
}
