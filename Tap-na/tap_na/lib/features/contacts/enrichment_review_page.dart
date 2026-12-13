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
      if (existing != null && existing.value.isNotEmpty) return existing;
      if (url.trim().isEmpty) return null;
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
      banner: seed(e.banner, contact.bannerUrl),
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
            banner: _mergeChoice(_draft.banner, snap.enrichment.banner),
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
    return remote.copyWith(accepted: local?.accepted ?? remote.confidence >= 0.6);
  }

  void _setField(
    EnrichmentCandidate? Function(ContactEnrichment) read,
    ContactEnrichment Function(EnrichmentCandidate?) write,
    EnrichmentCandidate next,
  ) {
    setState(() => _draft = write(next));
  }

  Future<bool> _confirmPhotoKeep(EnrichmentCandidate candidate) async {
    final url = candidate.value.trim();
    if (url.isEmpty) return false;
    final ok = await showDialog<bool>(
      context: context,
      useRootNavigator: true,
      builder: (ctx) {
        final text = AppConstants.textColor(ctx);
        return AlertDialog(
          backgroundColor: AppConstants.cardColor(ctx),
          title: Text(
            'Use this profile picture?',
            style: TextStyle(color: text, fontWeight: FontWeight.w700),
          ),
          content: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              ClipOval(
                child: Image.network(
                  url,
                  key: ValueKey('confirm-photo-$url'),
                  width: 160,
                  height: 160,
                  fit: BoxFit.cover,
                  gaplessPlayback: true,
                  errorBuilder: (_, _, _) => Container(
                    width: 160,
                    height: 160,
                    color: AppConstants.btnSecondaryColor(ctx),
                    alignment: Alignment.center,
                    child: Text(
                      'Could not load',
                      style: TextStyle(
                        color: AppConstants.textMutedColor(ctx),
                      ),
                    ),
                  ),
                ),
              ),
              const SizedBox(height: 12),
              Text(
                'Confirm this image as the contact profile photo.',
                style: TextStyle(
                  color: AppConstants.textSecondaryColor(ctx),
                ),
              ),
            ],
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(ctx, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(ctx, true),
              style: FilledButton.styleFrom(
                backgroundColor: Colors.white,
                foregroundColor: Colors.black,
              ),
              child: const Text('Use photo'),
            ),
          ],
        );
      },
    );
    return ok == true;
  }

  Future<void> _onPhotoKeepSelected(bool keep) async {
    final photo = _draft.photo;
    if (photo == null || photo.value.isEmpty) return;
    if (!keep) {
      setState(() => _draft = _draft.copyWith(photo: photo.copyWith(accepted: false)));
      return;
    }
    if (photo.accepted) return;
    final confirmed = await _confirmPhotoKeep(photo);
    if (!mounted) return;
    if (confirmed) {
      setState(
        () => _draft = _draft.copyWith(photo: photo.copyWith(accepted: true)),
      );
    }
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
        'banner': _draft.banner?.toJson(),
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
      final acceptedBanner = acceptedLogo.isNotEmpty
          ? acceptedLogo
          : (acceptedPhoto.isNotEmpty
                ? acceptedPhoto
                : (_draft.banner?.accepted == true ? _draft.banner!.value : ''));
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
                Text(
                  contact.displayName,
                  style: TextStyle(
                    color: text,
                    fontSize: 24,
                    fontWeight: FontWeight.w800,
                  ),
                ),
                Text(
                  contact.company,
                  style: TextStyle(
                    color: AppConstants.textSecondaryColor(context),
                  ),
                ),
                const SizedBox(height: 8),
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
                    Text(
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
                  ],
                ),
                if (_error != null) ...[
                  const SizedBox(height: 8),
                  Text(_error!, style: const TextStyle(color: Color(0xFFFCA5A5))),
                ],
                const SizedBox(height: 16),
                Text(
                  'Media',
                  style: TextStyle(
                    color: text,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                Row(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Expanded(
                      flex: 5,
                      child: _imageChoice(
                        label: 'Banner',
                        candidate: _draft.banner,
                        height: 88,
                        fit: BoxFit.fitWidth,
                        onChanged: (next) => _setField(
                          (e) => e.banner,
                          (c) => _draft.copyWith(banner: c),
                          next,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 3,
                      child: _imageChoice(
                        label: 'Photo',
                        candidate: _draft.photo,
                        height: 88,
                        round: true,
                        requirePhotoConfirm: true,
                        onChanged: (next) => _setField(
                          (e) => e.photo,
                          (c) => _draft.copyWith(photo: c),
                          next,
                        ),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      flex: 3,
                      child: _imageChoice(
                        label: 'Logo',
                        candidate: _draft.logo,
                        height: 88,
                        fit: BoxFit.fitHeight,
                        onChanged: (next) => _setField(
                          (e) => e.logo,
                          (c) => _draft.copyWith(logo: c),
                          next,
                        ),
                      ),
                    ),
                  ],
                ),
                const SizedBox(height: 16),
                _section(
                  title: 'Position',
                  child: _linkChoice(
                    candidate: _draft.title,
                    onChanged: (next) => _setField(
                      (e) => e.title,
                      (c) => _draft.copyWith(title: c),
                      next,
                    ),
                  ),
                ),
                _section(
                  title: 'About',
                  child: _linkChoice(
                    candidate: _draft.about,
                    onChanged: (next) => _setField(
                      (e) => e.about,
                      (c) => _draft.copyWith(about: c),
                      next,
                    ),
                  ),
                ),
                _section(
                  title: 'Company address',
                  child: _textChoice(
                    candidate: _draft.location,
                    onChanged: (next) => _setField(
                      (e) => e.location,
                      (c) => _draft.copyWith(location: c),
                      next,
                    ),
                  ),
                ),
                _section(
                  title: 'LinkedIn',
                  child: _linkChoice(
                    candidate: _draft.linkedin,
                    onChanged: (next) => _setField(
                      (e) => e.linkedin,
                      (c) => _draft.copyWith(linkedin: c),
                      next,
                    ),
                  ),
                ),
                _section(
                  title: 'Website',
                  child: _linkChoice(
                    candidate: _draft.website,
                    onChanged: (next) => _setField(
                      (e) => e.website,
                      (c) => _draft.copyWith(website: c),
                      next,
                    ),
                  ),
                ),
                if (_draft.companyCandidates.isNotEmpty) ...[
                  const SizedBox(height: 8),
                  Text(
                    'Possible companies',
                    style: TextStyle(
                      color: text,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                  const SizedBox(height: 8),
                  for (final company in _draft.companyCandidates)
                    ListTile(
                      contentPadding: EdgeInsets.zero,
                      title: Text(
                        company.name.isEmpty ? company.value : company.name,
                        style: TextStyle(color: text),
                      ),
                      subtitle: Text(
                        company.value,
                        style: TextStyle(
                          color: AppConstants.textMutedColor(context),
                        ),
                      ),
                    ),
                ],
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

  Widget _section({required String title, required Widget child}) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(
            title,
            style: TextStyle(
              color: AppConstants.textColor(context),
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 8),
          child,
        ],
      ),
    );
  }

  Widget _imageChoice({
    required EnrichmentCandidate? candidate,
    required double height,
    required ValueChanged<EnrichmentCandidate> onChanged,
    String label = '',
    bool round = false,
    BoxFit fit = BoxFit.cover,
    bool requirePhotoConfirm = false,
  }) {
    final value = candidate?.value ?? '';
    final accepted = candidate?.accepted == true;
    final muted = AppConstants.textMutedColor(context);
    final dark = AppConstants.isDark(context);
    final displayUrl = label == 'Logo'
        ? logoDevDisplayUrl(value, dark: dark)
        : value;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (label.isNotEmpty)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: Text(
              label,
              style: TextStyle(
                color: AppConstants.textColor(context),
                fontWeight: FontWeight.w600,
                fontSize: 13,
              ),
            ),
          ),
        if (displayUrl.isNotEmpty)
          ClipRRect(
            borderRadius: BorderRadius.circular(round ? 999 : 12),
            child: ColoredBox(
              color: const Color(0xFFF3F4F6),
              child: Image.network(
                displayUrl,
                key: ValueKey('review-$label-$displayUrl'),
                height: height,
                width: double.infinity,
                fit: fit,
                alignment: Alignment.center,
                gaplessPlayback: true,
                cacheWidth: (MediaQuery.devicePixelRatioOf(context) * 240)
                    .round(),
                errorBuilder: (_, _, _) => Container(
                  height: height,
                  color: AppConstants.cardColor(context),
                  alignment: Alignment.center,
                  child: Text(
                    'Failed',
                    style: TextStyle(color: muted, fontSize: 11),
                  ),
                ),
              ),
            ),
          )
        else
          Container(
            height: height,
            width: double.infinity,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: AppConstants.cardColor(context),
              borderRadius: BorderRadius.circular(round ? 999 : 12),
            ),
            child: _status == 'enriching' || _starting
                ? SizedBox(
                    width: 16,
                    height: 16,
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: muted,
                    ),
                  )
                : Text(
                    'None',
                    style: TextStyle(color: muted, fontSize: 12),
                  ),
          ),
        if (candidate != null && value.isNotEmpty) ...[
          const SizedBox(height: 4),
          Text(
            '${(candidate.confidence * 100).round()}%',
            style: TextStyle(color: muted, fontSize: 11),
            maxLines: 1,
            overflow: TextOverflow.ellipsis,
          ),
          const SizedBox(height: 2),
          Wrap(
            spacing: 4,
            runSpacing: 0,
            children: [
              FilterChip(
                label: const Text('Keep'),
                selected: accepted,
                visualDensity: VisualDensity.compact,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                onSelected: (on) {
                  if (requirePhotoConfirm) {
                    unawaited(_onPhotoKeepSelected(on));
                  } else {
                    onChanged(candidate.copyWith(accepted: on));
                  }
                },
              ),
              FilterChip(
                label: const Text('Skip'),
                selected: !accepted,
                visualDensity: VisualDensity.compact,
                materialTapTargetSize: MaterialTapTargetSize.shrinkWrap,
                onSelected: (on) {
                  if (requirePhotoConfirm) {
                    unawaited(_onPhotoKeepSelected(!on));
                  } else {
                    onChanged(candidate.copyWith(accepted: !on));
                  }
                },
              ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _textChoice({
    required EnrichmentCandidate? candidate,
    required ValueChanged<EnrichmentCandidate> onChanged,
  }) {
    final value = candidate?.value ?? '';
    final accepted = candidate?.accepted == true;
    final text = AppConstants.textColor(context);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (value.isNotEmpty)
          InkWell(
            onTap: () => launchUrl(
              Uri.parse(
                'https://www.google.com/maps/search/?api=1&query=${Uri.encodeComponent(value)}',
              ),
              mode: LaunchMode.externalApplication,
            ),
            child: Text(
              value,
              style: TextStyle(color: text, height: 1.35),
            ),
          )
        else
          Text(
            'No suggestion yet',
            style: TextStyle(color: AppConstants.textMutedColor(context)),
          ),
        if (candidate != null && value.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(
            '${(candidate.confidence * 100).round()}% · ${candidate.source}',
            style: TextStyle(
              color: AppConstants.textMutedColor(context),
              fontSize: 12,
            ),
          ),
          Row(
            children: [
              FilterChip(
                label: const Text('Accept'),
                selected: accepted,
                onSelected: (on) =>
                    onChanged(candidate.copyWith(accepted: on)),
              ),
              const SizedBox(width: 8),
              FilterChip(
                label: const Text('Reject'),
                selected: !accepted,
                onSelected: (on) =>
                    onChanged(candidate.copyWith(accepted: !on)),
              ),
            ],
          ),
        ],
      ],
    );
  }

  Widget _linkChoice({
    required EnrichmentCandidate? candidate,
    required ValueChanged<EnrichmentCandidate> onChanged,
  }) {
    final value = candidate?.value ?? '';
    final accepted = candidate?.accepted == true;
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (value.isNotEmpty)
          InkWell(
            onTap: () => launchUrl(
              Uri.parse(value),
              mode: LaunchMode.externalApplication,
            ),
            child: Text(
              value,
              style: const TextStyle(
                color: Color(0xFF93C5FD),
                decoration: TextDecoration.underline,
              ),
            ),
          )
        else
          Text(
            'No suggestion yet',
            style: TextStyle(color: AppConstants.textMutedColor(context)),
          ),
        if (candidate != null && value.isNotEmpty) ...[
          const SizedBox(height: 6),
          Text(
            '${(candidate.confidence * 100).round()}% · ${candidate.source}',
            style: TextStyle(
              color: AppConstants.textMutedColor(context),
              fontSize: 12,
            ),
          ),
          Row(
            children: [
              FilterChip(
                label: const Text('Accept'),
                selected: accepted,
                onSelected: (on) =>
                    onChanged(candidate.copyWith(accepted: on)),
              ),
              const SizedBox(width: 8),
              FilterChip(
                label: const Text('Reject'),
                selected: !accepted,
                onSelected: (on) =>
                    onChanged(candidate.copyWith(accepted: !on)),
              ),
            ],
          ),
        ],
      ],
    );
  }
}
