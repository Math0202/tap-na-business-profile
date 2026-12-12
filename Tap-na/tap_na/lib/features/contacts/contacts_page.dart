import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_lucide_animated/flutter_lucide_animated.dart' as lucide;

import '../../core/app_constants.dart';
import '../../core/tap_icon.dart';
import 'contact_detail_page.dart';
import 'contact_store.dart';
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
    ContactStore.instance.ensureLoaded();
  }

  @override
  Widget build(BuildContext context) {
    final textColor = AppConstants.textColor(context);
    return Scaffold(
      backgroundColor: AppConstants.backgroundColor(context),
      body: SafeArea(
        child: ListenableBuilder(
          listenable: ContactStore.instance,
          builder: (context, _) {
            final contacts = ContactStore.instance.contacts;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(
                    20,
                    16 + kToolbarHeight,
                    20,
                    8,
                  ),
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
                      ? const Center(
                          child: Padding(
                            padding: EdgeInsets.all(32),
                            child: Text(
                              'Contacts you scan, photograph, or record will show up here.',
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: AppConstants.textSecondary,
                              ),
                            ),
                          ),
                        )
                      : ListView.separated(
                          padding: const EdgeInsets.fromLTRB(20, 8, 20, 24),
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
                    : null,
                child: photo != null && File(photo).existsSync()
                    ? null
                    : TapIcon(lucide.user, color: textColor),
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
                  ],
                ),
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
