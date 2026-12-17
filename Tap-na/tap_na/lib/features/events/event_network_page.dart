import 'package:flutter/material.dart';

import '../../core/app_constants.dart';
import 'event_chat_page.dart';
import 'event_demo_store.dart';
import 'event_models.dart';

class EventNetworkPage extends StatelessWidget {
  const EventNetworkPage({super.key, required this.event});

  final EventItem event;

  @override
  Widget build(BuildContext context) {
    final text = AppConstants.textColor(context);
    final muted = AppConstants.textSecondaryColor(context);
    final store = EventDemoStore.instance;
    return Scaffold(
      backgroundColor: AppConstants.backgroundColor(context),
      appBar: AppBar(
        backgroundColor: AppConstants.backgroundColor(context),
        foregroundColor: text,
        elevation: 0,
        title: const Text('My Network'),
      ),
      body: ListenableBuilder(
        listenable: store,
        builder: (context, _) {
          final chats = store.networkChats(event.id);
          final connections =
              chats.where((r) => r.isAccepted).toList(growable: false);
          final taps = store.taps(event.id);
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            children: [
              _SectionTitle(label: 'Chat rooms (${chats.length})'),
              if (chats.isEmpty)
                _EmptyLine(label: 'No chat rooms yet.', muted: muted)
              else
                ...chats.map(
                  (room) => _NetworkTile(
                    title: room.peerName,
                    subtitle:
                        '${room.peerCompany} · ${room.isPending ? 'Pending' : 'Open'}',
                    onTap: () {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => EventChatPage(
                            event: event,
                            roomId: room.id,
                          ),
                        ),
                      );
                    },
                  ),
                ),
              const SizedBox(height: 18),
              _SectionTitle(label: 'Connections (${connections.length})'),
              if (connections.isEmpty)
                _EmptyLine(label: 'No accepted connections yet.', muted: muted)
              else
                ...connections.map(
                  (room) => _NetworkTile(
                    title: room.peerName,
                    subtitle:
                        '${room.meetTimeLabel ?? 'Meet'} · ${room.meetVenue ?? room.peerCompany}',
                    onTap: () {
                      Navigator.of(context).push(
                        MaterialPageRoute<void>(
                          builder: (_) => EventChatPage(
                            event: event,
                            roomId: room.id,
                          ),
                        ),
                      );
                    },
                  ),
                ),
              const SizedBox(height: 18),
              _SectionTitle(label: 'Taps (${taps.length})'),
              if (taps.isEmpty)
                _EmptyLine(label: 'No phone taps yet.', muted: muted)
              else
                ...taps.map(
                  (tap) => _NetworkTile(
                    title: tap.name,
                    subtitle: '${tap.company} · ${tap.tappedAtLabel}',
                    onTap: null,
                  ),
                ),
            ],
          );
        },
      ),
    );
  }
}

class _SectionTitle extends StatelessWidget {
  const _SectionTitle({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8, top: 4),
      child: Text(
        label,
        style: TextStyle(
          color: AppConstants.textColor(context),
          fontWeight: FontWeight.w800,
          fontSize: 15,
        ),
      ),
    );
  }
}

class _EmptyLine extends StatelessWidget {
  const _EmptyLine({required this.label, required this.muted});

  final String label;
  final Color muted;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Text(label, style: TextStyle(color: muted, fontSize: 13)),
    );
  }
}

class _NetworkTile extends StatelessWidget {
  const _NetworkTile({
    required this.title,
    required this.subtitle,
    required this.onTap,
  });

  final String title;
  final String subtitle;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final text = AppConstants.textColor(context);
    final muted = AppConstants.textSecondaryColor(context);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: Material(
        color: AppConstants.cardColor(context),
        borderRadius: BorderRadius.circular(16),
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  title,
                  style: TextStyle(color: text, fontWeight: FontWeight.w700),
                ),
                const SizedBox(height: 4),
                Text(subtitle, style: TextStyle(color: muted, fontSize: 12)),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
