import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_contacts/flutter_contacts.dart';
import 'package:flutter_lucide_animated/flutter_lucide_animated.dart' as lucide;
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/add_tag_dialog.dart';
import '../../core/app_constants.dart';
import '../../core/tap_icon.dart';
import '../../core/models/profile_data.dart';
import '../../core/models/vcard.dart';
import '../../core/services/session_service.dart';
import '../contacts/contact_store.dart';
import '../contacts/saved_contact.dart';
import '../insurance/insurance_catalog.dart';
import '../insurance/insurance_page.dart';
import '../notes/note_detail_page.dart';
import '../notes/note_recording_session.dart';
import '../notes/note_store.dart';
import '../notes/record_note_page.dart';
import 'brand_icons.dart';
import 'connect_sheet.dart';
import 'meeting_sheet.dart';
import 'share_profile_sheet.dart';

class OwnerHome extends StatelessWidget {
  const OwnerHome({
    super.key,
    required this.profile,
    this.errorMessage,
    this.offline = false,
  });

  final ProfileData profile;
  final String? errorMessage;
  final bool offline;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppConstants.backgroundColor(context),
      body: SafeArea(
        child: OwnerProfileView(
          profile: profile,
          errorMessage: errorMessage,
          offline: offline,
        ),
      ),
    );
  }
}

/// Full digital profile body — used on legacy home and Cards Preview sheet.
class OwnerProfileView extends StatefulWidget {
  const OwnerProfileView({
    super.key,
    required this.profile,
    this.errorMessage,
    this.offline = false,
    this.showEdit = true,
    this.padding = const EdgeInsets.fromLTRB(0, 0, 0, 24),
    this.contact,
  });

  final ProfileData profile;
  final String? errorMessage;
  final bool offline;
  final bool showEdit;
  final EdgeInsetsGeometry padding;
  final SavedContact? contact;

  @override
  State<OwnerProfileView> createState() => _OwnerProfileViewState();
}

class _OwnerProfileViewState extends State<OwnerProfileView> {
  bool _saving = false;
  SavedContact? _contact;

  @override
  void initState() {
    super.initState();
    _contact = widget.contact;
  }

  @override
  void didUpdateWidget(covariant OwnerProfileView oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.contact?.id != oldWidget.contact?.id ||
        widget.contact?.tags != oldWidget.contact?.tags) {
      _contact = widget.contact;
    }
  }

  SavedContact? get _lead {
    final contact = _contact ?? widget.contact;
    if (contact == null) return null;
    return ContactStore.instance.find(contact.id) ?? contact;
  }

  @override
  Widget build(BuildContext context) {
    final profile = widget.profile;
    final banner = profileBannerUrl(profile);
    final socials = _socialLinks(profile);
    final website = _websiteLink(profile);
    final location = _locationLink(profile);
    final callNumber = _callNumber(profile);
    final email = profile.email.trim();
    final ownerPhone = _ownerPhone(profile);
    final message = widget.errorMessage;

    return ListView(
          padding: widget.padding,
          children: [
            if (widget.offline || (message != null && message.isNotEmpty))
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
                child: Text(
                  message ?? 'Offline — view only',
                  style: const TextStyle(
                    color: Color(0xFFFCD34D),
                    fontSize: 13,
                  ),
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
                    child: _Banner(url: banner),
                  ),
                  const Positioned(
                    top: 0,
                    left: 0,
                    right: 0,
                    height: 200,
                    child: IgnorePointer(child: _BannerFade()),
                  ),
                  Padding(
                    padding: const EdgeInsets.fromLTRB(24, 128, 24, 0),
                    child: Row(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        _Avatar(profile: profile),
                        const SizedBox(width: 16),
                        Expanded(
                          child: Padding(
                            padding: const EdgeInsets.only(bottom: 8),
                            child: _Identity(
                              profile: profile,
                              onShare: () => showShareProfileSheet(
                                context,
                                url: profile.publicProfileUrl,
                                name: profile.safeName,
                              ),
                              onEdit: widget.showEdit
                                  ? () => _editProfile(profile)
                                  : null,
                            ),
                          ),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            if (profile.bio.trim().isNotEmpty)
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
                        profile.bio.trim(),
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
            if (socials.isNotEmpty) ...[
              const SizedBox(height: 16),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: _SocialIcons(links: socials),
              ),
            ],
            const SizedBox(height: 16),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Row(
                children: [
                  _ActionButton(
                    iconKey: 'phone',
                    label: 'Call',
                    enabled: callNumber.isNotEmpty,
                    onTap: () => launchUrl(
                      Uri.parse('tel:${callNumber.replaceAll(' ', '')}'),
                      mode: LaunchMode.externalApplication,
                    ),
                  ),
                  const SizedBox(width: 8),
                  _ActionButton(
                    iconKey: 'email',
                    label: 'Email',
                    enabled: email.isNotEmpty,
                    onTap: () => launchUrl(
                      Uri.parse('mailto:$email'),
                      mode: LaunchMode.externalApplication,
                    ),
                  ),
                  const SizedBox(width: 8),
                  _ActionButton(
                    icon: lucide.calendar_days,
                    label: widget.showEdit ? 'Meeting' : 'Book meeting',
                    enabled: true,
                    onTap: () => showMeetingSheet(context, profile),
                  ),
                ],
              ),
            ),
            if (website != null) ...[
              const SizedBox(height: 16),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: _LinkRow(row: website),
              ),
            ],
            if (location != null) ...[
              SizedBox(height: website == null ? 16 : 12),
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 24),
                child: _LinkRow(row: location),
              ),
            ],
            Padding(
              padding: const EdgeInsets.fromLTRB(24, 8, 24, 0),
              child: FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: Colors.white,
                  foregroundColor: Colors.black,
                  disabledBackgroundColor: const Color(0xFFD4D4D8),
                  minimumSize: const Size.fromHeight(56),
                  shape: const StadiumBorder(),
                  textStyle: const TextStyle(
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                onPressed: _saving ? null : () => _saveContact(profile),
                child: Row(
                  mainAxisAlignment: MainAxisAlignment.center,
                  children: [
                    TapIcon(
                      _saving ? lucide.loader_pinwheel : lucide.user_round_plus,
                      size: 22,
                      loop: _saving,
                    ),
                    const SizedBox(width: 8),
                    Text(
                      _saving
                          ? 'Preparing contact…'
                          : (widget.showEdit
                                ? 'Save Contact'
                                : 'Save to phone book'),
                    ),
                  ],
                ),
              ),
            ),
            if (!widget.showEdit) _visitorLeadActions(context),
            if (!profile.isVenue && ownerPhone.isNotEmpty)
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: AppConstants.isDark(context)
                        ? const Color(0xFF27272A)
                        : AppConstants.btnSecondaryColor(context),
                    foregroundColor: AppConstants.isDark(context)
                        ? Colors.white
                        : AppConstants.textColor(context),
                    minimumSize: const Size.fromHeight(56),
                    shape: StadiumBorder(
                      side: BorderSide(
                        color: AppConstants.isDark(context)
                            ? const Color(0xFF3F3F46)
                            : AppConstants.borderColor(context),
                      ),
                    ),
                    textStyle: const TextStyle(
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  onPressed: () => showConnectSheet(
                    context,
                    profile: profile,
                    ownerPhone: ownerPhone,
                  ),
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      TapIcon(
                        lucide.heart_handshake,
                        size: 22,
                        onTap: () => showConnectSheet(
                          context,
                          profile: profile,
                          ownerPhone: ownerPhone,
                        ),
                      ),
                      const SizedBox(width: 8),
                      const Text('Connect'),
                    ],
                  ),
                ),
              ),
            if (insuranceEnabled(profile))
              Padding(
                padding: const EdgeInsets.fromLTRB(24, 12, 24, 0),
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: const Color(momentumRed),
                    foregroundColor: Colors.white,
                    minimumSize: const Size.fromHeight(56),
                    shape: const StadiumBorder(),
                  ),
                  onPressed: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => InsurancePage(profile: profile),
                      ),
                    );
                  },
                  child: Semantics(
                    label: 'Momentum Short-Term Insurance',
                    button: true,
                    child: Image.asset(
                      insuranceWhiteLogoAsset,
                      height: 28,
                      fit: BoxFit.contain,
                    ),
                  ),
                ),
              ),
          ],
    );
  }

  Widget _visitorLeadActions(BuildContext context) {
    final contact = _lead;
    final enabled = contact != null;
    return Padding(
      padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
      child: Wrap(
        spacing: 8,
        runSpacing: 8,
        children: [
          _LeadActionChip(
            icon: Icons.note_add_outlined,
            label: 'Create note',
            enabled: enabled,
            onTap: () => _createNote(contact!),
          ),
          _LeadActionChip(
            icon: Icons.add,
            label: 'Add tag',
            enabled: enabled,
            onTap: () => _addTag(contact!),
          ),
          _LeadActionChip(
            icon: Icons.mic_none,
            label: 'AI Notetaker',
            enabled: enabled,
            onTap: () => _recordNote(contact!),
          ),
          _LeadActionChip(
            icon: Icons.mail_outline,
            label: 'Request meeting',
            enabled: enabled,
            onTap: () => _requestMeeting(contact!),
          ),
        ],
      ),
    );
  }

  Future<void> _createNote(SavedContact contact) async {
    final note = await NoteStore.instance.create(
      title: 'Note · ${contact.displayName}',
      contactIds: [contact.id],
      status: 'ready',
      kind: 'text',
    );
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => NoteDetailPage(noteId: note.id),
      ),
    );
  }

  Future<void> _addTag(SavedContact contact) async {
    final tag = await showAddTagDialog(context);
    if (tag == null || tag.isEmpty || !mounted) return;
    final latest = ContactStore.instance.find(contact.id) ?? contact;
    if (latest.tags.map((item) => item.toLowerCase()).contains(tag.toLowerCase())) {
      return;
    }
    final next = latest.copyWith(tags: [...latest.tags, tag]);
    await ContactStore.instance.update(next);
    if (!mounted) return;
    setState(() => _contact = next);
  }

  Future<void> _recordNote(SavedContact contact) async {
    final session = NoteRecordingSession.instance;
    final existing = session.note;
    if (session.isActive && existing != null) {
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          settings: const RouteSettings(name: 'record'),
          builder: (_) => RecordNotePage(note: existing),
        ),
      );
      return;
    }
    final note = await NoteStore.instance.create(
      title: 'Note · ${contact.displayName}',
      contactIds: [contact.id],
      kind: 'voice',
    );
    if (!mounted) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        settings: const RouteSettings(name: 'record'),
        builder: (_) => RecordNotePage(note: note),
      ),
    );
  }

  Future<void> _requestMeeting(SavedContact contact) async {
    final when = TextEditingController();
    final note = TextEditingController();
    final submitted = await showModalBottomSheet<bool>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: AppConstants.backgroundColor(context),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (context) {
        final bottom = MediaQuery.viewInsetsOf(context).bottom;
        return Padding(
          padding: EdgeInsets.fromLTRB(20, 16, 20, 20 + bottom),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Request a meeting with ${contact.name}',
                style: TextStyle(
                  color: AppConstants.textColor(context),
                  fontWeight: FontWeight.w800,
                  fontSize: 18,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: when,
                decoration: const InputDecoration(labelText: 'Preferred time'),
              ),
              TextField(
                controller: note,
                decoration: const InputDecoration(labelText: 'What to discuss'),
              ),
              const SizedBox(height: 16),
              FilledButton(
                onPressed: () => Navigator.pop(context, true),
                child: const Text('Send request'),
              ),
            ],
          ),
        );
      },
    );
    final timeLabel = when.text.trim();
    final topic = note.text.trim();
    when.dispose();
    note.dispose();
    if (submitted != true || !mounted) return;
    final message =
        'Meeting request${timeLabel.isEmpty ? '' : ' for $timeLabel'}'
        '${topic.isEmpty ? '' : ': $topic'}';
    if (contact.email.trim().isNotEmpty) {
      final uri = Uri(
        scheme: 'mailto',
        path: contact.email.trim(),
        queryParameters: {
          'subject': 'Meeting request',
          'body': message,
        },
      );
      try {
        await launchUrl(uri);
      } catch (_) {}
    }
  }

  Future<void> _editProfile(ProfileData profile) async {
    final token = await SessionService().accessToken;
    final uri = Uri.parse(profile.ownerHomeUrl).replace(
      queryParameters: {
        if (token != null && token.isNotEmpty) 'appToken': token,
      },
    );
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  Future<void> _saveContact(ProfileData profile) async {
    setState(() => _saving = true);
    try {
      final nameParts = profile.safeName
          .split(RegExp(r'\s+'))
          .where((p) => p.isNotEmpty)
          .toList();
      final first = nameParts.isEmpty ? '' : nameParts.first;
      final last = nameParts.length < 2 ? '' : nameParts.sublist(1).join(' ');

      final phones = <Phone>[];
      if (profile.phone.isNotEmpty) {
        phones.add(
          Phone(number: profile.phone, label: const Label(PhoneLabel.mobile)),
        );
      }
      final workCell = _field(profile, 'workCell');
      if (workCell.isNotEmpty && workCell != profile.phone) {
        phones.add(
          Phone(number: workCell, label: const Label(PhoneLabel.work)),
        );
      }

      final emails = <Email>[];
      if (profile.email.isNotEmpty) {
        emails.add(
          Email(address: profile.email, label: const Label(EmailLabel.work)),
        );
      }

      final addresses = <Address>[];
      final addrStr = _field(profile, 'address').isNotEmpty
          ? _field(profile, 'address')
          : _field(profile, 'location');
      if (addrStr.isNotEmpty) {
        addresses.add(
          Address(street: addrStr, label: const Label(AddressLabel.work)),
        );
      }

      final websites = <Website>[];
      if (profile.publicProfileUrl.isNotEmpty) {
        websites.add(
          Website(
            url: profile.publicProfileUrl,
            label: const Label(WebsiteLabel.homepage),
          ),
        );
      }
      final customWeb = _field(profile, 'website');
      if (customWeb.isNotEmpty && customWeb != profile.publicProfileUrl) {
        websites.add(
          Website(url: customWeb, label: const Label(WebsiteLabel.work)),
        );
      }

      final orgs = <Organization>[];
      if (profile.company.trim().isNotEmpty ||
          profile.title.trim().isNotEmpty) {
        orgs.add(
          Organization(
            name: profile.company.trim(),
            jobTitle: profile.title.trim(),
          ),
        );
      }

      final notes = <Note>[];
      if (profile.bio.trim().isNotEmpty) {
        notes.add(Note(note: profile.bio.trim()));
      }

      final contact = Contact(
        name: Name(first: first, last: last),
        organizations: orgs,
        phones: phones,
        emails: emails,
        addresses: addresses,
        websites: websites,
        notes: notes,
      );

      await FlutterContacts.native.showCreator(contact: contact);
    } catch (error) {
      try {
        final dir = await getTemporaryDirectory();
        final safe = profile.safeName.replaceAll(RegExp(r'[^A-Za-z0-9]+'), '_');
        final file = File('${dir.path}/$safe.vcf');
        await file.writeAsString(buildShareVcard(profile));
        await SharePlus.instance.share(
          ShareParams(
            files: [
              XFile(file.path, mimeType: 'text/vcard', name: '$safe.vcf'),
            ],
            subject: profile.safeName,
          ),
        );
      } catch (err) {
        if (!mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(
            backgroundColor: AppConstants.cardColor(context),
            content: Text('Could not prepare the contact. $err'),
          ),
        );
      }
    } finally {
      if (mounted) setState(() => _saving = false);
    }
  }
}

class _Identity extends StatelessWidget {
  const _Identity({
    required this.profile,
    required this.onShare,
    this.onEdit,
  });

  final ProfileData profile;
  final VoidCallback onShare;
  final VoidCallback? onEdit;

  @override
  Widget build(BuildContext context) {
    final textColor = AppConstants.textColor(context);
    final btnBg = AppConstants.btnSecondaryColor(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(
          profile.name.trim().isEmpty ? '' : profile.safeName,
          maxLines: 1,
          overflow: TextOverflow.ellipsis,
          style: TextStyle(
            color: textColor,
            fontSize: 20,
            fontWeight: FontWeight.w700,
          ),
        ),
        if (profile.title.trim().isNotEmpty)
          Text(
            profile.title.trim(),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: AppConstants.textSecondaryColor(context),
              fontSize: 14,
              fontWeight: FontWeight.w700,
            ),
          ),
        if (profile.company.trim().isNotEmpty)
          Text(
            profile.company.trim(),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
            style: TextStyle(
              color: AppConstants.textMutedColor(context),
              fontSize: 14,
              fontWeight: FontWeight.w700,
            ),
          ),
        const SizedBox(height: 8),
        Row(
          mainAxisSize: MainAxisSize.min,
          children: [
            Material(
              color: btnBg,
              shape: CircleBorder(
                side: BorderSide(color: AppConstants.borderColor(context)),
              ),
              child: InkWell(
                customBorder: const CircleBorder(),
                onTap: onShare,
                child: SizedBox(
                  width: 36,
                  height: 36,
                  child: Center(
                    child: Icon(Icons.ios_share, color: textColor, size: 18),
                  ),
                ),
              ),
            ),
            if (onEdit != null) ...[
              const SizedBox(width: 8),
              TextButton.icon(
                style: TextButton.styleFrom(
                  foregroundColor: textColor,
                  backgroundColor: btnBg,
                  shape: StadiumBorder(
                    side: BorderSide(color: AppConstants.borderColor(context)),
                  ),
                  padding: const EdgeInsets.symmetric(horizontal: 12),
                  minimumSize: const Size(0, 36),
                ),
                onPressed: onEdit,
                icon: TapIcon(
                  lucide.square_pen,
                  size: 16,
                  color: textColor,
                  onTap: onEdit,
                ),
                label: const Text(
                  'Edit',
                  style: TextStyle(fontSize: 12, fontWeight: FontWeight.w700),
                ),
              ),
            ],
          ],
        ),
      ],
    );
  }
}

class _BannerFade extends StatelessWidget {
  const _BannerFade();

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

class _SocialIcons extends StatelessWidget {
  const _SocialIcons({required this.links});

  final List<_CardLink> links;

  @override
  Widget build(BuildContext context) {
    final rows = <List<_CardLink>>[];
    for (var i = 0; i < links.length; i += 5) {
      final end = i + 5 > links.length ? links.length : i + 5;
      rows.add(links.sublist(i, end));
    }
    return LayoutBuilder(
      builder: (context, constraints) {
        final diameter = constraints.maxWidth / 5;
        return Column(
          children: [
            for (var r = 0; r < rows.length; r++) ...[
              if (r > 0) const SizedBox(height: 12),
              Row(
                mainAxisAlignment: MainAxisAlignment.spaceEvenly,
                children: [
                  for (final link in rows[r])
                    _SocialButton(link: link, diameter: diameter),
                ],
              ),
            ],
          ],
        );
      },
    );
  }
}

class _SocialButton extends StatelessWidget {
  const _SocialButton({required this.link, required this.diameter});

  final _CardLink link;
  final double diameter;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: Colors.white,
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: () => launchUrl(
          Uri.parse(link.href),
          mode: LaunchMode.externalApplication,
        ),
        child: SizedBox(
          width: diameter,
          height: diameter,
          child: Center(
            child: BrandMark(iconKey: link.key, size: diameter * 0.45),
          ),
        ),
      ),
    );
  }
}

class _Banner extends StatelessWidget {
  const _Banner({required this.url});

  final String? url;

  @override
  Widget build(BuildContext context) {
    final banner = url;
    final fallback = AppConstants.elevatedColor(context);
    if (banner == null) {
      return ColoredBox(color: fallback);
    }
    return ClipRect(
      child: SizedBox.expand(
        child: Image.network(
          banner,
          fit: BoxFit.fitHeight,
          alignment: Alignment.center,
          errorBuilder: (_, _, _) => ColoredBox(color: fallback),
        ),
      ),
    );
  }
}

class _Avatar extends StatelessWidget {
  const _Avatar({required this.profile});

  final ProfileData profile;

  @override
  Widget build(BuildContext context) {
    final local = profile.localImagePath;
    ImageProvider? image;
    if (local != null && local.isNotEmpty && File(local).existsSync()) {
      image = FileImage(File(local));
    } else if (profile.profileImageUrl != null &&
        profile.profileImageUrl!.isNotEmpty) {
      image = NetworkImage(profile.profileImageUrl!);
    }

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
      ),
      clipBehavior: Clip.antiAlias,
      child: image == null
          ? TapIcon(
              lucide.user,
              color: dark ? Colors.white : AppConstants.textColor(context),
              size: 56,
            )
          : Image(
              image: image,
              fit: BoxFit.cover,
              width: 136,
              height: 136,
              errorBuilder: (_, _, _) => TapIcon(
                lucide.user,
                color: dark ? Colors.white : AppConstants.textColor(context),
                size: 56,
              ),
            ),
    );
  }
}

class _LinkRow extends StatelessWidget {
  const _LinkRow({required this.row});

  final _CardLink row;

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
        onTap: () => launchUrl(
          Uri.parse(row.href),
          mode: LaunchMode.externalApplication,
        ),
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
                child: BrandMark(iconKey: row.key),
              ),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      row.label.toUpperCase(),
                      style: TextStyle(
                        color: muted,
                        fontSize: 10,
                        letterSpacing: 0.6,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    const SizedBox(height: 2),
                    Text(
                      row.detail,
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

class _ActionButton extends StatelessWidget {
  const _ActionButton({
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
            padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 6),
            child: Column(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                if (icon != null)
                  TapIcon(
                    icon!,
                    size: 18,
                    color: color,
                    onTap: enabled ? onTap : null,
                  )
                else
                  BrandMark(
                    iconKey: iconKey ?? 'phone',
                    size: 18,
                    color: color,
                  ),
                const SizedBox(height: 4),
                Text(
                  label,
                  maxLines: 2,
                  overflow: TextOverflow.ellipsis,
                  textAlign: TextAlign.center,
                  style: TextStyle(
                    color: color,
                    fontSize: 12,
                    fontWeight: FontWeight.w700,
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

class _LeadActionChip extends StatelessWidget {
  const _LeadActionChip({
    required this.icon,
    required this.label,
    required this.enabled,
    required this.onTap,
  });

  final IconData icon;
  final String label;
  final bool enabled;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = enabled
        ? AppConstants.textColor(context)
        : AppConstants.textMutedColor(context);
    return ActionChip(
      onPressed: enabled ? onTap : null,
      avatar: Icon(icon, size: 16, color: text),
      label: Text(label),
      backgroundColor: AppConstants.elevatedColor(context),
      side: BorderSide(color: AppConstants.borderColor(context)),
      labelStyle: TextStyle(
        color: text,
        fontWeight: FontWeight.w600,
      ),
    );
  }
}

class _CardLink {
  const _CardLink({
    required this.key,
    required this.label,
    required this.detail,
    required this.href,
  });

  final String key;
  final String label;
  final String detail;
  final String href;
}

const _socialOrder = [
  'whatsapp',
  'linkedin',
  'youtube',
  'facebook',
  'x',
  'instagram',
  'tiktok',
];

String _field(ProfileData profile, String key) {
  final raw = profile.raw[key];
  if (raw is String && raw.trim().isNotEmpty) return raw.trim();
  for (final link in profile.links) {
    if (link.label == key && link.url.trim().isNotEmpty) return link.url.trim();
  }
  return '';
}

_CardLink? _linkFor(String key, String label, String value) {
  final href = _hrefFor(key, value);
  if (href == null) return null;
  return _CardLink(key: key, label: label, detail: value, href: href);
}

List<_CardLink> _socialLinks(ProfileData profile) {
  final links = <_CardLink>[];
  for (final key in _socialOrder) {
    final value = _field(profile, key);
    if (value.isEmpty) continue;
    final link = _linkFor(key, key, value);
    if (link != null) links.add(link);
  }
  return links;
}

_CardLink? _websiteLink(ProfileData profile) {
  final value = _field(profile, 'website');
  if (value.isEmpty) return null;
  return _linkFor('website', 'Website', value);
}

_CardLink? _locationLink(ProfileData profile) {
  final value = _field(profile, 'address');
  final location = value.isNotEmpty ? value : _field(profile, 'location');
  if (location.isEmpty) return null;
  final query = Uri.encodeComponent(location);
  return _CardLink(
    key: 'location',
    label: 'Location',
    detail: location,
    href: 'https://www.google.com/maps/search/?api=1&query=$query',
  );
}

String _callNumber(ProfileData profile) {
  var phone = profile.phone.trim();
  if (phone.isEmpty) phone = _field(profile, 'workCell');
  if (phone.toLowerCase().startsWith('tel:')) phone = phone.substring(4);
  return phone.trim();
}

String _ownerPhone(ProfileData profile) {
  final phone = profile.phone.trim();
  if (phone.isNotEmpty) return phone;
  final whatsapp = _field(profile, 'whatsapp');
  final match = RegExp(
    r'wa\.me/(\d+)',
    caseSensitive: false,
  ).firstMatch(whatsapp);
  if (match != null) return match.group(1)!;
  return whatsapp;
}

String? _hrefFor(String key, String value) {
  final trimmed = value.trim();
  if (trimmed.isEmpty) return null;
  if (key == 'phone' || key == 'workCell') {
    if (trimmed.startsWith('tel:')) return trimmed;
    return 'tel:${trimmed.replaceAll(' ', '')}';
  }
  if (key == 'email') {
    if (trimmed.startsWith('mailto:')) return trimmed;
    return 'mailto:$trimmed';
  }
  if (key == 'whatsapp') {
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      return trimmed;
    }
    final digits = trimmed.replaceAll(RegExp(r'[^0-9]'), '');
    if (digits.isEmpty) return null;
    return 'https://wa.me/$digits';
  }
  if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
    return trimmed;
  }
  return 'https://$trimmed';
}

/// Banner URL for profile home / digital card faces.
String? profileBannerUrl(ProfileData profile) {
  for (final key in ['banner', 'bannerUrl', 'cover', 'coverImage']) {
    final value = profile.raw[key];
    if (value is! String) continue;
    final trimmed = value.trim();
    if (trimmed.isEmpty || trimmed.startsWith('data:')) continue;
    if (trimmed.startsWith('http://') || trimmed.startsWith('https://')) {
      return trimmed;
    }
    if (trimmed.startsWith('//')) return 'https:$trimmed';
    if (trimmed.startsWith('/')) return '${AppConstants.baseUrl}$trimmed';
    return '${AppConstants.baseUrl}/$trimmed';
  }
  return '${AppConstants.baseUrl}/images/background.png';
}
