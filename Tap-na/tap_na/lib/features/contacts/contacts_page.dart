import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_lucide_animated/flutter_lucide_animated.dart' as lucide;

import '../../core/app_constants.dart';
import '../../core/tap_icon.dart';
import 'add_contact_page.dart';
import 'contact_detail_page.dart';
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
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      _loadAndSync();
    });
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
            enrichment: snap.enrichment,
          ),
        );
      }
    } catch (_) {
      /* offline / unauthenticated — keep local */
    }
  }

  Future<void> _addContact() async {
    final result = await Navigator.of(context).push<Object?>(
      MaterialPageRoute<Object?>(builder: (_) => const AddContactPage()),
    );
    if (!mounted) return;
    if (result is SavedContact) {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => ContactDetailPage(contactId: result.id),
        ),
      );
    }
  }

  @override
  Widget build(BuildContext context) {
    final textColor = AppConstants.textColor(context);
    return Scaffold(
      backgroundColor: AppConstants.backgroundColor(context),
      floatingActionButton: FloatingActionButton.extended(
        onPressed: _addContact,
        backgroundColor: Colors.white,
        foregroundColor: Colors.black,
        icon: const Icon(Icons.person_add_alt_1),
        label: const Text('Add contact'),
      ),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: ContactStore.instance,
          builder: (context, _) {
            final contacts = ContactStore.instance.contacts;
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
                Expanded(
                  child: contacts.isEmpty
                      ? Center(
                          child: Padding(
                            padding: const EdgeInsets.all(32),
                            child: Text(
                              'Add a contact to build a rich profile with photo, banner, and company details.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: AppConstants.textSecondaryColor(context),
                              ),
                            ),
                          ),
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.fromLTRB(20, 8, 20, 100),
                          itemCount: contacts.length,
                          separatorBuilder: (_, _) => const SizedBox(height: 8),
                          itemBuilder: (context, index) {
                            final contact = contacts[index];
                            return _ContactTile(contact: contact);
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

  @override
  Widget build(BuildContext context) {
    final detail = [
      contact.company.trim(),
      contact.phone.trim(),
      contact.sourceLabel,
    ].where((part) => part.isNotEmpty).take(2).join(' · ');
    final photo = contact.photoPath;
    final textColor = AppConstants.textColor(context);
    final hasNetworkPhoto = contact.photoUrl.isNotEmpty;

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
                backgroundImage: photo != null && File(photo).existsSync()
                    ? FileImage(File(photo))
                    : hasNetworkPhoto
                    ? NetworkImage(contact.photoUrl)
                    : null,
                child:
                    (photo != null && File(photo).existsSync()) ||
                        hasNetworkPhoto
                    ? null
                    : Text(
                        contact.initials,
                        style: TextStyle(
                          color: textColor,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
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
                    if (contact.needsEnrichmentReview)
                      Padding(
                        padding: const EdgeInsets.only(top: 4),
                        child: Text(
                          contact.enrichmentStatus == 'enriching'
                              ? 'Enriching…'
                              : 'Review suggestions',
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
                  tooltip: 'Review',
                  onPressed: () {
                    Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) =>
                            EnrichmentReviewPage(contactId: contact.id),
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
