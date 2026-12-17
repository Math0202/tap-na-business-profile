import 'package:flutter/material.dart';

import '../../core/app_constants.dart';
import 'event_chat_page.dart';
import 'event_demo_store.dart';
import 'event_models.dart';

class EventMeetRequestsPage extends StatelessWidget {
  const EventMeetRequestsPage({super.key, required this.event});

  final EventItem event;

  @override
  Widget build(BuildContext context) {
    final text = AppConstants.textColor(context);
    final store = EventDemoStore.instance;
    return DefaultTabController(
      length: 2,
      child: Scaffold(
        backgroundColor: AppConstants.backgroundColor(context),
        appBar: AppBar(
          backgroundColor: AppConstants.backgroundColor(context),
          foregroundColor: text,
          elevation: 0,
          title: const Text('Meet requests'),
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
            final pending = store.pendingRooms(event.id);
            final scheduled = store.scheduledRooms(event.id);
            return TabBarView(
              children: [
                _RoomList(
                  event: event,
                  rooms: pending,
                  emptyLabel: 'No pending meet requests.',
                  showActions: true,
                ),
                _RoomList(
                  event: event,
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
        return Material(
          color: AppConstants.cardColor(context),
          borderRadius: BorderRadius.circular(16),
          child: InkWell(
            borderRadius: BorderRadius.circular(16),
            onTap: () {
              Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) =>
                      EventChatPage(event: event, roomId: room.id),
                ),
              );
            },
            child: Padding(
              padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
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
                  const SizedBox(height: 4),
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
                  if (showActions &&
                      room.isPending &&
                      incoming) ...[
                    const SizedBox(height: 10),
                    Row(
                      children: [
                        OutlinedButton(
                          onPressed: () => store.decline(room.id),
                          child: const Text('Decline'),
                        ),
                        const SizedBox(width: 8),
                        FilledButton(
                          style: FilledButton.styleFrom(
                            backgroundColor: Colors.white,
                            foregroundColor: Colors.black,
                          ),
                          onPressed: () => store.accept(room.id),
                          child: const Text('Accept'),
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
