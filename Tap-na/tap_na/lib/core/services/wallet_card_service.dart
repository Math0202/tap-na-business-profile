import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_contacts/flutter_contacts.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../models/profile_data.dart';
import '../models/vcard.dart';

/// Adds a digital business card to the device contact wallet.
class WalletCardService {
  WalletCardService._();
  static final WalletCardService instance = WalletCardService._();

  Future<void> addToWallet(
    BuildContext context, {
    required ProfileData profile,
    required BusinessCardFace face,
  }) async {
    final withUrl = profile.copyWith(
      publicProfileUrl: face.publicUrl.trim().isNotEmpty
          ? face.publicUrl.trim()
          : profile.publicProfileUrl,
    );
    final contact = _toContact(withUrl);

    try {
      final status = await FlutterContacts.permissions.request(
        PermissionType.write,
      );
      if (status == PermissionStatus.granted ||
          status == PermissionStatus.limited) {
        await FlutterContacts.create(contact);
        if (context.mounted) {
          ScaffoldMessenger.of(context).showSnackBar(
            const SnackBar(
              content: Text('Card added to your contacts wallet'),
            ),
          );
        }
        return;
      }
    } catch (_) {
      // Try native creator dialog next.
    }

    try {
      await FlutterContacts.native.showCreator(contact: contact);
      if (context.mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(content: Text('Add the card in your contacts app')),
        );
      }
      return;
    } catch (_) {
      // Fall through to vCard share.
    }

    try {
      final dir = await getTemporaryDirectory();
      final safe =
          withUrl.safeName.replaceAll(RegExp(r'[^A-Za-z0-9]+'), '_');
      final file = File('${dir.path}/$safe.vcf');
      await file.writeAsString(buildShareVcard(withUrl));
      await SharePlus.instance.share(
        ShareParams(
          files: [
            XFile(file.path, mimeType: 'text/vcard', name: '$safe.vcf'),
          ],
          subject: '${withUrl.safeName} — Digital Business Card',
          text: 'Add this digital business card to your wallet/contacts.',
        ),
      );
    } catch (err) {
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text('Could not add to wallet: $err')),
      );
    }
  }

  Contact _toContact(ProfileData profile) {
    final nameParts = profile.safeName
        .split(RegExp(r'\s+'))
        .where((p) => p.isNotEmpty)
        .toList();
    final first = nameParts.isEmpty ? '' : nameParts.first;
    final last = nameParts.length < 2 ? '' : nameParts.sublist(1).join(' ');

    String field(String key) {
      final raw = profile.raw[key];
      if (raw is String && raw.trim().isNotEmpty) return raw.trim();
      final nested = profile.raw['profile'];
      if (nested is Map) {
        final value = nested[key];
        if (value is String && value.trim().isNotEmpty) return value.trim();
      }
      return '';
    }

    final phones = <Phone>[];
    if (profile.phone.isNotEmpty) {
      phones.add(
        Phone(number: profile.phone, label: const Label(PhoneLabel.mobile)),
      );
    }
    final workCell = field('workCell');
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
    final addr =
        field('address').isNotEmpty ? field('address') : field('location');
    if (addr.isNotEmpty) {
      addresses.add(
        Address(street: addr, label: const Label(AddressLabel.work)),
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
    final website = field('website');
    if (website.isNotEmpty && website != profile.publicProfileUrl) {
      websites.add(
        Website(url: website, label: const Label(WebsiteLabel.work)),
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

    return Contact(
      name: Name(first: first, last: last),
      organizations: orgs,
      phones: phones,
      emails: emails,
      addresses: addresses,
      websites: websites,
      notes: notes,
    );
  }
}
