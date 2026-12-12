import 'dart:async';

import 'package:flutter/material.dart';
import 'package:flutter_lucide_animated/flutter_lucide_animated.dart' as lucide;

import '../../core/app_constants.dart';
import '../../core/tap_icon.dart';
import 'add_contact_page.dart';
import 'contact_detail_page.dart';
import 'contact_media.dart';
import 'contact_store.dart';
import 'contacts_api.dart';
import 'enrichment_review_page.dart';
import 'saved_contact.dart';

class ContactsPage extends StatefulWidget {
  const ContactsPage({super.key});

  @override
  State<ContactsPage> createState() => _ContactsPageState();
}

class _ContactsPageState extends State<ContactsPage> {
  Timer? _enrichPoll;
  final _api = ContactsApi();
  final _search = TextEditingController();
  String _query = '';

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadAndSync();
      _startEnrichmentPolling();
    });
  }

  @override
  void dispose() {
    _enrichPoll?.cancel();
    _search.dispose();
    super.dispose();
  }

  void _startEnrichmentPolling() {
    _enrichPoll?.cancel();
    _enrichPoll = Timer.periodic(const Duration(seconds: 2), (_) {
      unawaited(_pollEnriching());
    });
  }

  Future<void> _pollEnriching() async {
    final enriching = ContactStore.instance.contacts
        .where((c) => c.enrichmentStatus == 'enriching')
        .toList();
    if (enriching.isEmpty) return;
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
            bannerUrl:
                snap.bannerUrl.isNotEmpty ? snap.bannerUrl : contact.bannerUrl,
            photoUrl:
                snap.photoUrl.isNotEmpty ? snap.photoUrl : contact.photoUrl,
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
    final q = _query.trim().toLowerCase();
    if (q.isEmpty) return contacts;
    return contacts.where((contact) {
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
  }

  Future<bool> _confirmDelete(SavedContact contact) async {
    final ok = await showDialog<bool>(
      context: context,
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
    final textColor = AppConstants.textColor(context);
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
          listenable: ContactStore.instance,
          builder: (context, _) {
            final contacts = _filtered(ContactStore.instance.contacts);
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 8),
                  child: Text(
                    'Contacts',
                    style: TextStyle(
                      color: textColor,
                      fontSize: 28,
                      fontWeight: FontWeight.w700,
                    ),
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(20, 0, 20, 8),
                  child: TextField(
                    controller: _search,
                    style: TextStyle(color: textColor),
                    onChanged: (value) => setState(() => _query = value),
                    decoration: InputDecoration(
                      hintText: 'Search contact',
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
                  ),
                ),
                Expanded(
                  child: contacts.isEmpty
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(32),
                            child: Text(
                              _query.trim().isEmpty
                                  ? 'Add a contact to build a rich profile with photo, banner, and company details.'
                                  : 'No contacts match your search.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: AppConstants.textSecondaryColor(context),
                              ),
                            ),
                          ),
                        )
                      : ListView.separated(
                          padding: EdgeInsets.fromLTRB(
                            20,
                            8,
                            20,
                            120 + fabBottom,
                          ),
                          itemCount: contacts.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 8),
                          itemBuilder: (context, index) {
                            final contact = contacts[index];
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
                                child: const Icon(
                                  Icons.delete_outline,
                                  color: Colors.white,
                                ),
                              ),
                              child: _ContactTile(contact: contact),
                            );
                          },
                        ),
                ),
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
              CircleAvatar(
                radius: 24,
                backgroundColor: AppConstants.btnSecondaryColor(context),
                backgroundImage: avatar,
                child: avatar == null
                    ? Text(
                        contact.initials,
                        style: TextStyle(
                          color: textColor,
                          fontWeight: FontWeight.w700,
                        ),
                      )
                    : null,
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
