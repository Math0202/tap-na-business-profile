import 'package:flutter/material.dart';

import '../contacts/contact_detail_page.dart';
import '../contacts/contact_store.dart';
import '../contacts/saved_contact.dart';
import 'event_chat_page.dart';
import 'event_demo_store.dart';
import 'event_models.dart';

Future<SavedContact> upsertEventContact({
  required EventParticipant peer,
  required EventItem event,
}) async {
  final store = ContactStore.instance;
  await store.ensureLoaded();

  SavedContact? existing;
  for (final c in store.contacts) {
    if (c.source == 'event' &&
        c.name.trim().toLowerCase() == peer.name.trim().toLowerCase() &&
        c.company.trim().toLowerCase() == peer.company.trim().toLowerCase()) {
      existing = c;
      break;
    }
  }

  final hidden = peer.personalHidden;
  final phone = hidden ? '' : peer.phone;
  final email = hidden ? '' : peer.email;

  if (existing != null) {
    final refreshed = existing.copyWith(
      title: peer.title.isNotEmpty ? peer.title : existing.title,
      phone: phone.isNotEmpty ? phone : existing.phone,
      email: email.isNotEmpty ? email : existing.email,
      photoUrl: peer.avatarUrl.isNotEmpty ? peer.avatarUrl : existing.photoUrl,
      logoUrl: peer.logoUrl.isNotEmpty ? peer.logoUrl : existing.logoUrl,
      bannerUrl: peer.logoUrl.isNotEmpty ? peer.logoUrl : existing.bannerUrl,
      about: existing.about.isNotEmpty
          ? existing.about
          : '${peer.title.isNotEmpty ? peer.title : peer.roleLabel} at ${peer.company}. Met at ${event.name}.',
      tags: {
        ...existing.tags,
        peer.roleLabel,
        event.name,
        if (hidden) 'Pending details',
      }.toList(),
    );
    await store.update(refreshed);
    return refreshed;
  }

  final created = await store.create(
    source: 'event',
    name: peer.name,
    company: peer.company,
    title: peer.title,
    phone: phone,
    email: email,
    about:
        '${peer.title.isNotEmpty ? peer.title : peer.roleLabel} at ${peer.company}. Connected at ${event.name} (${event.dateLabel}, ${event.venue}).'
        '${hidden ? ' Personal details stay hidden until they accept.' : ''}',
    location: event.venue,
    website: '',
    note: 'Met via ${event.name}',
    tags: [
      peer.roleLabel,
      event.name,
      'Event',
      if (hidden) 'Pending details',
    ],
  );

  final withMedia = created.copyWith(
    photoUrl: peer.avatarUrl,
    logoUrl: peer.logoUrl,
    bannerUrl: peer.logoUrl,
  );
  await store.update(withMedia);
  return withMedia;
}

Future<void> openEventPeerProfile({
  required BuildContext context,
  required EventItem event,
  required String peerId,
  String? roomId,
}) async {
  final store = EventDemoStore.instance;
  await store.ensureEvent(event.id);
  final peer = store.participantById(event.id, peerId);
  if (peer == null) {
    if (!context.mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Participant profile not found')),
    );
    return;
  }

  final contact = await upsertEventContact(peer: peer, event: event);
  if (!context.mounted) return;

  final resolvedRoomId = roomId ?? store.roomWithPeer(event.id, peerId)?.id;

  await Navigator.of(context).push(
    MaterialPageRoute<void>(
      builder: (_) => ContactDetailPage(
        contactId: contact.id,
        onOpenChat: resolvedRoomId == null
            ? null
            : () {
                Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) => EventChatPage(
                      event: event,
                      roomId: resolvedRoomId,
                    ),
                  ),
                );
              },
      ),
    ),
  );
}
