import 'package:flutter/material.dart';

import '../../core/app_constants.dart';
import '../contacts/export_contacts_sheet.dart';
import 'event_chat_page.dart';
import 'event_contact_bridge.dart';
import 'event_demo_store.dart';
import 'event_media_widgets.dart';
import 'event_models.dart';

class EventNetworkPage extends StatefulWidget {
  const EventNetworkPage({super.key, required this.event});

  final EventItem event;

  @override
  State<EventNetworkPage> createState() => _EventNetworkPageState();
}

class _EventNetworkPageState extends State<EventNetworkPage> {
  final _search = TextEditingController();

  @override
  void initState() {
    super.initState();
    _search.addListener(() => setState(() {}));
    EventDemoStore.instance.ensureEvent(widget.event.id);
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  bool _matches(String query, List<String> fields) {
    if (query.isEmpty) return true;
    return fields.any((f) => f.toLowerCase().contains(query));
  }

  Future<void> _export(BuildContext context) async {
    final store = EventDemoStore.instance;
    final connections =
        store.scheduledRooms(widget.event.id).map((room) {
      final peer = store.participantById(widget.event.id, room.peerId);
      return ExportablePerson(
        name: room.peerName,
        company: room.peerCompany,
        title: peer?.title ?? '',
        email: '',
        phone: '',
        note: room.topic,
      );
    }).toList();
    final taps = store.taps(widget.event.id).map((tap) {
      return ExportablePerson(
        name: tap.name,
        company: tap.company,
        title: '',
        email: '',
        phone: '',
        note: 'Tapped ${tap.tappedAtLabel}',
      );
    });
    final people = [...connections, ...taps];
    await showExportContactsSheet(
      context: context,
      people: people,
      fileStem: 'my-network-${widget.event.id}',
    );
  }

  @override
  Widget build(BuildContext context) {
    final text = AppConstants.textColor(context);
    final muted = AppConstants.textSecondaryColor(context);
    final store = EventDemoStore.instance;
    final q = _search.text.trim().toLowerCase();

    return Scaffold(
      backgroundColor: AppConstants.backgroundColor(context),
      appBar: AppBar(
        backgroundColor: AppConstants.backgroundColor(context),
        foregroundColor: text,
        elevation: 0,
        title: EventAppBarSearch(
          controller: _search,
          hintText: 'Search network',
        ),
        actions: [
          IconButton(
            tooltip: 'Export',
            onPressed: () => _export(context),
            icon: const Icon(Icons.ios_share_outlined),
          ),
        ],
      ),
      body: ListenableBuilder(
        listenable: store,
        builder: (context, _) {
          final chats = store
              .networkChats(widget.event.id)
              .where(
                (r) => _matches(q, [r.peerName, r.peerCompany, r.topic]),
              )
              .toList(growable: false);
          final connections = chats
              .where((r) => r.isAccepted)
              .toList(growable: false);
          final taps = store
              .taps(widget.event.id)
              .where((t) => _matches(q, [t.name, t.company]))
              .toList(growable: false);
          return ListView(
            padding: const EdgeInsets.fromLTRB(16, 8, 16, 24),
            children: [
              _SectionTitle(label: 'Chat rooms (${chats.length})'),
              if (chats.isEmpty)
                _EmptyLine(label: 'No chat rooms yet.', muted: muted)
              else
                ...chats.map((room) {
                  final avatar = store.avatarForPeer(
                    widget.event.id,
                    room.peerId,
                    peerName: room.peerName,
                  );
                  return _NetworkTile(
                    title: room.peerName,
                    subtitle:
                        '${room.peerCompany} · ${room.isPending ? 'Pending' : 'Open'}',
                    avatarUrl: avatar,
                    onTap: () async {
                      if (room.isAccepted) {
                        await openEventPeerProfile(
                          context: context,
                          event: widget.event,
                          peerId: room.peerId,
                          roomId: room.id,
                        );
                      } else {
                        await Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => EventChatPage(
                              event: widget.event,
                              roomId: room.id,
                            ),
                          ),
                        );
                      }
                    },
                  );
                }),
              const SizedBox(height: 18),
              _SectionTitle(label: 'Connections (${connections.length})'),
              if (connections.isEmpty)
                _EmptyLine(label: 'No accepted connections yet.', muted: muted)
              else
                ...connections.map((room) {
                  final avatar = store.avatarForPeer(
                    widget.event.id,
                    room.peerId,
                    peerName: room.peerName,
                  );
                  return _NetworkTile(
                    title: room.peerName,
                    subtitle:
                        '${room.meetTimeLabel ?? 'Meet'} · ${room.meetVenue ?? room.peerCompany}',
                    avatarUrl: avatar,
                    onTap: () => openEventPeerProfile(
                      context: context,
                      event: widget.event,
                      peerId: room.peerId,
                      roomId: room.id,
                    ),
                  );
                }),
              const SizedBox(height: 18),
              _SectionTitle(label: 'Taps (${taps.length})'),
              if (taps.isEmpty)
                _EmptyLine(label: 'No phone taps yet.', muted: muted)
              else
                ...taps.map(
                  (tap) => _NetworkTile(
                    title: tap.name,
                    subtitle: '${tap.company} · ${tap.tappedAtLabel}',
                    avatarUrl: tap.avatarUrl,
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
    this.avatarUrl,
  });

  final String title;
  final String subtitle;
  final VoidCallback? onTap;
  final String? avatarUrl;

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
            child: Row(
              children: [
                EventAvatar(name: title, url: avatarUrl),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: TextStyle(
                          color: text,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        subtitle,
                        style: TextStyle(color: muted, fontSize: 12),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
