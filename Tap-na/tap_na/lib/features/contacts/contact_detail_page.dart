import 'dart:async';
import 'dart:io';

import 'package:audioplayers/audioplayers.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_lucide_animated/flutter_lucide_animated.dart' as lucide;
import 'package:image_picker/image_picker.dart';
import 'package:url_launcher/url_launcher.dart';

import 'package:tap_na/core/add_tag_dialog.dart';
import 'package:tap_na/core/app_constants.dart';
import 'package:tap_na/core/tap_icon.dart';
import '../home/brand_icons.dart';
import '../notes/note_detail_page.dart';
import '../notes/note_recording_session.dart';
import '../notes/note_store.dart';
import '../notes/record_note_page.dart';
import '../notes/saved_note.dart';
import 'contact_media.dart';
import 'contact_store.dart';
import 'contacts_api.dart';
import 'country_dial_codes.dart';
import 'lead_chat_page.dart';
import 'saved_contact.dart';

class ContactDetailPage extends StatefulWidget {
  const ContactDetailPage({
    super.key,
    required this.contactId,
    this.startInReview = false,
    this.onOpenChat,
  });

  final String contactId;
  final bool startInReview;
  final VoidCallback? onOpenChat;

  @override
  State<ContactDetailPage> createState() => _ContactDetailPageState();
}

class _ContactDetailPageState extends State<ContactDetailPage> {
  final _firstName = TextEditingController();
  final _lastName = TextEditingController();
  final _phoneLocal = TextEditingController();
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
  bool _reviewMode = false;
  bool _savingReview = false;
  final Set<String> _aiFields = {};
  final Set<String> _userEdited = {};
  Timer? _enrichPoll;
  final _api = ContactsApi();
  final _picker = ImagePicker();
  bool _pickingMedia = false;

  CountryDialCode _country = countryByIso2('NA');
  bool _showEmail = false;
  bool _showTitle = false;
  bool _showAddress = false;
  bool _showPhone = false;
  bool _showWebsite = false;
  bool _showAbout = false;
  bool _showNote = false;
  bool _showLinkedIn = false;

  void _revealAllOptionalFields() {
    _showEmail = true;
    _showTitle = true;
    _showAddress = true;
    _showPhone = true;
    _showWebsite = true;
    _showAbout = true;
    _showNote = true;
    _showLinkedIn = true;
  }

  @override
  void initState() {
    super.initState();
    _reviewMode = widget.startInReview;
    _editing = widget.startInReview;
    _player.onPlayerComplete.listen((_) {
      if (mounted) setState(() => _playing = false);
    });
    ContactStore.instance.addListener(_syncFromStore);
    NoteStore.instance.addListener(_onNotesChanged);
    _load();
  }

  void _onNotesChanged() {
    if (mounted) setState(() {});
  }

  void _syncFromStore() {
    final contact = ContactStore.instance.find(widget.contactId);
    if (!mounted || contact == null) return;
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      setState(() => _contact = contact);
      if (_reviewMode) {
        _applyEnrichmentToForm(contact, onlyEmpty: true);
      } else if (!_editing) {
        _fillControllers(contact);
      }
    });
  }

  bool _isAiCandidate(EnrichmentCandidate? c) {
    if (c == null || c.value.trim().isEmpty) return false;
    final source = c.source.trim().toLowerCase();
    if (source == 'user' || source == 'saved') return false;
    return c.accepted || source.isNotEmpty;
  }

  void _markUserEdited(String key) {
    _userEdited.add(key);
    _aiFields.remove(key);
  }

  void _applyEnrichmentToForm(SavedContact contact, {bool onlyEmpty = false}) {
    final e = contact.enrichment;
    if (!onlyEmpty) {
      _fillControllers(contact);
      // Review (and first merge) shows every field so users can edit freely.
      _revealAllOptionalFields();
    }

    void applyAi(
      String key,
      TextEditingController controller,
      EnrichmentCandidate? candidate,
      void Function() reveal,
    ) {
      if (!_isAiCandidate(candidate) || _userEdited.contains(key)) return;
      final value = candidate!.value.trim();
      if (value.isEmpty) return;
      if (onlyEmpty &&
          controller.text.trim().isNotEmpty &&
          !_aiFields.contains(key)) {
        return;
      }
      controller.text = value;
      reveal();
      _aiFields.add(key);
    }

    applyAi('title', _title, e.title, () => _showTitle = true);
    applyAi('about', _about, e.about, () => _showAbout = true);
    applyAi('location', _location, e.location, () => _showAddress = true);
    applyAi('website', _website, e.website, () => _showWebsite = true);
    applyAi('linkedin', _linkedin, e.linkedin, () => _showLinkedIn = true);
    if (_isAiCandidate(e.photo) && !_userEdited.contains('photo')) {
      _aiFields.add('photo');
    }
    if (_isAiCandidate(e.logo) && !_userEdited.contains('logo')) {
      _aiFields.add('logo');
    }
  }

  void _startEnrichmentPolling() {
    _enrichPoll?.cancel();
    if (!_reviewMode) return;
    _enrichPoll = Timer.periodic(const Duration(seconds: 2), (_) {
      unawaited(_pollEnrichment());
    });
  }

  Future<void> _pollEnrichment() async {
    final contact = ContactStore.instance.find(widget.contactId);
    if (contact == null || contact.enrichmentStatus != 'enriching') {
      _enrichPoll?.cancel();
      _enrichPoll = null;
      return;
    }
    try {
      final snap = await _api.fetchEnrichment(contact.id);
      final latest = ContactStore.instance.find(contact.id) ?? contact;
      await ContactStore.instance.update(
        latest.copyWith(
          enrichmentStatus: snap.status,
          enrichmentStage: snap.enrichmentStage,
          enrichment: snap.enrichment,
          website: snap.website.isNotEmpty ? snap.website : latest.website,
          linkedinUrl: snap.linkedinUrl.isNotEmpty
              ? snap.linkedinUrl
              : latest.linkedinUrl,
          logoUrl: snap.logoUrl.isNotEmpty ? snap.logoUrl : latest.logoUrl,
          photoUrl: snap.photoUrl.isNotEmpty && !isJunkPhotoUrl(snap.photoUrl)
              ? snap.photoUrl
              : (isJunkPhotoUrl(latest.photoUrl) ? '' : latest.photoUrl),
          clearPhotoUrl: isJunkPhotoUrl(latest.photoUrl) &&
              (snap.photoUrl.isEmpty || isJunkPhotoUrl(snap.photoUrl)),
          bannerUrl: snap.logoUrl.isNotEmpty ? snap.logoUrl : latest.logoUrl,
          title: snap.title.isNotEmpty ? snap.title : latest.title,
          about: snap.about.isNotEmpty ? snap.about : latest.about,
          location: snap.location.isNotEmpty ? snap.location : latest.location,
          company: snap.company.isNotEmpty ? snap.company : latest.company,
        ),
      );
    } catch (_) {}
  }

  void _splitName(String name) {
    final parts = name.trim().split(RegExp(r'\s+'));
    if (parts.isEmpty) {
      _firstName.clear();
      _lastName.clear();
      return;
    }
    _firstName.text = parts.first;
    _lastName.text = parts.length > 1 ? parts.sublist(1).join(' ') : '';
  }

  void _applyPhone(String phone) {
    final digits = phone.replaceAll(RegExp(r'[^\d+]'), '');
    if (digits.isEmpty) {
      _phoneLocal.clear();
      return;
    }
    CountryDialCode? matched;
    for (final c in kCountryDialCodes) {
      if (digits.startsWith(c.dialCode) ||
          digits.startsWith(c.dialCode.replaceAll('+', ''))) {
        if (matched == null || c.dialCode.length > matched.dialCode.length) {
          matched = c;
        }
      }
    }
    if (matched != null) {
      _country = matched;
      var local = digits;
      if (local.startsWith(matched.dialCode)) {
        local = local.substring(matched.dialCode.length);
      } else if (local.startsWith(matched.dialCode.replaceAll('+', ''))) {
        local = local.substring(matched.dialCode.length - 1);
      }
      _phoneLocal.text = local.replaceAll(RegExp(r'^0+'), '');
    } else {
      _phoneLocal.text = digits.replaceAll(RegExp(r'^\+?0*'), '');
    }
  }

  void _fillControllers(SavedContact contact) {
    _splitName(contact.name);
    _applyPhone(contact.phone);
    _email.text = contact.email;
    _company.text = contact.company;
    _title.text = contact.title;
    _about.text = contact.about;
    _location.text = contact.location;
    _note.text = contact.note;
    _website.text = contact.website;
    _linkedin.text = contact.linkedinUrl;
    _showEmail = contact.email.trim().isNotEmpty;
    _showTitle = contact.title.trim().isNotEmpty;
    _showAddress = contact.location.trim().isNotEmpty;
    _showPhone = contact.phone.trim().isNotEmpty;
    _showWebsite = contact.website.trim().isNotEmpty;
    _showAbout = contact.about.trim().isNotEmpty;
    _showNote = contact.note.trim().isNotEmpty;
    _showLinkedIn = contact.linkedinUrl.trim().isNotEmpty;
    _country = countryByIso2(contact.country);
  }

  Future<void> _load() async {
    await ContactStore.instance.ensureLoaded();
    await NoteStore.instance.ensureLoaded();
    final contact = ContactStore.instance.find(widget.contactId);
    if (!mounted) return;
    _contact = contact;
    if (contact != null) {
      if (_reviewMode || contact.needsEnrichmentReview && widget.startInReview) {
        _reviewMode = true;
        _editing = true;
        _applyEnrichmentToForm(contact);
        _startEnrichmentPolling();
      } else {
        _fillControllers(contact);
      }
    }
    setState(() => _ready = true);
  }

  @override
  void dispose() {
    _enrichPoll?.cancel();
    ContactStore.instance.removeListener(_syncFromStore);
    NoteStore.instance.removeListener(_onNotesChanged);
    _firstName.dispose();
    _lastName.dispose();
    _phoneLocal.dispose();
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

  String get _fullName {
    return [_firstName.text.trim(), _lastName.text.trim()]
        .where((p) => p.isNotEmpty)
        .join(' ');
  }

  String get _fullPhone {
    final local = _phoneLocal.text.trim().replaceAll(RegExp(r'^0+'), '');
    if (local.isEmpty) return '';
    return '${_country.dialCode}$local';
  }

  Future<void> _save() async {
    final contact = _contact;
    if (contact == null) return;
    if (_reviewMode) {
      await _confirmReview(contact);
      return;
    }
    final about = _about.text.trim();
    final next = contact.copyWith(
      name: _fullName,
      phone: _fullPhone,
      email: _email.text.trim(),
      company: _company.text.trim(),
      title: _title.text.trim(),
      about: about.length > 160 ? '${about.substring(0, 157)}…' : about,
      location: _location.text.trim(),
      note: _note.text.trim(),
      website: _website.text.trim(),
      linkedinUrl: _linkedin.text.trim(),
      country: _country.iso2,
    );
    if (next.name.trim().isEmpty) {
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Add a name before saving.')),
      );
      return;
    }
    try {
      final snap = await _api.update(
        id: next.id,
        name: next.name,
        phone: next.phone,
        email: next.email,
        company: next.company,
        title: next.title,
        about: next.about,
        location: next.location,
        website: next.website,
        linkedinUrl: next.linkedinUrl,
        country: next.country,
      );
      final saved = next.copyWith(
        name: snap.name.isNotEmpty ? snap.name : next.name,
        phone: snap.phone,
        email: snap.email,
        company: snap.company,
        title: snap.title,
        about: snap.about,
        location: snap.location,
        website: snap.website,
        linkedinUrl: snap.linkedinUrl,
        country: snap.country.isEmpty ? next.country : snap.country,
      );
      await ContactStore.instance.update(saved);
      if (!mounted) return;
      setState(() {
        _contact = saved;
        _editing = false;
      });
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Contact saved')));
    } on ContactsApiException catch (err) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(err.message)));
    }
  }

  EnrichmentCandidate _fieldCandidate(
    EnrichmentCandidate? existing,
    String value,
    String key,
  ) {
    final text = value.trim();
    if (text.isEmpty) {
      return (existing ?? const EnrichmentCandidate()).copyWith(
        value: '',
        accepted: false,
      );
    }
    final fromAi = _aiFields.contains(key) && !_userEdited.contains(key);
    return (existing ?? const EnrichmentCandidate()).copyWith(
      value: text,
      accepted: true,
      source: fromAi
          ? (existing?.source.isNotEmpty == true ? existing!.source : 'openai')
          : 'user',
      confidence: fromAi ? (existing?.confidence ?? 0.7) : 1,
    );
  }

  Future<void> _confirmReview(SavedContact contact) async {
    if (_savingReview) return;
    setState(() => _savingReview = true);
    try {
      final about = _about.text.trim();
      final aboutClipped =
          about.length > 160 ? '${about.substring(0, 157)}…' : about;
      final draft = contact.enrichment.copyWith(
        title: _fieldCandidate(contact.enrichment.title, _title.text, 'title'),
        about: _fieldCandidate(contact.enrichment.about, aboutClipped, 'about'),
        location: _fieldCandidate(
          contact.enrichment.location,
          _location.text,
          'location',
        ),
        website: _fieldCandidate(
          contact.enrichment.website,
          _website.text,
          'website',
        ),
        linkedin: _fieldCandidate(
          contact.enrichment.linkedin,
          _linkedin.text,
          'linkedin',
        ),
        photo: _userEdited.contains('photo')
            ? (contact.enrichment.photo ?? const EnrichmentCandidate()).copyWith(
                value: '',
                accepted: false,
                source: 'user',
              )
            : contact.enrichment.photo?.copyWith(
                accepted: _aiFields.contains('photo') ||
                    (contact.enrichment.photo?.accepted ?? false),
              ),
        logo: _userEdited.contains('logo')
            ? (contact.enrichment.logo ?? const EnrichmentCandidate()).copyWith(
                value: '',
                accepted: false,
                source: 'user',
              )
            : contact.enrichment.logo?.copyWith(
                accepted: _aiFields.contains('logo') ||
                    (contact.enrichment.logo?.accepted ?? false),
              ),
      );
      final body = {
        'linkedin': draft.linkedin?.toJson(),
        'website': draft.website?.toJson(),
        'photo': draft.photo?.toJson(),
        'logo': draft.logo?.toJson(),
        'title': draft.title?.toJson(),
        'about': draft.about?.toJson(),
        'location': draft.location?.toJson(),
      };
      final snap = await _api.confirm(id: contact.id, body: body);
      await _api.update(
        id: contact.id,
        name: _fullName,
        phone: _fullPhone,
        email: _email.text.trim(),
        company: _company.text.trim(),
        title: _title.text.trim(),
        about: aboutClipped,
        location: _location.text.trim(),
        website: _website.text.trim(),
        linkedinUrl: _linkedin.text.trim(),
        country: _country.iso2,
      );
      final userPhoto = _userEdited.contains('photo');
      final userLogo = _userEdited.contains('logo');
      final acceptedPhoto = !userPhoto && draft.photo?.accepted == true
          ? (snap.photoUrl.isNotEmpty ? snap.photoUrl : draft.photo!.value)
          : '';
      final acceptedLogo = !userLogo && draft.logo?.accepted == true
          ? (snap.logoUrl.isNotEmpty ? snap.logoUrl : draft.logo!.value)
          : '';
      String? localPhoto = contact.photoPath;
      if (localPhoto != null && localPhoto == contact.cardImagePath) {
        localPhoto = null;
      }
      String? localLogo = contact.logoPath;
      if (!userPhoto &&
          acceptedPhoto.isNotEmpty &&
          !isJunkPhotoUrl(acceptedPhoto)) {
        localPhoto =
            await ContactStore.instance.cacheRemoteImage(
              contactId: contact.id,
              kind: 'photo',
              url: acceptedPhoto,
            ) ??
            localPhoto;
      }
      if (!userLogo && acceptedLogo.isNotEmpty) {
        localLogo =
            await ContactStore.instance.cacheRemoteImage(
              contactId: contact.id,
              kind: 'logo',
              url: acceptedLogo,
            ) ??
            localLogo;
      }
      final next = contact.copyWith(
        name: _fullName,
        phone: _fullPhone,
        email: _email.text.trim(),
        company: _company.text.trim(),
        title: _title.text.trim(),
        about: aboutClipped,
        location: _location.text.trim(),
        note: _note.text.trim(),
        website: _website.text.trim(),
        linkedinUrl: _linkedin.text.trim(),
        country: _country.iso2,
        enrichmentStatus: 'confirmed',
        enrichmentStage: '',
        enrichment: draft,
        photoUrl: userPhoto ? '' : acceptedPhoto,
        logoUrl: userLogo ? '' : acceptedLogo,
        bannerUrl: userLogo ? '' : acceptedLogo,
        photoPath: localPhoto,
        logoPath: localLogo,
        clearPhotoUrl: userPhoto,
        clearLogoUrl: userLogo,
        clearBannerUrl: userLogo,
      );
      await ContactStore.instance.update(next);
      if (!mounted) return;
      setState(() {
        _contact = next;
        _editing = false;
        _reviewMode = false;
        _savingReview = false;
        _aiFields.clear();
      });
      _enrichPoll?.cancel();
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(const SnackBar(content: Text('Profile confirmed')));
      Navigator.of(context).pop();
    } catch (err) {
      if (!mounted) return;
      setState(() => _savingReview = false);
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(err.toString())));
    }
  }

  Future<void> _open(Uri uri) async {
    await launchUrl(uri, mode: LaunchMode.externalApplication);
  }

  String _websiteDetail(String url) {
    return url
        .replaceFirst(RegExp(r'^https?://', caseSensitive: false), '')
        .replaceFirst(RegExp(r'/+$'), '');
  }

  Future<void> _addTag() async {
    if (_contact == null) return;
    final tag = await showAddTagDialog(context);
    if (tag == null || tag.isEmpty || !mounted) return;
    final contact = ContactStore.instance.find(widget.contactId) ?? _contact;
    if (contact == null) return;
    if (contact.tags.map((t) => t.toLowerCase()).contains(tag.toLowerCase())) {
      return;
    }
    await ContactStore.instance.update(
      contact.copyWith(tags: [...contact.tags, tag]),
    );
  }

  Future<void> _removeTag(String tag) async {
    final contact = ContactStore.instance.find(widget.contactId) ?? _contact;
    if (contact == null) return;
    await ContactStore.instance.update(
      contact.copyWith(
        tags: contact.tags.where((item) => item != tag).toList(),
      ),
    );
  }

  Future<void> _viewBusinessCard(SavedContact contact) async {
    final path = contact.cardImagePath;
    if (path == null || path.trim().isEmpty) return;
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => _BusinessCardViewer(
          name: contact.displayName,
          imagePath: path,
        ),
      ),
    );
  }

  Future<void> _messageLead(SavedContact contact) async {
    try {
      final room = await _api.openLeadChat(contact.id);
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => LeadChatPage(contact: contact, room: room),
        ),
      );
    } on ContactsApiException catch (err) {
      if (!mounted) return;
      final offlineChat = err.message.toLowerCase().contains('not on tap na') ||
          err.message.toLowerCase().contains('lead not found');
      if (offlineChat) {
        await _composeLeadMessage(contact);
        return;
      }
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(err.message)),
      );
    } catch (_) {
      if (!mounted) return;
      await _composeLeadMessage(contact);
    }
  }

  Future<void> _composeLeadMessage(SavedContact contact) async {
    final text = await showModalBottomSheet<String>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: AppConstants.backgroundColor(context),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (context) => _LeadMessageComposer(contact: contact),
    );
    if (text == null || text.isEmpty || !mounted) return;

    try {
      final notice = await _api.sendLeadMessageNotice(contact.id, text);
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(notice.confirmation)),
      );
    } on ContactsApiException catch (err) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(err.message)),
      );
    }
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
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(
        content: Text(
          contact.email.trim().isEmpty
              ? 'Meeting request saved. Personal details stay hidden until they accept.'
              : 'Meeting request ready to send.',
        ),
      ),
    );
  }

  Future<void> _recordNote(SavedContact contact) async {
    final session = NoteRecordingSession.instance;
    // Reuse the live session — do not create a second draft stuck on "Recording".
    final existing = session.note;
    if (session.isActive && existing != null) {
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          settings: const RouteSettings(name: 'record'),
          builder: (_) => RecordNotePage(note: existing),
        ),
      );
      if (mounted) setState(() {});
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
    if (mounted) setState(() {});
  }

  Future<void> _addLinkedNote(SavedContact contact) async {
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
    if (mounted) setState(() {});
  }

  Future<void> _pickCountry() async {
    final selected = await showModalBottomSheet<CountryDialCode>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: AppConstants.cardColor(context),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(20)),
      ),
      builder: (context) => _CountryDialSheet(current: _country),
    );
    if (selected == null || !mounted) return;
    setState(() => _country = selected);
  }

  Future<void> _clearAsset(String kind) async {
    final contact = _contact;
    if (contact == null) return;
    _markUserEdited(kind);
    final SavedContact next = switch (kind) {
      'photo' => contact.copyWith(clearPhoto: true, clearPhotoUrl: true),
      'logo' => contact.copyWith(clearLogo: true, clearLogoUrl: true),
      'banner' => contact.copyWith(clearBanner: true, clearBannerUrl: true),
      _ => contact,
    };
    if (identical(next, contact)) return;
    await ContactStore.instance.update(next);
    if (!mounted) return;
    setState(() => _contact = next);
  }

  Future<void> _pickAsset(String kind) async {
    if (_pickingMedia || (kind != 'photo' && kind != 'logo')) return;
    final contact = _contact;
    if (contact == null) return;
    setState(() => _pickingMedia = true);
    try {
      final picked = await _picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: kind == 'logo' ? 1024 : 1280,
        imageQuality: 85,
      );
      if (picked == null || !mounted) return;
      final local = await ContactStore.instance.attachLocalImage(
        contactId: contact.id,
        kind: kind,
        sourcePath: picked.path,
      );
      if (local == null || !mounted) return;
      _markUserEdited(kind);
      final next = kind == 'photo'
          ? contact.copyWith(
              photoPath: local,
              clearPhotoUrl: true,
            )
          : contact.copyWith(
              logoPath: local,
              clearLogoUrl: true,
              clearBannerUrl: true,
              bannerUrl: '',
            );
      await ContactStore.instance.update(next);
      if (!mounted) return;
      setState(() => _contact = next);
    } on PlatformException catch (err) {
      if (!mounted || err.code == 'already_active') return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Could not open the gallery.')),
      );
    } finally {
      if (mounted) setState(() => _pickingMedia = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final contact = _contact;
    final text = AppConstants.textColor(context);
    final linkedNotes = NoteStore.instance.forContact(widget.contactId);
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
                        if (_reviewMode)
                          Expanded(
                            child: Text(
                              contact.enrichmentStatus == 'enriching'
                                  ? (contact.enrichmentStage.trim().isNotEmpty
                                        ? contact.enrichmentStage
                                        : 'Finding details…')
                                  : 'Review profile',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: AppConstants.textSecondaryColor(context),
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                          )
                        else
                          const Spacer(),
                        if (_reviewMode)
                          TextButton(
                            onPressed: _savingReview
                                ? null
                                : () => Navigator.of(context).pop(),
                            child: const Text('Later'),
                          ),
                        TextButton(
                          onPressed: _savingReview
                              ? null
                              : () {
                                  if (_editing) {
                                    _save();
                                  } else {
                                    setState(() {
                                      _editing = true;
                                      _fillControllers(contact);
                                      if (_reviewMode) {
                                        _revealAllOptionalFields();
                                      }
                                    });
                                  }
                                },
                          child: Text(
                            _savingReview
                                ? 'Saving…'
                                : (_reviewMode
                                      ? 'Confirm'
                                      : (_editing ? 'Save' : 'Edit')),
                          ),
                        ),
                      ],
                    ),
                  ),
                  if (_editing)
                    _buildEditForm(context, contact, text)
                  else
                    _buildView(context, contact, text, linkedNotes),
                ],
              ),
            ),
    );
  }

  Widget _buildView(
    BuildContext context,
    SavedContact contact,
    Color text,
    List<SavedNote> linkedNotes,
  ) {
    final linkRows = <Widget>[];
    void addLink({
      required String iconKey,
      required String label,
      required String detail,
      required VoidCallback onTap,
    }) {
      if (linkRows.isNotEmpty) {
        linkRows.add(const SizedBox(height: 12));
      }
      linkRows.add(
        Padding(
          padding: const EdgeInsets.symmetric(horizontal: 24),
          child: _ContactLinkRow(
            iconKey: iconKey,
            label: label,
            detail: detail,
            onTap: onTap,
          ),
        ),
      );
    }

    if (contact.phone.trim().isNotEmpty) {
      addLink(
        iconKey: 'phone',
        label: 'Phone',
        detail: contact.phone.trim(),
        onTap: () => _open(Uri.parse('tel:${contact.phone.replaceAll(' ', '')}')),
      );
    }
    if (contact.email.trim().isNotEmpty) {
      addLink(
        iconKey: 'email',
        label: 'Email',
        detail: contact.email.trim(),
        onTap: () => _open(Uri.parse('mailto:${contact.email}')),
      );
    }
    if (contact.linkedinUrl.trim().isNotEmpty) {
      addLink(
        iconKey: 'linkedin',
        label: 'LinkedIn',
        detail: _websiteDetail(contact.linkedinUrl),
        onTap: () {
          final raw = contact.linkedinUrl.trim();
          final href = raw.startsWith('http') ? raw : 'https://$raw';
          _open(Uri.parse(href));
        },
      );
    }
    if (contact.website.trim().isNotEmpty) {
      addLink(
        iconKey: 'website',
        label: 'Website',
        detail: _websiteDetail(contact.website),
        onTap: () {
          final raw = contact.website.trim();
          final href = raw.startsWith('http') ? raw : 'https://$raw';
          _open(Uri.parse(href));
        },
      );
    }
    if (contact.location.trim().isNotEmpty) {
      addLink(
        iconKey: 'location',
        label: 'Location',
        detail: contact.location.trim(),
        onTap: () => _open(
          Uri.parse(
            'https://www.google.com/maps/search/?api=1&query=${Uri.encodeComponent(contact.location.trim())}',
          ),
        ),
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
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
                    _ContactAvatar(
                      key: ValueKey(
                        '${contact.id}-${contact.photoUrl}-${contact.logoUrl}-${contact.photoPath}',
                      ),
                      contact: contact,
                    ),
                    const SizedBox(width: 16),
                    Expanded(
                      child: Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.start,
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
                                  color: AppConstants.textSecondaryColor(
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
                                  color: AppConstants.textMutedColor(context),
                                  fontSize: 14,
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                            if (contact.whatsappNumber.isNotEmpty ||
                                contact.linkedinUrl.trim().isNotEmpty) ...[
                              const SizedBox(height: 10),
                              _ContactSocialIcons(
                                whatsapp: contact.whatsappNumber.isNotEmpty
                                    ? contact.whatsappNumber
                                    : null,
                                linkedin: contact.linkedinUrl.trim().isNotEmpty
                                    ? contact.linkedinUrl.trim()
                                    : null,
                              ),
                            ],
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
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 16, 24, 0),
          child: Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              for (final tag in contact.tags)
                InputChip(
                  label: Text(tag),
                  onDeleted: () => _removeTag(tag),
                  deleteIconColor: AppConstants.textMutedColor(context),
                  backgroundColor: AppConstants.elevatedColor(context),
                  side: BorderSide(color: AppConstants.borderColor(context)),
                  labelStyle: TextStyle(
                    color: text,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ActionChip(
                onPressed: _addTag,
                avatar: const Icon(Icons.add, size: 16),
                label: const Text('Add tag'),
                backgroundColor: AppConstants.elevatedColor(context),
                side: BorderSide(color: AppConstants.borderColor(context)),
                labelStyle: TextStyle(
                  color: text,
                  fontWeight: FontWeight.w600,
                ),
              ),
              ActionChip(
                onPressed: () => _addLinkedNote(contact),
                avatar: const Icon(Icons.note_add_outlined, size: 16),
                label: const Text('Add note'),
                backgroundColor: AppConstants.elevatedColor(context),
                side: BorderSide(color: AppConstants.borderColor(context)),
                labelStyle: TextStyle(
                  color: text,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (contactHasCardImage(contact))
                ActionChip(
                  onPressed: () => _viewBusinessCard(contact),
                  avatar: const Icon(Icons.badge_outlined, size: 16),
                  label: const Text('View business card'),
                  backgroundColor: AppConstants.elevatedColor(context),
                  side: BorderSide(color: AppConstants.borderColor(context)),
                  labelStyle: TextStyle(
                    color: text,
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ActionChip(
                onPressed: () => _requestMeeting(contact),
                avatar: const Icon(Icons.event_available_outlined, size: 16),
                label: const Text('Request meeting'),
                backgroundColor: AppConstants.elevatedColor(context),
                side: BorderSide(color: AppConstants.borderColor(context)),
                labelStyle: TextStyle(
                  color: text,
                  fontWeight: FontWeight.w600,
                ),
              ),
              ActionChip(
                onPressed: () => _recordNote(contact),
                avatar: const Icon(Icons.mic_none, size: 16),
                label: const Text('AI Notetaker'),
                backgroundColor: AppConstants.elevatedColor(context),
                side: BorderSide(color: AppConstants.borderColor(context)),
                labelStyle: TextStyle(
                  color: text,
                  fontWeight: FontWeight.w600,
                ),
              ),
              if (widget.onOpenChat != null)
                ActionChip(
                  onPressed: widget.onOpenChat,
                  avatar: const Icon(
                    Icons.chat_bubble_outline,
                    size: 16,
                    color: Colors.white,
                  ),
                  label: const Text('Chatroom'),
                  backgroundColor: const Color(0xFF1B5E20),
                  side: BorderSide.none,
                  labelStyle: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w600,
                  ),
                )
              else
                ActionChip(
                  onPressed: () => _messageLead(contact),
                  avatar: const Icon(
                    Icons.chat_bubble_outline,
                    size: 16,
                    color: Colors.white,
                  ),
                  label: const Text('Message'),
                  backgroundColor: const Color(0xFF1B5E20),
                  side: BorderSide.none,
                  labelStyle: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w600,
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
                setState(() {
                  _reviewMode = true;
                  _editing = true;
                  _applyEnrichmentToForm(contact);
                  _startEnrichmentPolling();
                });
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
                border: Border.all(color: AppConstants.borderColor(context)),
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
        if (linkRows.isNotEmpty) ...[
          const SizedBox(height: 16),
          ...linkRows,
        ],
        Padding(
          padding: const EdgeInsets.fromLTRB(24, 20, 24, 0),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                'NOTES',
                style: TextStyle(
                  color: AppConstants.textMutedColor(context),
                  fontSize: 11,
                  fontWeight: FontWeight.w700,
                  letterSpacing: 0.8,
                ),
              ),
              const SizedBox(height: 10),
              if (contact.note.trim().isNotEmpty)
                Container(
                  width: double.infinity,
                  margin: const EdgeInsets.only(bottom: 10),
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
                        'Private note',
                        style: TextStyle(
                          color: AppConstants.textSecondaryColor(context),
                          fontWeight: FontWeight.w700,
                          fontSize: 13,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        contact.note.trim(),
                        style: TextStyle(color: text, height: 1.45),
                      ),
                    ],
                  ),
                ),
              for (final note in linkedNotes)
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: Material(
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
                        padding: const EdgeInsets.all(14),
                        child: Row(
                          children: [
                            Icon(
                              note.isTextNote
                                  ? Icons.note_outlined
                                  : Icons.auto_awesome,
                              size: 18,
                              color: AppConstants.textMutedColor(context),
                            ),
                            const SizedBox(width: 10),
                            Expanded(
                              child: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    note.displayTitle.trim().isEmpty
                                        ? (note.isTextNote ? 'Note' : 'AI note')
                                        : note.displayTitle.trim(),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: TextStyle(
                                      color: text,
                                      fontWeight: FontWeight.w700,
                                    ),
                                  ),
                                  if (note.isTextNote &&
                                      note.body.trim().isNotEmpty)
                                    Text(
                                      note.body.trim(),
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: AppConstants.textSecondaryColor(
                                          context,
                                        ),
                                        fontSize: 12,
                                      ),
                                    )
                                  else if (note.summary.trim().isNotEmpty)
                                    Text(
                                      note.summary.trim(),
                                      maxLines: 2,
                                      overflow: TextOverflow.ellipsis,
                                      style: TextStyle(
                                        color: AppConstants.textSecondaryColor(
                                          context,
                                        ),
                                        fontSize: 12,
                                      ),
                                    ),
                                ],
                              ),
                            ),
                            TapIcon(
                              lucide.chevron_right,
                              color: AppConstants.textMutedColor(context),
                            ),
                          ],
                        ),
                      ),
                    ),
                  ),
                ),
              if (contact.audioPath != null &&
                  File(contact.audioPath!).existsSync())
                Padding(
                  padding: const EdgeInsets.only(bottom: 8),
                  child: FilledButton.icon(
                    style: FilledButton.styleFrom(
                      backgroundColor: AppConstants.btnSecondaryColor(context),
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
                      await _player.play(DeviceFileSource(contact.audioPath!));
                      setState(() => _playing = true);
                    },
                    icon: Icon(_playing ? Icons.pause : Icons.play_arrow),
                    label: Text(_playing ? 'Pause note' : 'Play voice note'),
                  ),
                ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _buildEditForm(BuildContext context, SavedContact contact, Color text) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _assetsRow(contact),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: _labeled(
                  'First name',
                  TextField(
                    controller: _firstName,
                    textCapitalization: TextCapitalization.words,
                    style: TextStyle(color: text),
                    decoration: _decoration(context, 'Jane'),
                  ),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _labeled(
                  'Last name',
                  TextField(
                    controller: _lastName,
                    textCapitalization: TextCapitalization.words,
                    style: TextStyle(color: text),
                    decoration: _decoration(context, 'Doe'),
                  ),
                ),
              ),
            ],
          ),
          _labeled(
            'Company',
            TextField(
              controller: _company,
              textCapitalization: TextCapitalization.words,
              style: TextStyle(color: text),
              decoration: _decoration(context, 'Company name'),
            ),
          ),
          Wrap(
            spacing: 8,
            runSpacing: 8,
            children: [
              if (!_showEmail)
                _fieldChip('+ Email', () => setState(() => _showEmail = true)),
              if (!_showTitle)
                _fieldChip(
                  '+ Job Title',
                  () => setState(() => _showTitle = true),
                ),
              if (!_showAddress)
                _fieldChip(
                  '+ Address',
                  () => setState(() => _showAddress = true),
                ),
              if (!_showPhone)
                _fieldChip('+ Phone', () => setState(() => _showPhone = true)),
              if (!_showWebsite)
                _fieldChip(
                  '+ Website',
                  () => setState(() => _showWebsite = true),
                ),
              if (!_showLinkedIn)
                _fieldChip(
                  '+ LinkedIn',
                  () => setState(() => _showLinkedIn = true),
                ),
              if (!_showAbout)
                _fieldChip('+ About', () => setState(() => _showAbout = true)),
              if (!_showNote)
                _fieldChip('+ Note', () => setState(() => _showNote = true)),
            ],
          ),
          const SizedBox(height: 12),
          if (_showPhone)
            _expandableField(
              label: 'Phone',
              onRemove: () => setState(() {
                _showPhone = false;
                _phoneLocal.clear();
              }),
              child: Row(
                children: [
                  InkWell(
                    onTap: _pickCountry,
                    borderRadius: BorderRadius.circular(12),
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 10,
                        vertical: 14,
                      ),
                      decoration: BoxDecoration(
                        color: AppConstants.elevatedColor(context),
                        borderRadius: BorderRadius.circular(12),
                      ),
                      child: Row(
                        mainAxisSize: MainAxisSize.min,
                        children: [
                          Text(_country.flag, style: const TextStyle(fontSize: 18)),
                          const SizedBox(width: 6),
                          Text(
                            _country.dialCode,
                            style: TextStyle(
                              color: text,
                              fontWeight: FontWeight.w700,
                            ),
                          ),
                          Icon(Icons.expand_more, color: text, size: 18),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: TextField(
                      controller: _phoneLocal,
                      keyboardType: TextInputType.phone,
                      inputFormatters: [
                        FilteringTextInputFormatter.digitsOnly,
                      ],
                      style: TextStyle(color: text),
                      decoration: _decoration(context, '81 234 5678'),
                    ),
                  ),
                ],
              ),
            ),
          if (_showEmail)
            _expandableField(
              label: 'Email',
              onRemove: () => setState(() {
                _showEmail = false;
                _email.clear();
              }),
              child: TextField(
                controller: _email,
                keyboardType: TextInputType.emailAddress,
                style: TextStyle(color: text),
                decoration: _decoration(context, 'name@company.com'),
              ),
            ),
          if (_showTitle)
            _expandableField(
              label: 'Job Title',
              aiKey: 'title',
              onRemove: () => setState(() {
                _showTitle = false;
                _title.clear();
              }),
              child: TextField(
                controller: _title,
                textCapitalization: TextCapitalization.words,
                style: TextStyle(color: text),
                decoration: _decoration(context, 'Audit Partner'),
                onChanged: (_) => _markUserEdited('title'),
              ),
            ),
          if (_showAddress)
            _expandableField(
              label: 'Address',
              aiKey: 'location',
              onRemove: () => setState(() {
                _showAddress = false;
                _location.clear();
              }),
              child: TextField(
                controller: _location,
                textCapitalization: TextCapitalization.words,
                style: TextStyle(color: text),
                decoration: _decoration(context, 'Windhoek, Namibia'),
                onChanged: (_) => _markUserEdited('location'),
              ),
            ),
          if (_showWebsite)
            _expandableField(
              label: 'Website',
              aiKey: 'website',
              onRemove: () => setState(() {
                _showWebsite = false;
                _website.clear();
              }),
              child: TextField(
                controller: _website,
                keyboardType: TextInputType.url,
                style: TextStyle(color: text),
                decoration: _decoration(context, 'company.com'),
                onChanged: (_) => _markUserEdited('website'),
              ),
            ),
          if (_showLinkedIn)
            _expandableField(
              label: 'LinkedIn',
              aiKey: 'linkedin',
              onRemove: () => setState(() {
                _showLinkedIn = false;
                _linkedin.clear();
              }),
              child: TextField(
                controller: _linkedin,
                keyboardType: TextInputType.url,
                style: TextStyle(color: text),
                decoration: _decoration(context, 'linkedin.com/in/…'),
                onChanged: (_) => _markUserEdited('linkedin'),
              ),
            ),
          if (_showAbout)
            _expandableField(
              label: 'About',
              aiKey: 'about',
              onRemove: () => setState(() {
                _showAbout = false;
                _about.clear();
              }),
              child: TextField(
                controller: _about,
                maxLength: 160,
                maxLines: 3,
                textCapitalization: TextCapitalization.sentences,
                style: TextStyle(color: text),
                decoration: _decoration(context, 'Short bio'),
                onChanged: (_) => _markUserEdited('about'),
              ),
            ),
          if (_showNote)
            _expandableField(
              label: 'Private note',
              onRemove: () => setState(() {
                _showNote = false;
                _note.clear();
              }),
              child: TextField(
                controller: _note,
                maxLines: 3,
                style: TextStyle(color: text),
                decoration: _decoration(context, 'Notes only you see'),
              ),
            ),
        ],
      ),
    );
  }

  Widget _assetsRow(SavedContact contact) {
    final items = <({String kind, String label, ImageProvider? image})>[
      (
        kind: 'photo',
        label: 'Photo',
        image: contactHasPhoto(contact)
            ? contactHeadshotProvider(contact)
            : null,
      ),
      (
        kind: 'logo',
        label: 'Logo',
        image: contactLogoProvider(contact),
      ),
    ];
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          'Media',
          style: TextStyle(
            color: AppConstants.textSecondaryColor(context),
            fontWeight: FontWeight.w600,
          ),
        ),
        const SizedBox(height: 8),
        SizedBox(
          height: 112,
          child: ListView.separated(
            scrollDirection: Axis.horizontal,
            itemCount: items.length,
            separatorBuilder: (_, _) => const SizedBox(width: 10),
            itemBuilder: (context, index) {
              final item = items[index];
              final hasAsset = item.image != null;
              final fit = item.kind == 'logo' ? BoxFit.fitHeight : BoxFit.cover;
              final aiMarked = _aiFields.contains(item.kind);
              final bg = item.kind == 'logo'
                  ? contactLogoPlateColor(context)
                  : AppConstants.elevatedColor(context);
              return SizedBox(
                width: 88,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Stack(
                      children: [
                        Material(
                          color: Colors.transparent,
                          child: InkWell(
                            onTap: _pickingMedia
                                ? null
                                : () => _pickAsset(item.kind),
                            borderRadius: BorderRadius.circular(14),
                            child: Ink(
                              width: 88,
                              height: 88,
                              decoration: BoxDecoration(
                                color: bg,
                                borderRadius: BorderRadius.circular(14),
                                border: Border.all(
                                  color: AppConstants.borderColor(context),
                                ),
                              ),
                              child: ClipRRect(
                                borderRadius: BorderRadius.circular(14),
                                child: item.image == null
                                    ? Column(
                                        mainAxisAlignment:
                                            MainAxisAlignment.center,
                                        children: [
                                          Icon(
                                            Icons.add_a_photo_outlined,
                                            size: 22,
                                            color: AppConstants.textMutedColor(
                                              context,
                                            ),
                                          ),
                                          const SizedBox(height: 4),
                                          Text(
                                            item.label,
                                            style: TextStyle(
                                              color:
                                                  AppConstants.textMutedColor(
                                                context,
                                              ),
                                              fontSize: 12,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ],
                                      )
                                    : SizedBox.expand(
                                        child: Image(
                                          image: item.image!,
                                          fit: fit,
                                          errorBuilder: (_, _, _) => Center(
                                            child: Text(
                                              item.label,
                                              style: TextStyle(
                                                color:
                                                    AppConstants.textMutedColor(
                                                  context,
                                                ),
                                                fontSize: 12,
                                              ),
                                            ),
                                          ),
                                        ),
                                      ),
                              ),
                            ),
                          ),
                        ),
                        if (hasAsset)
                          Positioned(
                            top: 4,
                            right: 4,
                            child: Material(
                              color: Colors.black54,
                              shape: const CircleBorder(),
                              child: InkWell(
                                customBorder: const CircleBorder(),
                                onTap: () => _clearAsset(item.kind),
                                child: const Padding(
                                  padding: EdgeInsets.all(4),
                                  child: Icon(
                                    Icons.close,
                                    size: 14,
                                    color: Colors.white,
                                  ),
                                ),
                              ),
                            ),
                          ),
                      ],
                    ),
                    if (aiMarked) _aiMarker(),
                  ],
                ),
              );
            },
          ),
        ),
      ],
    );
  }

  Widget _aiMarker() {
    return Padding(
      padding: const EdgeInsets.only(top: 4),
      child: Row(
        children: [
          Icon(
            Icons.auto_awesome,
            size: 14,
            color: AppConstants.textMutedColor(context),
          ),
          const SizedBox(width: 4),
          Text(
            'AI',
            style: TextStyle(
              color: AppConstants.textMutedColor(context),
              fontSize: 11,
              fontWeight: FontWeight.w700,
            ),
          ),
        ],
      ),
    );
  }

  Widget _fieldChip(String label, VoidCallback onTap) {
    return ActionChip(
      onPressed: onTap,
      avatar: const Icon(Icons.add, size: 16),
      label: Text(label.replaceFirst('+ ', '')),
      side: BorderSide(color: AppConstants.borderColor(context)),
      backgroundColor: AppConstants.elevatedColor(context),
      labelStyle: TextStyle(
        color: AppConstants.textColor(context),
        fontWeight: FontWeight.w600,
      ),
    );
  }

  Widget _expandableField({
    required String label,
    required Widget child,
    required VoidCallback onRemove,
    String? aiKey,
  }) {
    final marked = aiKey != null && _aiFields.contains(aiKey);
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  label,
                  style: TextStyle(
                    color: AppConstants.textSecondaryColor(context),
                    fontWeight: FontWeight.w600,
                  ),
                ),
              ),
              IconButton(
                tooltip: 'Remove',
                onPressed: () {
                  if (aiKey != null) _aiFields.remove(aiKey);
                  onRemove();
                },
                icon: Icon(
                  Icons.close,
                  size: 18,
                  color: AppConstants.textMutedColor(context),
                ),
              ),
            ],
          ),
          child,
          if (marked) _aiMarker(),
        ],
      ),
    );
  }

  Widget _labeled(String label, Widget child) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 14),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            label,
            style: TextStyle(
              color: AppConstants.textSecondaryColor(context),
              fontWeight: FontWeight.w600,
            ),
          ),
          const SizedBox(height: 6),
          child,
        ],
      ),
    );
  }

  InputDecoration _decoration(BuildContext context, String hint) {
    return InputDecoration(
      hintText: hint,
      hintStyle: TextStyle(color: AppConstants.textMutedColor(context)),
      filled: true,
      fillColor: AppConstants.elevatedColor(context),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(14),
        borderSide: BorderSide.none,
      ),
    );
  }
}

class _CountryDialSheet extends StatefulWidget {
  const _CountryDialSheet({required this.current});

  final CountryDialCode current;

  @override
  State<_CountryDialSheet> createState() => _CountryDialSheetState();
}

class _CountryDialSheetState extends State<_CountryDialSheet> {
  final _search = TextEditingController();
  late List<CountryDialCode> _results;

  @override
  void initState() {
    super.initState();
    _results = kCountryDialCodes;
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = AppConstants.textColor(context);
    final height = MediaQuery.sizeOf(context).height * 0.75;
    return SizedBox(
      height: height,
      child: Column(
        children: [
          const SizedBox(height: 10),
          Container(
            width: 40,
            height: 4,
            decoration: BoxDecoration(
              color: AppConstants.borderColor(context),
              borderRadius: BorderRadius.circular(99),
            ),
          ),
          Padding(
            padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
            child: TextField(
              controller: _search,
              autofocus: true,
              style: TextStyle(color: text),
              decoration: InputDecoration(
                hintText: 'Search country or code',
                hintStyle: TextStyle(
                  color: AppConstants.textMutedColor(context),
                ),
                prefixIcon: Icon(
                  Icons.search,
                  color: AppConstants.textMutedColor(context),
                ),
                filled: true,
                fillColor: AppConstants.elevatedColor(context),
                border: OutlineInputBorder(
                  borderRadius: BorderRadius.circular(14),
                  borderSide: BorderSide.none,
                ),
              ),
              onChanged: (value) {
                setState(() => _results = searchCountryDialCodes(value));
              },
            ),
          ),
          Expanded(
            child: ListView.builder(
              itemCount: _results.length,
              itemBuilder: (context, index) {
                final country = _results[index];
                final selected = country.iso2 == widget.current.iso2 &&
                    country.dialCode == widget.current.dialCode;
                return ListTile(
                  leading: Text(country.flag, style: const TextStyle(fontSize: 22)),
                  title: Text(country.name, style: TextStyle(color: text)),
                  trailing: Text(
                    country.dialCode,
                    style: TextStyle(
                      color: AppConstants.textSecondaryColor(context),
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  selected: selected,
                  onTap: () => Navigator.pop(context, country),
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class _BusinessCardViewer extends StatelessWidget {
  const _BusinessCardViewer({required this.name, required this.imagePath});

  final String name;
  final String imagePath;

  @override
  Widget build(BuildContext context) {
    final file = File(imagePath);
    return Scaffold(
      backgroundColor: Colors.black,
      appBar: AppBar(
        backgroundColor: Colors.black,
        foregroundColor: Colors.white,
        title: Text(name.trim().isEmpty ? 'Business card' : name),
      ),
      body: Center(
        child: file.existsSync()
            ? InteractiveViewer(
                minScale: 0.8,
                maxScale: 4,
                child: Image.file(file, fit: BoxFit.contain),
              )
            : Text(
                'This card image is no longer on the device.',
                style: TextStyle(color: Colors.white.withValues(alpha: 0.8)),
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
          fit: BoxFit.fitWidth,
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
  const _ContactAvatar({super.key, required this.contact});

  final SavedContact contact;

  @override
  Widget build(BuildContext context) {
    return ContactCircleAvatar(
      contact: contact,
      size: 136,
      borderWidth: 3,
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
    return Row(
      children: [
        for (final item in items) ...[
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
                width: 36,
                height: 36,
                child: Center(
                  child: BrandMark(iconKey: item.key, size: 18),
                ),
              ),
            ),
          ),
          const SizedBox(width: 8),
        ],
      ],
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

class _LeadMessageComposer extends StatefulWidget {
  const _LeadMessageComposer({required this.contact});

  final SavedContact contact;

  @override
  State<_LeadMessageComposer> createState() => _LeadMessageComposerState();
}

class _LeadMessageComposerState extends State<_LeadMessageComposer> {
  final _controller = TextEditingController();

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final contact = widget.contact;
    final phone = contact.phone.trim();
    final email = contact.email.trim();
    final muted = AppConstants.textSecondaryColor(context);
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 16, 20, 20 + bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(
            'Message ${contact.displayName}',
            style: TextStyle(
              color: AppConstants.textColor(context),
              fontSize: 18,
              fontWeight: FontWeight.w800,
            ),
          ),
          const SizedBox(height: 6),
          Text(
            email.isNotEmpty
                ? 'We will email this lead that someone sent them a message on Tap Na. They need to download the app to read and reply.'
                : phone.isNotEmpty
                ? 'This lead only has a phone number. SMS is still in draft, so the text will be saved and not sent yet.'
                : 'If this lead has an email, we will send a download notice. If only a phone number is saved, the SMS stays in draft.',
            style: TextStyle(color: muted, fontSize: 13),
          ),
          const SizedBox(height: 14),
          TextField(
            controller: _controller,
            autofocus: true,
            minLines: 3,
            maxLines: 5,
            style: TextStyle(color: AppConstants.textColor(context)),
            decoration: InputDecoration(
              hintText: 'Write a message…',
              hintStyle: TextStyle(color: muted),
              filled: true,
              fillColor: AppConstants.cardColor(context),
              border: OutlineInputBorder(
                borderRadius: BorderRadius.circular(14),
                borderSide: BorderSide.none,
              ),
            ),
          ),
          const SizedBox(height: 16),
          FilledButton(
            style: FilledButton.styleFrom(
              backgroundColor: Colors.white,
              foregroundColor: Colors.black,
              minimumSize: const Size.fromHeight(48),
              shape: const StadiumBorder(),
            ),
            onPressed: () => Navigator.pop(context, _controller.text.trim()),
            child: const Text('Send message'),
          ),
        ],
      ),
    );
  }
}

