import 'package:flutter/material.dart';

import '../../core/app_constants.dart';
import '../../core/models/profile_data.dart';
import '../home/card_preview_sheet.dart';
import 'card_web_fallback_page.dart';
import 'contact_store.dart';
import 'contacts_api.dart';
import 'saved_contact.dart';

class LeadExchangeResult {
  const LeadExchangeResult({
    this.contact,
    this.profile,
    this.handoffUrl = '',
    this.error = '',
  });

  final SavedContact? contact;
  final ProfileData? profile;
  final String handoffUrl;
  final String error;
}

String webCardUrlForSlug(String slug) {
  final code = slug.trim();
  if (code.length == 6) {
    return '${AppConstants.baseUrl}/c/${Uri.encodeComponent(code)}';
  }
  return '${AppConstants.appPublicOrigin}/p/${Uri.encodeComponent(code)}';
}

Future<void> openWebCardFallback(
  BuildContext context,
  String slug, {
  String url = '',
}) async {
  final target = url.trim().isNotEmpty ? url.trim() : webCardUrlForSlug(slug);
  final uri = Uri.tryParse(target);
  if (uri == null || !context.mounted) return;
  await Navigator.of(context, rootNavigator: true).push(
    MaterialPageRoute<void>(
      builder: (_) => CardWebFallbackPage(url: uri.toString()),
    ),
  );
}

Future<void> undoExchangeLead(SavedContact contact) async {
  await ContactStore.instance.delete(contact.id);
  try {
    await ContactsApi().delete(contact.id);
  } catch (_) {
    /* local delete still applies */
  }
}

TappedCardPreviewData tappedPreviewFromExchange(LeadExchangeResult result) {
  return TappedCardPreviewData(
    profile: result.profile,
    contact: result.contact,
    handoffUrl: result.handoffUrl,
    error: result.error,
  );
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
    if (handoff.isNotEmpty) {
      return LeadExchangeResult(
        handoffUrl: url.isNotEmpty ? url : webCardUrlForSlug(code),
      );
    }
    final raw = json['contact'];
    if (raw is! Map) {
      return LeadExchangeResult(
        error: 'Could not add this lead',
        handoffUrl: url.isNotEmpty ? url : webCardUrlForSlug(code),
      );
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
      peerProfileId: snap.peerProfileId,
    );
    await ContactStore.instance.upsertRemote(contact);
    ProfileData? profile;
    final profileRaw = json['profile'];
    if (profileRaw is Map) {
      profile = ProfileData.fromApi({
        'profile': Map<String, dynamic>.from(profileRaw),
        'shareSlug': profileRaw['shareSlug'],
        'publicProfileUrl':
            (profileRaw['publicProfileUrl'] as String? ?? url).trim(),
      });
    }
    return LeadExchangeResult(contact: contact, profile: profile);
  } on ContactsApiException catch (err) {
    return LeadExchangeResult(
      error: err.message,
      handoffUrl: webCardUrlForSlug(code),
    );
  } catch (err) {
    return LeadExchangeResult(
      error: err.toString(),
      handoffUrl: webCardUrlForSlug(code),
    );
  }
}

Future<void> openLeadExchange(
  BuildContext context,
  String slug, {
  String channel = 'qr',
}) async {
  if (!context.mounted) return;
  final fallback = await showTappedDigitalCardPreview(
    context,
    load: () async {
      final result = await exchangeLeadFromSlug(slug, channel: channel);
      return tappedPreviewFromExchange(result);
    },
    onUndoLead: undoExchangeLead,
  );
  if (!context.mounted || fallback == null) return;
  if (fallback.canPreview) return;
  await openWebCardFallback(context, slug, url: fallback.handoffUrl);
}
