import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_lucide_animated/flutter_lucide_animated.dart' as lucide;

import '../../core/app_constants.dart';
import '../../core/tap_icon.dart';
import 'add_contact_page.dart';
import 'contact_detail_page.dart';
import 'contact_media.dart';
import 'contact_store.dart';
import 'contact_time.dart';
import 'contacts_api.dart';
import 'enrichment_review_page.dart';
import 'saved_contact.dart';

class ContactsPage extends StatefulWidget {
  const ContactsPage({super.key, required this.search});

  final TextEditingController search;

  @override
  State<ContactsPage> createState() => _ContactsPageState();
}

class _ContactsPageState extends State<ContactsPage> {
  Timer? _enrichPoll;
  final _api = ContactsApi();

  @override
  void initState() {
    super.initState();
    widget.search.addListener(_onSearchChanged);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadAndSync();
      _startEnrichmentPolling();
    });
  }

  @override
  void didUpdateWidget(covariant ContactsPage oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.search != widget.search) {
      oldWidget.search.removeListener(_onSearchChanged);
      widget.search.addListener(_onSearchChanged);
    }
  }

  @override
  void dispose() {
    widget.search.removeListener(_onSearchChanged);
    _enrichPoll?.cancel();
    super.dispose();
  }

  void _onSearchChanged() {
    if (mounted) setState(() {});
  }

  void _startEnrichmentPolling() {
    _enrichPoll?.cancel();
    _enrichPoll = Timer.periodic(const Duration(seconds: 1), (_) {
      unawaited(_pollEnriching());
    });
  }

  bool _pollBusy = false;

  Future<void> _pollEnriching() async {
    if (_pollBusy) return;
    final enriching = ContactStore.instance.contacts
        .where((c) => c.enrichmentStatus == 'enriching')
        .toList();
    if (enriching.isEmpty) return;
    _pollBusy = true;
    try {
      for (final contact in enriching) {
        try {
          final snap = await _api.fetchEnrichment(contact.id);
          await ContactStore.instance.update(
            contact.copyWith(
              enrichmentStatus: snap.status,
              enrichmentStage: snap.enrichmentStage,
              enrichment: snap.enrichment,
              website: snap.website.isNotEmpty ? snap.website : contact.website,
              linkedinUrl: snap.linkedinUrl.isNotEmpty
                  ? snap.linkedinUrl
                  : contact.linkedinUrl,
              logoUrl: snap.logoUrl.isNotEmpty ? snap.logoUrl : contact.logoUrl,
              photoUrl: snap.photoUrl.isNotEmpty
                  ? (isJunkPhotoUrl(snap.photoUrl) ? '' : snap.photoUrl)
                  : (isJunkPhotoUrl(contact.photoUrl) ? '' : contact.photoUrl),
              bannerUrl: resolvedContactBannerUrl(
                logoUrl: snap.logoUrl.isNotEmpty ? snap.logoUrl : contact.logoUrl,
                photoUrl:
                    snap.photoUrl.isNotEmpty ? snap.photoUrl : contact.photoUrl,
                fallback: snap.bannerUrl.isNotEmpty
                    ? snap.bannerUrl
                    : contact.bannerUrl,
              ),
              title: snap.title.isNotEmpty ? snap.title : contact.title,
              about: snap.about.isNotEmpty ? snap.about : contact.about,
              location:
                  snap.location.isNotEmpty ? snap.location : contact.location,
              company: snap.company.isNotEmpty ? snap.company : contact.company,
            ),
          );
        } catch (_) {
          /* keep polling */
        }
      }
    } finally {
      _pollBusy = false;
    }
  }

  Future<void> _loadAndSync() async {
    await ContactStore.instance.ensureLoaded();
    try {
      final remote = await ContactsApi().list();
      for (final snap in remote) {
        if (snap.id.isEmpty || snap.name.isEmpty) continue;
        final existing = ContactStore.instance.find(snap.id);
        await ContactStore.instance.upsertRemote(
          SavedContact(
            id: snap.id,
            name: snap.name,
            phone: snap.phone,
            email: snap.email,
            company: snap.company,
            title: snap.title,
            about: snap.about,
            location: snap.location,
            note: existing?.note ?? '',
            source: existing?.source ?? 'manual',
            createdAt: existing?.createdAt ?? DateTime.now(),
            website: snap.website,
            linkedinUrl: snap.linkedinUrl,
            country: snap.country.isEmpty ? 'NA' : snap.country,
            logoUrl: snap.logoUrl,
            bannerUrl: snap.bannerUrl,
            photoUrl: snap.photoUrl,
            photoPath: existing?.photoPath,
            cardImagePath: existing?.cardImagePath,
            audioPath: existing?.audioPath,
            logoPath: existing?.logoPath,
            bannerPath: existing?.bannerPath,
            enrichmentStatus: snap.status,
            enrichmentStage: snap.enrichmentStage,
            enrichment: snap.enrichment,
            tags: existing?.tags ?? const [],
          ),
        );
      }
    } catch (_) {
      /* offline / unauthenticated — keep local */
    }
  }

  Future<void> _addContact() async {
    await Navigator.of(context).push<Object?>(
      MaterialPageRoute<Object?>(builder: (_) => const AddContactPage()),
    );
    if (!mounted) return;
    unawaited(_pollEnriching());
  }

  List<SavedContact> _filtered(List<SavedContact> contacts) {
    final q = widget.search.text.trim().toLowerCase();
    final matched = q.isEmpty
        ? List<SavedContact>.from(contacts)
        : contacts.where((contact) {
            final haystack = [
              contact.name,
              contact.company,
              contact.phone,
              contact.email,
              contact.title,
              ...contact.tags,
            ].join(' ').toLowerCase();
            return haystack.contains(q);
          }).toList();
    matched.sort((a, b) => b.createdAt.compareTo(a.createdAt));
    return matched;
  }

  Widget _contactDismissible(SavedContact contact) {
    return Dismissible(
      key: ValueKey('contact-${contact.id}'),
      direction: DismissDirection.endToStart,
      confirmDismiss: (_) => _confirmDelete(contact),
      onDismissed: (_) => _deleteContact(contact),
      background: Container(
        alignment: Alignment.centerRight,
        padding: const EdgeInsets.only(right: 20),
        decoration: BoxDecoration(
          color: const Color(0xFF7F1D1D),
          borderRadius: BorderRadius.circular(16),
        ),
        child: const Icon(Icons.delete_outline, color: Colors.white),
      ),
      child: _ContactTile(contact: contact),
    );
  }

  Future<bool> _confirmDelete(SavedContact contact) async {
    final ok = await showDialog<bool>(
      context: context,
      useRootNavigator: true,
      builder: (context) => AlertDialog(
        title: const Text('Delete this contact?'),
        content: Text(
          'Remove ${contact.displayName} from your contacts? This cannot be undone.',
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Delete'),
          ),
        ],
      ),
    );
    return ok == true;
  }

  Future<void> _deleteContact(SavedContact contact) async {
    await ContactStore.instance.delete(contact.id);
    try {
      await ContactsApi().delete(contact.id);
    } catch (_) {
      /* local delete still applies */
    }
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final fabBottom = 72 + bottomInset;
    return Scaffold(
      backgroundColor: AppConstants.backgroundColor(context),
      extendBody: true,
      floatingActionButtonLocation: FloatingActionButtonLocation.endFloat,
      floatingActionButton: Padding(
        padding: EdgeInsets.only(bottom: fabBottom),
        child: FloatingActionButton.extended(
          onPressed: _addContact,
          backgroundColor: Colors.white,
          foregroundColor: Colors.black,
          icon: const Icon(Icons.person_add_alt_1),
          label: const Text('Add contact'),
        ),
      ),
      body: SafeArea(
        bottom: false,
        child: ListenableBuilder(
          listenable: Listenable.merge([
            ContactStore.instance,
            widget.search,
          ]),
          builder: (context, _) {
            final query = widget.search.text.trim();
            final contacts = _filtered(ContactStore.instance.contacts);
            final groups = groupByContactTime(
              contacts,
              (contact) => contact.createdAt,
            );
            return contacts.isEmpty
                ? Center(
                    child: Padding(
                      padding: const EdgeInsets.all(32),
                      child: Text(
                        query.isEmpty
                            ? 'Add a contact to build a rich profile with photo, banner, and company details.'
                            : 'No contacts match your search.',
                        textAlign: TextAlign.center,
                        style: TextStyle(
                          color: AppConstants.textSecondaryColor(context),
                        ),
                      ),
                    ),
                  )
                : ListView(
                    padding: EdgeInsets.fromLTRB(20, 8, 20, 120 + fabBottom),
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
                        for (final contact in group.items) ...[
                          _contactDismissible(contact),
                          const SizedBox(height: 8),
                        ],
                      ],
                    ],
                  );
          },
        ),
      ),
    );
  }
}

class _ContactTile extends StatelessWidget {
  const _ContactTile({required this.contact});

  final SavedContact contact;

  String? get _statusLine {
    switch (contact.enrichmentStatus) {
      case 'enriching':
        final stage = contact.enrichmentStage.trim();
        return stage.isNotEmpty ? stage : 'Enriching…';
      case 'ready':
        return 'Review suggestions';
      case 'failed':
        return 'Enrichment failed';
      default:
        return null;
    }
  }

  @override
  Widget build(BuildContext context) {
    final detail = [
      contact.company.trim(),
      contact.phone.trim(),
      contact.sourceLabel,
    ].where((part) => part.isNotEmpty).take(2).join(' · ');
    final textColor = AppConstants.textColor(context);
    final avatar = contactAvatarProvider(contact);
    final logoAsAvatar = contactUsesLogoAsAvatar(contact);
    final statusLine = _statusLine;

    return Material(
      color: AppConstants.cardColor(context),
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: () {
          Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => ContactDetailPage(contactId: contact.id),
            ),
          );
        },
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              _ContactListAvatar(
                key: ValueKey(
                  '${contact.id}-${contact.photoUrl}-${contact.logoUrl}-${contact.photoPath}',
                ),
                contact: contact,
                image: avatar,
                logoAsAvatar: logoAsAvatar,
                textColor: textColor,
              ),
              const SizedBox(width: 12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      contact.displayName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: TextStyle(
                        color: textColor,
                        fontWeight: FontWeight.w700,
                        fontSize: 16,
                      ),
                    ),
                    if (detail.isNotEmpty)
                      Text(
                        detail,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: AppConstants.textSecondaryColor(context),
                          fontSize: 13,
                        ),
                      ),
                    if (statusLine != null)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          statusLine,
                          style: TextStyle(
                            color: AppConstants.textMutedColor(context),
                            fontSize: 12,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              if (contact.needsEnrichmentReview)
                IconButton(
                  tooltip: contact.enrichmentStatus == 'enriching'
                      ? 'Enriching'
                      : 'Review',
                  onPressed: contact.enrichmentStatus == 'enriching'
                      ? null
                      : () {
                          Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) => EnrichmentReviewPage(
                                contactId: contact.id,
                              ),
                            ),
                          );
                        },
                  icon: contact.enrichmentStatus == 'enriching'
                      ? const SizedBox(
                          width: 18,
                          height: 18,
                          child: CircularProgressIndicator(strokeWidth: 2),
                        )
                      : Icon(Icons.auto_awesome, color: textColor),
                ),
              if (contact.audioPath != null)
                const TapIcon(
                  lucide.mic,
                  color: AppConstants.textMuted,
                  size: 18,
                ),
              const TapIcon(
                lucide.chevron_right,
                color: AppConstants.textMuted,
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _ContactListAvatar extends StatelessWidget {
  const _ContactListAvatar({
    super.key,
    required this.contact,
    required this.image,
    required this.logoAsAvatar,
    required this.textColor,
  });

  final SavedContact contact;
  final ImageProvider? image;
  final bool logoAsAvatar;
  final Color textColor;

  @override
  Widget build(BuildContext context) {
    if (image == null) {
      return CircleAvatar(
        radius: 24,
        backgroundColor: AppConstants.btnSecondaryColor(context),
        child: Text(
          contact.initials,
          style: TextStyle(color: textColor, fontWeight: FontWeight.w700),
        ),
      );
    }
    if (logoAsAvatar) {
      return contactLogoCircle(
        context: context,
        image: image!,
        size: 48,
        borderColor: AppConstants.avatarBorderColor(context),
        borderWidth: 1.5,
      );
    }
    return Container(
      width: 48,
      height: 48,
      decoration: BoxDecoration(
        shape: BoxShape.circle,
        color: AppConstants.btnSecondaryColor(context),
        border: Border.all(
          color: AppConstants.avatarBorderColor(context),
          width: 1.5,
        ),
      ),
      clipBehavior: Clip.antiAlias,
      child: Image(
        image: image!,
        fit: BoxFit.cover,
        errorBuilder: (_, _, _) => Center(
          child: Text(
            contact.initials,
            style: TextStyle(color: textColor, fontWeight: FontWeight.w700),
          ),
        ),
      ),
    );
  }
}
