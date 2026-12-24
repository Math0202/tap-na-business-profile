import 'package:flutter/material.dart';
import 'package:url_launcher/url_launcher.dart';

import 'contact_detail_page.dart';
import 'contact_store.dart';
import 'contacts_api.dart';
import 'saved_contact.dart';

class LeadExchangeResult {
  const LeadExchangeResult({
    this.contact,
    this.handoffUrl = '',
    this.error = '',
  });

  final SavedContact? contact;
  final String handoffUrl;
  final String error;
}

Future<LeadExchangeResult> exchangeLeadFromSlug(
  String slug, {
  String channel = 'qr',
}) async {
  final code = slug.trim();
  if (code.isEmpty) {
    return const LeadExchangeResult(error: 'Missing card or profile ID');
  }
  try {
    final json = await ContactsApi().exchange(code, channel: channel);
    final handoff = (json['handoff'] as String? ?? '').trim();
    final url = (json['url'] as String? ?? '').trim();
    if (handoff.isNotEmpty && url.isNotEmpty) {
      return LeadExchangeResult(handoffUrl: url);
    }
    final raw = json['contact'];
    if (raw is! Map) {
      return const LeadExchangeResult(error: 'Could not add this lead');
    }
    final snap = ContactEnrichmentSnapshot.fromJson(
      Map<String, dynamic>.from(raw),
    );
    final contact = SavedContact(
      id: snap.id,
      name: snap.name,
      phone: snap.phone,
      email: snap.email,
      company: snap.company,
      title: snap.title,
      about: snap.about,
      location: snap.location,
      note: '',
      source: 'exchange',
      createdAt: DateTime.tryParse(snap.createdAt) ?? DateTime.now(),
      website: snap.website,
      linkedinUrl: snap.linkedinUrl,
      country: snap.country.isEmpty ? 'NA' : snap.country,
      logoUrl: snap.logoUrl,
      bannerUrl: snap.bannerUrl,
      photoUrl: snap.photoUrl,
      enrichmentStatus: snap.status.isEmpty ? 'confirmed' : snap.status,
    );
    await ContactStore.instance.upsertRemote(contact);
    return LeadExchangeResult(contact: contact);
  } on ContactsApiException catch (err) {
    return LeadExchangeResult(error: err.message);
  } catch (err) {
    return LeadExchangeResult(error: err.toString());
  }
}

Future<void> openLeadExchange(
  BuildContext context,
  String slug, {
  String channel = 'qr',
}) async {
  final result = await exchangeLeadFromSlug(slug, channel: channel);
  if (!context.mounted) return;
  if (result.handoffUrl.isNotEmpty) {
    final uri = Uri.tryParse(result.handoffUrl);
    if (uri != null) {
      await launchUrl(uri, mode: LaunchMode.externalApplication);
    }
    return;
  }
  if (result.contact != null) {
    await Navigator.of(context, rootNavigator: true).push(
      MaterialPageRoute<void>(
        builder: (_) => ContactDetailPage(contactId: result.contact!.id),
      ),
    );
    return;
  }
  if (result.error.isNotEmpty) {
    ScaffoldMessenger.of(context).showSnackBar(
      SnackBar(content: Text(result.error)),
    );
  }
}
