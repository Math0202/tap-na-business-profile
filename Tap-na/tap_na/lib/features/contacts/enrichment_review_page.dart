import 'dart:async';

import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/app_constants.dart';
import 'contact_media.dart';
import 'contact_store.dart';
import 'contacts_api.dart';
import 'saved_contact.dart';

class EnrichmentReviewPage extends StatefulWidget {
  const EnrichmentReviewPage({super.key, required this.contactId});

  final String contactId;

  @override
  State<EnrichmentReviewPage> createState() => _EnrichmentReviewPageState();
}

class _EnrichmentReviewPageState extends State<EnrichmentReviewPage> {
  final _api = ContactsApi();
  Timer? _poll;
  bool _starting = true;
  bool _saving = false;
  bool _refreshing = false;
  bool _mediaFrozen = false;
  String? _error;
  ContactEnrichment _draft = const ContactEnrichment();
  String _status = 'enriching';

  @override
  void initState() {
    super.initState();
    _boot();
  }

  @override
  void dispose() {
    _poll?.cancel();
    super.dispose();
  }

  bool _isTerminal(String status) =>
      status == 'ready' || status == 'failed' || status == 'confirmed';

  bool _hasFoundDetails(SavedContact contact) {
    final e = contact.enrichment;
    final status = contact.enrichmentStatus;
    if (_isTerminal(status)) return true;
    return e.linkedin != null ||
        e.website != null ||
        e.photo != null ||
        e.logo != null ||
        e.banner != null ||
        e.title != null ||
        e.about != null ||
        e.location != null ||
        contact.photoUrl.trim().isNotEmpty ||
        contact.logoUrl.trim().isNotEmpty ||
        contact.bannerUrl.trim().isNotEmpty ||
        contact.linkedinUrl.trim().isNotEmpty ||
        contact.website.trim().isNotEmpty;
  }

  ContactEnrichment _seedFromContact(SavedContact contact) {
    final e = contact.enrichment;
    EnrichmentCandidate? seed(
      EnrichmentCandidate? existing,
      String url,
    ) {
      if (existing != null &&
          existing.value.isNotEmpty &&
          !isJunkPhotoUrl(existing.value)) {
        return existing;
      }
      if (url.trim().isEmpty || isJunkPhotoUrl(url)) return null;
      return EnrichmentCandidate(
        value: url.trim(),
        confidence: 0.8,
        source: 'saved',
        accepted: true,
      );
    }

    return e.copyWith(
      photo: seed(e.photo, contact.photoUrl),
      logo: seed(e.logo, contact.logoUrl),
      website: seed(e.website, contact.website),
      linkedin: seed(e.linkedin, contact.linkedinUrl),
      title: seed(e.title, contact.title),
      about: seed(e.about, contact.about),
      location: seed(e.location, contact.location),
    );
  }

  Future<void> _boot() async {
    await ContactStore.instance.ensureLoaded();
    final contact = ContactStore.instance.find(widget.contactId);
    if (contact == null) {
      if (mounted) setState(() => _starting = false);
      return;
    }
    try {
      final status = contact.enrichmentStatus;
      // Terminal review: use local assets only — do not refetch enrichment/media.
      if (_isTerminal(status) && _hasFoundDetails(contact)) {
        setState(() {
          _draft = _seedFromContact(contact);
          _status = status;
          _mediaFrozen = true;
          _starting = false;
        });
        return;
      }
      final alreadyRunning = status == 'enriching';
      final ContactEnrichmentSnapshot snap;
      if (alreadyRunning || _hasFoundDetails(contact)) {
        snap = await _api.fetchEnrichment(contact.id);
      } else {
        snap = await _api.enrich(
          id: contact.id,
          name: contact.name,
          company: contact.company,
          phone: contact.phone,
          email: contact.email,
          country: contact.country,
          title: contact.title,
          about: contact.about,
          location: contact.location,
        );
      }
      await _applySnapshot(snap);
    } catch (err) {
      _error = err.toString();
    }
    if (!mounted) return;
    setState(() => _starting = false);
    final next =
        ContactStore.instance.find(widget.contactId)?.enrichmentStatus;
    if (next == 'enriching' && !_mediaFrozen) {
      _poll = Timer.periodic(const Duration(seconds: 2), (_) => _refresh());
    }
  }

  Future<void> _refresh() async {
    if (_refreshing || _mediaFrozen) return;
    _refreshing = true;
    try {
      final snap = await _api.fetchEnrichment(widget.contactId);
      await _applySnapshot(snap);
      if (_isTerminal(snap.status)) {
        _poll?.cancel();
        _poll = null;
      }
    } catch (_) {
      /* keep polling until terminal status */
    } finally {
      _refreshing = false;
    }
  }

  Future<void> _applySnapshot(ContactEnrichmentSnapshot snap) async {
    final contact = ContactStore.instance.find(widget.contactId);
    if (contact == null) return;
    final terminal = _isTerminal(snap.status);
    final enrichment = _mediaFrozen
        ? _draft.copyWith(
            title: _mergeChoice(_draft.title, snap.enrichment.title),
            about: _mergeChoice(_draft.about, snap.enrichment.about),
            location: _mergeChoice(_draft.location, snap.enrichment.location),
            linkedin: _mergeChoice(_draft.linkedin, snap.enrichment.linkedin),
            website: _mergeChoice(_draft.website, snap.enrichment.website),
          )
        : snap.enrichment.copyWith(
            linkedin: _mergeChoice(_draft.linkedin, snap.enrichment.linkedin),
            website: _mergeChoice(_draft.website, snap.enrichment.website),
            photo: _mergeChoice(_draft.photo, snap.enrichment.photo),
            logo: _mergeChoice(_draft.logo, snap.enrichment.logo),
            title: _mergeChoice(_draft.title, snap.enrichment.title),
            about: _mergeChoice(_draft.about, snap.enrichment.about),
            location: _mergeChoice(_draft.location, snap.enrichment.location),
          );
    await ContactStore.instance.update(
      contact.copyWith(
        enrichmentStatus: snap.status,
        enrichmentStage: snap.enrichmentStage,
        enrichment: enrichment,
        website: snap.website.isNotEmpty ? snap.website : contact.website,
        linkedinUrl: snap.linkedinUrl.isNotEmpty
            ? snap.linkedinUrl
            : contact.linkedinUrl,
        photoUrl: _mediaFrozen
            ? contact.photoUrl
            : (snap.photoUrl.isNotEmpty ? snap.photoUrl : contact.photoUrl),
        logoUrl: _mediaFrozen
            ? contact.logoUrl
            : (snap.logoUrl.isNotEmpty ? snap.logoUrl : contact.logoUrl),
        bannerUrl: _mediaFrozen
            ? contact.bannerUrl
            : (snap.bannerUrl.isNotEmpty ? snap.bannerUrl : contact.bannerUrl),
        about: enrichment.about?.value.isNotEmpty == true
            ? enrichment.about!.value
            : contact.about,
        location: enrichment.location?.value.isNotEmpty == true
            ? enrichment.location!.value
            : contact.location,
        title: enrichment.title?.value.isNotEmpty == true
            ? enrichment.title!.value
            : contact.title,
      ),
    );
    if (!mounted) return;
    setState(() {
      _draft = enrichment;
      _status = snap.status;
      if (snap.error.isNotEmpty) _error = snap.error;
      if (terminal) {
        _mediaFrozen = true;
        _poll?.cancel();
        _poll = null;
      }
    });
  }

  EnrichmentCandidate? _mergeChoice(
    EnrichmentCandidate? local,
    EnrichmentCandidate? remote,
  ) {
    if (local != null && local.accepted) return local;
    if (local != null && local.value.isNotEmpty && remote == null) return local;
    if (remote == null) return local;
    if (local != null && local.value == remote.value) {
      return remote.copyWith(accepted: local.accepted);
    }
    return remote.copyWith(accepted: local?.accepted ?? true);
  }

  Future<void> _confirm() async {
    setState(() => _saving = true);
    final contact = ContactStore.instance.find(widget.contactId);
    if (contact == null) return;
    try {
      final body = {
        'linkedin': _draft.linkedin?.toJson(),
        'website': _draft.website?.toJson(),
        'photo': _draft.photo?.toJson(),
        'logo': _draft.logo?.toJson(),
        'title': _draft.title?.toJson(),
        'about': _draft.about?.toJson(),
        'location': _draft.location?.toJson(),
        if (_draft.suggestedCompany.isNotEmpty)
          'suggestedCompany': {
            'value': _draft.suggestedCompany,
            'accepted': false,
          },
      };
      final snap = await _api.confirm(id: contact.id, body: body);
      final acceptedPhoto = _draft.photo?.accepted == true
          ? (snap.photoUrl.isNotEmpty ? snap.photoUrl : _draft.photo!.value)
          : '';
      final acceptedLogo = _draft.logo?.accepted == true
          ? (snap.logoUrl.isNotEmpty ? snap.logoUrl : _draft.logo!.value)
          : '';
      final acceptedBanner = resolvedContactBannerUrl(
        logoUrl: acceptedLogo,
        photoUrl: acceptedPhoto,
      );
      String? localPhoto = contact.photoPath;
      if (localPhoto != null && localPhoto == contact.cardImagePath) {
        localPhoto = null;
      }
      String? localLogo = contact.logoPath;
      if (acceptedPhoto.isNotEmpty) {
        localPhoto =
            await ContactStore.instance.cacheRemoteImage(
              contactId: contact.id,
              kind: 'photo',
              url: acceptedPhoto,
            ) ??
            localPhoto;
      }
      if (acceptedLogo.isNotEmpty) {
        localLogo =
            await ContactStore.instance.cacheRemoteImage(
              contactId: contact.id,
              kind: 'logo',
              url: acceptedLogo,
            ) ??
            localLogo;
      }
      await ContactStore.instance.update(
        contact.copyWith(
          enrichmentStatus: 'confirmed',
          enrichmentStage: '',
          enrichment: _draft,
          website: _draft.website?.accepted == true
              ? _draft.website!.value
              : contact.website,
          linkedinUrl: _draft.linkedin?.accepted == true
              ? _draft.linkedin!.value
              : contact.linkedinUrl,
          photoUrl: acceptedPhoto,
          logoUrl: acceptedLogo,
          bannerUrl: acceptedBanner,
          photoPath: localPhoto,
          logoPath: localLogo,
          title: _draft.title?.accepted == true
              ? _draft.title!.value
              : contact.title,
          about: _draft.about?.accepted == true
              ? _draft.about!.value
              : contact.about,
          location: _draft.location?.accepted == true
              ? _draft.location!.value
              : contact.location,
        ),
      );
      if (!mounted) return;
      Navigator.of(context).pop(snap);
    } catch (err) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = err.toString();
      });
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = AppConstants.textColor(context);
    final contact = ContactStore.instance.find(widget.contactId);
    return Scaffold(
      backgroundColor: AppConstants.backgroundColor(context),
      appBar: AppBar(
        backgroundColor: AppConstants.backgroundColor(context),
        foregroundColor: text,
        title: const Text('Review profile'),
      ),
      body: contact == null
          ? const Center(child: Text('Contact missing'))
          : ListView(
              padding: const EdgeInsets.fromLTRB(20, 8, 20, 32),
              children: [
                Row(
                  children: [
                    if (_status == 'enriching' || _starting)
                      const SizedBox(
                        width: 14,
                        height: 14,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    if (_status == 'enriching' || _starting)
                      const SizedBox(width: 8),
                    Expanded(
                      child: Text(
                        _status == 'enriching' || _starting
                            ? (contact.enrichmentStage.trim().isNotEmpty
                                  ? contact.enrichmentStage
                                  : 'Finding profile details…')
                            : _status == 'failed'
                            ? 'Enrichment had issues — review what we found.'
                            : 'Suggestions ready — confirm what to keep.',
                        style: TextStyle(
                          color: AppConstants.textMutedColor(context),
                        ),
                      ),
                    ),
                  ],
                ),
                if (_error != null) ...[
                  const SizedBox(height: 8),
                  Text(_error!, style: const TextStyle(color: Color(0xFFFCA5A5))),
                ],
                const SizedBox(height: 16),
                _mediaRow(),
                const SizedBox(height: 16),
                _labeled(
                  'Name',
                  Text(
                    contact.displayName,
                    style: TextStyle(
                      color: text,
                      fontSize: 18,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                _labeled(
                  'Company',
                  Text(
                    contact.company,
                    style: TextStyle(color: text, fontWeight: FontWeight.w600),
                  ),
                ),
                if (_kept(_draft.title))
                  _suggestionField(
                    label: 'Job Title',
                    candidate: _draft.title!,
                    onRemove: () => _reject(
                      (e) => e.title,
                      (c) => _draft.copyWith(title: c),
                    ),
                  ),
                if (_kept(_draft.about))
                  _suggestionField(
                    label: 'About',
                    candidate: _draft.about!,
                    onRemove: () => _reject(
                      (e) => e.about,
                      (c) => _draft.copyWith(about: c),
                    ),
                  ),
                if (_kept(_draft.location))
                  _suggestionField(
                    label: 'Address',
                    candidate: _draft.location!,
                    onRemove: () => _reject(
                      (e) => e.location,
                      (c) => _draft.copyWith(location: c),
                    ),
                  ),
                if (_kept(_draft.linkedin))
                  _suggestionField(
                    label: 'LinkedIn',
                    candidate: _draft.linkedin!,
                    link: true,
                    onRemove: () => _reject(
                      (e) => e.linkedin,
                      (c) => _draft.copyWith(linkedin: c),
                    ),
                  ),
                if (_kept(_draft.website))
                  _suggestionField(
                    label: 'Website',
                    candidate: _draft.website!,
                    link: true,
                    onRemove: () => _reject(
                      (e) => e.website,
                      (c) => _draft.copyWith(website: c),
                    ),
                  ),
                const SizedBox(height: 20),
                FilledButton(
                  onPressed: _saving || _starting ? null : _confirm,
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: Colors.black,
                    minimumSize: const Size.fromHeight(48),
                    shape: const StadiumBorder(),
                  ),
                  child: _saving
                      ? const SizedBox(
                          width: 22,
                          height: 22,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : const Text('Confirm profile'),
                ),
                TextButton(
                  onPressed: () => Navigator.of(context).pop(),
                  child: const Text('Review later'),
                ),
              ],
            ),
    );
  }

  bool _kept(EnrichmentCandidate? candidate) {
    return candidate != null &&
        candidate.value.trim().isNotEmpty &&
        candidate.accepted;
  }

  void _reject(
    EnrichmentCandidate? Function(ContactEnrichment) read,
    ContactEnrichment Function(EnrichmentCandidate?) write,
  ) {
    final current = read(_draft);
    if (current == null) return;
    setState(() => _draft = write(current.copyWith(accepted: false)));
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

  Widget _aiMarker() {
    return Padding(
      padding: const EdgeInsets.only(top: 6),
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

  Widget _suggestionField({
    required String label,
    required EnrichmentCandidate candidate,
    required VoidCallback onRemove,
    bool link = false,
  }) {
    final text = AppConstants.textColor(context);
    final value = candidate.value.trim();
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
                onPressed: onRemove,
                icon: Icon(
                  Icons.close,
                  size: 18,
                  color: AppConstants.textMutedColor(context),
                ),
              ),
            ],
          ),
          link
              ? InkWell(
                  onTap: () {
                    final href = value.startsWith('http') ? value : 'https://$value';
                    launchUrl(
                      Uri.parse(href),
                      mode: LaunchMode.externalApplication,
                    );
                  },
                  child: Text(
                    value,
                    style: const TextStyle(
                      color: Color(0xFF93C5FD),
                      decoration: TextDecoration.underline,
                    ),
                  ),
                )
              : Text(value, style: TextStyle(color: text, height: 1.35)),
          _aiMarker(),
        ],
      ),
    );
  }

  Widget _mediaRow() {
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
          height: 120,
          child: ListView(
            scrollDirection: Axis.horizontal,
            children: [
              _mediaTile(
                label: 'Photo',
                candidate: _draft.photo,
                round: true,
                fit: BoxFit.cover,
                onRemove: () => _reject(
                  (e) => e.photo,
                  (c) => _draft.copyWith(photo: c),
                ),
              ),
              const SizedBox(width: 10),
              _mediaTile(
                label: 'Logo',
                candidate: _draft.logo,
                fit: BoxFit.fitHeight,
                onRemove: () => _reject(
                  (e) => e.logo,
                  (c) => _draft.copyWith(logo: c),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }

  Widget _mediaTile({
    required String label,
    required EnrichmentCandidate? candidate,
    required VoidCallback onRemove,
    bool round = false,
    BoxFit fit = BoxFit.cover,
  }) {
    final muted = AppConstants.textMutedColor(context);
    final dark = AppConstants.isDark(context);
    final raw = candidate?.value ?? '';
    final kept = _kept(candidate) && !isJunkPhotoUrl(raw);
    final displayUrl = label == 'Logo' ? logoDevDisplayUrl(raw, dark: dark) : raw;
    return SizedBox(
      width: 88,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Stack(
            children: [
              Container(
                width: 88,
                height: 88,
                decoration: BoxDecoration(
                  color: label == 'Logo'
                      ? contactLogoPlateColor(context)
                      : AppConstants.elevatedColor(context),
                  borderRadius: BorderRadius.circular(round ? 999 : 14),
                  border: Border.all(color: AppConstants.borderColor(context)),
                ),
                clipBehavior: Clip.antiAlias,
                alignment: Alignment.center,
                child: kept
                    ? Image.network(
                        displayUrl,
                        key: ValueKey('review-$label-$displayUrl'),
                        width: 88,
                        height: 88,
                        fit: fit,
                        errorBuilder: (_, _, _) => Text(
                          label,
                          style: TextStyle(color: muted, fontSize: 11),
                        ),
                      )
                    : (_status == 'enriching' || _starting)
                    ? SizedBox(
                        width: 16,
                        height: 16,
                        child: CircularProgressIndicator(
                          strokeWidth: 2,
                          color: muted,
                        ),
                      )
                    : Text(
                        label,
                        style: TextStyle(color: muted, fontSize: 11),
                      ),
              ),
              if (kept)
                Positioned(
                  top: 0,
                  right: 0,
                  child: IconButton(
                    tooltip: 'Remove',
                    visualDensity: VisualDensity.compact,
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(minWidth: 28, minHeight: 28),
                    onPressed: onRemove,
                    icon: Icon(
                      Icons.close,
                      size: 16,
                      color: AppConstants.textMutedColor(context),
                    ),
                  ),
                ),
            ],
          ),
          if (kept) _aiMarker(),
        ],
      ),
    );
  }
}
