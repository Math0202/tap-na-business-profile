import 'package:flutter/material.dart';
import 'package:flutter_contacts/flutter_contacts.dart';
import 'package:flutter_lucide_animated/flutter_lucide_animated.dart' as lucide;

import '../../core/app_constants.dart';
import '../../core/tap_icon.dart';
import '../contacts/contact_store.dart';
import '../contacts/saved_contact.dart';
import '../scan/scan_page.dart';

Future<List<SavedContact>> showLinkContactsSheet(
  BuildContext context, {
  required List<String> selectedIds,
}) async {
  final result = await showModalBottomSheet<List<SavedContact>>(
    context: context,
    isScrollControlled: true,
    backgroundColor: AppConstants.cardColor(context),
    shape: const RoundedRectangleBorder(
      borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
    ),
    builder: (context) => _LinkContactsSheet(selectedIds: selectedIds),
  );
  return result ?? [];
}

class _LinkContactsSheet extends StatefulWidget {
  const _LinkContactsSheet({required this.selectedIds});
  final List<String> selectedIds;

  @override
  State<_LinkContactsSheet> createState() => _LinkContactsSheetState();
}

class _LinkContactsSheetState extends State<_LinkContactsSheet> {
  final _search = TextEditingController();
  final _picked = <String>{};

  @override
  void initState() {
    super.initState();
    _picked.addAll(widget.selectedIds);
    ContactStore.instance.ensureLoaded();
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    final text = AppConstants.textColor(context);
    final bottom = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(16, 12, 16, 16 + bottom),
      child: SizedBox(
        height: MediaQuery.sizeOf(context).height * 0.72,
        child: ListenableBuilder(
          listenable: ContactStore.instance,
          builder: (context, _) {
            final query = _search.text.trim().toLowerCase();
            final contacts = ContactStore.instance.contacts.where((contact) {
              if (query.isEmpty) return true;
              return contact.displayName.toLowerCase().contains(query) ||
                  contact.phone.toLowerCase().contains(query) ||
                  contact.company.toLowerCase().contains(query);
            }).toList();
            return Column(
              children: [
                Row(
                  children: [
                    Expanded(
                      child: TextField(
                        controller: _search,
                        onChanged: (_) => setState(() {}),
                        style: TextStyle(color: text),
                        decoration: InputDecoration(
                          hintText: 'Search contacts',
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
                            borderRadius: BorderRadius.circular(999),
                            borderSide: BorderSide.none,
                          ),
                        ),
                      ),
                    ),
                    const SizedBox(width: 8),
                    IconButton.filled(
                      style: IconButton.styleFrom(
                        backgroundColor: Colors.white,
                        foregroundColor: Colors.black,
                      ),
                      onPressed: _addContact,
                      icon: const Icon(Icons.person_add_alt_1),
                    ),
                  ],
                ),
                const SizedBox(height: 12),
                Expanded(
                  child: contacts.isEmpty
                      ? Center(
                          child: Text(
                            'No contacts yet.',
                            style: TextStyle(
                              color: AppConstants.textSecondaryColor(context),
                            ),
                          ),
                        )
                      : ListView.builder(
                          itemCount: contacts.length,
                          itemBuilder: (context, index) {
                            final contact = contacts[index];
                            final on = _picked.contains(contact.id);
                            return CheckboxListTile(
                              value: on,
                              onChanged: (value) {
                                setState(() {
                                  if (value == true) {
                                    _picked.add(contact.id);
                                  } else {
                                    _picked.remove(contact.id);
                                  }
                                });
                              },
                              title: Text(
                                contact.displayName,
                                style: TextStyle(color: text),
                              ),
                              subtitle: Text(
                                contact.phone.isEmpty
                                    ? contact.company
                                    : contact.phone,
                                style: TextStyle(
                                  color: AppConstants.textSecondaryColor(
                                    context,
                                  ),
                                ),
                              ),
                            );
                          },
                        ),
                ),
                FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: Colors.white,
                    foregroundColor: Colors.black,
                    minimumSize: const Size.fromHeight(48),
                    shape: const StadiumBorder(),
                  ),
                  onPressed: () {
                    final selected = ContactStore.instance.contacts
                        .where((contact) => _picked.contains(contact.id))
                        .toList();
                    Navigator.pop(context, selected);
                  },
                  child: const Text('Done'),
                ),
              ],
            );
          },
        ),
      ),
    );
  }

  Future<void> _addContact() async {
    final choice = await showDialog<String>(
      context: context,
      builder: (context) => SimpleDialog(
        title: const Text('Add contact'),
        children: [
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, 'phone'),
            child: const ListTile(
              leading: Icon(Icons.contacts),
              title: Text('Explore phone book'),
            ),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, 'create'),
            child: const ListTile(
              leading: Icon(Icons.person_add),
              title: Text('Create new'),
            ),
          ),
          SimpleDialogOption(
            onPressed: () => Navigator.pop(context, 'scan'),
            child: const ListTile(
              leading: Icon(Icons.qr_code_scanner),
              title: Text('Scan to add'),
            ),
          ),
        ],
      ),
    );
    if (!mounted || choice == null) return;
    if (choice == 'scan') {
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => ScanPage(onBack: () => Navigator.of(context).pop()),
        ),
      );
      await ContactStore.instance.ensureLoaded();
      setState(() {});
      return;
    }
    if (choice == 'phone') {
      final saved = await _fromPhoneBook();
      if (saved != null) setState(() => _picked.add(saved.id));
      return;
    }
    final saved = await _createManual();
    if (saved != null) setState(() => _picked.add(saved.id));
  }

  Future<SavedContact?> _fromPhoneBook() async {
    try {
      final status = await FlutterContacts.permissions.request(
        PermissionType.read,
      );
      if (status != PermissionStatus.granted &&
          status != PermissionStatus.limited) {
        return null;
      }
      final people = await FlutterContacts.getAll(
        properties: {
          ContactProperty.name,
          ContactProperty.phone,
          ContactProperty.email,
          ContactProperty.organization,
        },
      );
      if (!mounted) return null;
      final picked = await showModalBottomSheet<Contact>(
        context: context,
        backgroundColor: AppConstants.card,
        builder: (context) => ListView(
          children: [
            for (final person in people)
              ListTile(
                title: Text(
                  (person.displayName ?? '').trim().isEmpty
                      ? 'Unnamed contact'
                      : person.displayName!,
                  style: const TextStyle(color: Colors.white),
                ),
                onTap: () => Navigator.pop(context, person),
              ),
          ],
        ),
      );
      if (picked == null) return null;
      return ContactStore.instance.create(
        source: 'phonebook',
        name: picked.displayName ?? '',
        phone: picked.phones.isEmpty ? '' : picked.phones.first.number,
        email: picked.emails.isEmpty ? '' : picked.emails.first.address,
        company: picked.organizations.isEmpty
            ? ''
            : (picked.organizations.first.name ?? ''),
        title: picked.organizations.isEmpty
            ? ''
            : (picked.organizations.first.jobTitle ?? ''),
      );
    } catch (_) {
      return null;
    }
  }

  Future<SavedContact?> _createManual() async {
    final name = TextEditingController();
    final phone = TextEditingController();
    final email = TextEditingController();
    final company = TextEditingController();
    final saved = await showDialog<bool>(
      context: context,
      builder: (context) => AlertDialog(
        title: const Text('Create new'),
        content: Column(
          mainAxisSize: MainAxisSize.min,
          children: [
            TextField(
              controller: name,
              decoration: const InputDecoration(labelText: 'Name'),
            ),
            TextField(
              controller: phone,
              decoration: const InputDecoration(labelText: 'Phone'),
            ),
            TextField(
              controller: email,
              decoration: const InputDecoration(labelText: 'Email'),
            ),
            TextField(
              controller: company,
              decoration: const InputDecoration(labelText: 'Company'),
            ),
          ],
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(context, false),
            child: const Text('Cancel'),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(context, true),
            child: const Text('Save'),
          ),
        ],
      ),
    );
    if (saved != true || name.text.trim().isEmpty) return null;
    return ContactStore.instance.create(
      source: 'manual',
      name: name.text,
      phone: phone.text,
      email: email.text,
      company: company.text,
    );
  }
}

Widget contactIconButton({required VoidCallback onTap}) {
  return LinkContactCard(onTap: onTap);
}

class LinkContactCard extends StatelessWidget {
  const LinkContactCard({super.key, required this.onTap});

  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = AppConstants.textColor(context);
    return Material(
      color: AppConstants.cardColor(context),
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(16),
          child: Row(
            children: [
              TapIcon(lucide.users, size: 18, color: text),
              const SizedBox(width: 12),
              Expanded(
                child: Text(
                  'Link a contact',
                  style: TextStyle(
                    color: text,
                    fontWeight: FontWeight.w700,
                    fontSize: 16,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class LinkedContactCard extends StatelessWidget {
  const LinkedContactCard({super.key, required this.contact, this.onRemove});

  final SavedContact contact;
  final VoidCallback? onRemove;

  @override
  Widget build(BuildContext context) {
    final text = AppConstants.textColor(context);
    final detail = [
      contact.company.trim(),
      contact.phone.trim(),
    ].where((part) => part.isNotEmpty).take(1).join();
    return Material(
      color: AppConstants.cardColor(context),
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.all(16),
        child: Row(
          children: [
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    contact.displayName,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: TextStyle(
                      color: text,
                      fontWeight: FontWeight.w700,
                      fontSize: 16,
                    ),
                  ),
                  if (detail.isNotEmpty) ...[
                    const SizedBox(height: 4),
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
                ],
              ),
            ),
            if (onRemove != null)
              IconButton(
                tooltip: 'Remove contact',
                onPressed: onRemove,
                icon: Icon(Icons.close, color: text),
              ),
          ],
        ),
      ),
    );
  }
}
