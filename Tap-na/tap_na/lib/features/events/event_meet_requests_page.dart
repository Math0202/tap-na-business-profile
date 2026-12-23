import 'package:flutter/material.dart';

import '../../core/app_constants.dart';
import 'event_chat_page.dart';
import 'event_contact_bridge.dart';
import 'event_demo_store.dart';
import 'event_media_widgets.dart';
import 'event_models.dart';

class EventMeetRequestsPage extends StatefulWidget {
  const EventMeetRequestsPage({super.key, required this.event});

  final EventItem event;

  @override
  State<EventMeetRequestsPage> createState() => _EventMeetRequestsPageState();
}

class _EventMeetRequestsPageState extends State<EventMeetRequestsPage> {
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

  @override
  Widget build(BuildContext context) {
    final text = AppConstants.textColor(context);
    final store = EventDemoStore.instance;
    final q = _search.text.trim().toLowerCase();
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        backgroundColor: AppConstants.backgroundColor(context),
        appBar: AppBar(
          backgroundColor: AppConstants.backgroundColor(context),
          foregroundColor: text,
          elevation: 0,
          title: EventAppBarSearch(
            controller: _search,
            hintText: 'Search meet requests',
          ),
          bottom: TabBar(
            labelColor: text,
            unselectedLabelColor: AppConstants.textMutedColor(context),
            indicatorColor: text,
            tabs: const [
              Tab(text: 'Pending'),
              Tab(text: 'Scheduled'),
            ],
          ),
        ),
        body: ListenableBuilder(
          listenable: store,
          builder: (context, _) {
            bool matches(EventChatRoom room) {
              if (q.isEmpty) return true;
              return room.peerName.toLowerCase().contains(q) ||
                  room.peerCompany.toLowerCase().contains(q) ||
                  room.topic.toLowerCase().contains(q);
            }

            final pending =
                store.pendingRooms(widget.event.id).where(matches).toList();
            final scheduled =
                store.scheduledRooms(widget.event.id).where(matches).toList();
            return TabBarView(
              children: [
                _RoomList(
                  event: widget.event,
                  rooms: pending,
                  emptyLabel: 'No pending meet requests.',
                  showActions: true,
                ),
                _RoomList(
                  event: widget.event,
                  rooms: scheduled,
                  emptyLabel: 'No scheduled meetings yet.',
                  showActions: false,
                ),
              ],
            );
          },
        ),
      ),
    );
  }
}

class _RoomList extends StatelessWidget {
  const _RoomList({
    required this.event,
    required this.rooms,
    required this.emptyLabel,
    required this.showActions,
  });

  final EventItem event;
  final List<EventChatRoom> rooms;
  final String emptyLabel;
  final bool showActions;

  @override
  Widget build(BuildContext context) {
    final text = AppConstants.textColor(context);
    final muted = AppConstants.textSecondaryColor(context);
    final store = EventDemoStore.instance;
    if (rooms.isEmpty) {
      return Center(
        child: Text(emptyLabel, style: TextStyle(color: muted)),
      );
    }
    return ListView.separated(
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
      itemCount: rooms.length,
      separatorBuilder: (_, _) => const SizedBox(height: 8),
      itemBuilder: (context, index) {
        final room = rooms[index];
        final incoming = room.direction == ChatDirection.incoming;
        final avatar = store.avatarForPeer(
          event.id,
          room.peerId,
          peerName: room.peerName,
        );
        return Material(
          color: AppConstants.cardColor(context),
          borderRadius: BorderRadius.circular(16),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () async {
              if (room.isAccepted) {
                await openEventPeerProfile(
                  context: context,
                  event: event,
                  peerId: room.peerId,
                  roomId: room.id,
                );
              } else {
                await Navigator.of(context).push(
                  MaterialPageRoute<void>(
                    builder: (_) =>
                        EventChatPage(event: event, roomId: room.id),
                  ),
                );
              }
            },
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      EventAvatar(
                        name: room.peerName,
                        url: avatar,
                        size: 42,
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Text(
                          room.peerName,
                          style: TextStyle(
                            color: text,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      Text(
                        room.isAccepted
                            ? 'Scheduled'
                            : (incoming ? 'Incoming' : 'Outgoing'),
                        style: TextStyle(
                          color: muted,
                          fontSize: 12,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 8),
                  Text(
                    room.peerCompany,
                    style: TextStyle(color: muted, fontSize: 13),
                  ),
                  if (room.topic.isNotEmpty) ...[
                    const SizedBox(height: 4),
                    Text(
                      room.topic,
                      style: TextStyle(color: muted, fontSize: 12),
                    ),
                  ],
                  if (room.isAccepted) ...[
                    const SizedBox(height: 6),
                    Text(
                      '${room.meetTimeLabel ?? ''} · ${room.meetVenue ?? ''}',
                      style: TextStyle(
                        color: text,
                        fontSize: 12,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ],
                  if (showActions && room.isPending && incoming) ...[
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        OutlinedButton.icon(
                          onPressed: () => store.decline(room.id),
                          icon: const Icon(Icons.close, size: 16),
                          label: const Text('Decline'),
                          style: OutlinedButton.styleFrom(
                            foregroundColor: const Color(0xFFC62828),
                            side: const BorderSide(color: Color(0xFFC62828)),
                          ),
                        ),
                        const SizedBox(width: 8),
                        FilledButton.icon(
                          style: FilledButton.styleFrom(
                            backgroundColor: const Color(0xFF2E7D32),
                            foregroundColor: Colors.white,
                          ),
                          onPressed: () async {
                            await store.accept(room.id);
                            if (!context.mounted) return;
                            await openEventPeerProfile(
                              context: context,
                              event: event,
                              peerId: room.peerId,
                              roomId: room.id,
                            );
                          },
                          icon: const Icon(Icons.check, size: 16),
                          label: const Text('Accept'),
                        ),
                      ],
                    ),
                  ],
                ],
              ),
            ),
          ),
        );
      },
    );
  }
}
