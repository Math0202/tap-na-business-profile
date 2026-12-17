import 'package:flutter/material.dart';

import '../../core/app_constants.dart';
import 'event_chat_page.dart';
import 'event_demo_store.dart';
import 'event_models.dart';

class EventParticipantsPage extends StatefulWidget {
  const EventParticipantsPage({super.key, required this.event});

  final EventItem event;

  @override
  State<EventParticipantsPage> createState() => _EventParticipantsPageState();
}

class _EventParticipantsPageState extends State<EventParticipantsPage> {
  ParticipantRole? _filter;
  final _store = EventDemoStore.instance;

  List<EventParticipant> get _filtered {
    final all = _store.participants(widget.event.id);
    if (_filter == null) return all;
    return all.where((p) => p.role == _filter).toList(growable: false);
  }

  Future<void> _connect(EventParticipant peer) async {
    final existing = _store.roomWithPeer(widget.event.id, peer.id);
    if (existing != null) {
      if (!mounted) return;
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => EventChatPage(
            event: widget.event,
            roomId: existing.id,
          ),
        ),
      );
      return;
    }

    final topicController = TextEditingController();
    final topic = await showModalBottomSheet<String>(
      context: context,
      useRootNavigator: true,
      isScrollControlled: true,
      backgroundColor: AppConstants.backgroundColor(context),
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (context) {
        final text = AppConstants.textColor(context);
        final muted = AppConstants.textSecondaryColor(context);
        final bottom = MediaQuery.viewInsetsOf(context).bottom;
        return Padding(
          padding: EdgeInsets.fromLTRB(20, 16, 20, 20 + bottom),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              Text(
                'Connect with ${peer.name}',
                style: TextStyle(
                  color: text,
                  fontSize: 18,
                  fontWeight: FontWeight.w800,
                ),
              ),
              const SizedBox(height: 6),
              Text(
                'Optional: what do you want to talk about?',
                style: TextStyle(color: muted, fontSize: 13),
              ),
              const SizedBox(height: 14),
              TextField(
                controller: topicController,
                autofocus: true,
                style: TextStyle(color: text),
                decoration: InputDecoration(
                  hintText: 'e.g. Partnership, product demo…',
                  hintStyle: TextStyle(color: muted),
                  filled: true,
                  fillColor: AppConstants.cardColor(context),
                  border: OutlineInputBorder(
                    borderRadius: BorderRadius.circular(14),
                    borderSide: BorderSide.none,
                  ),
                ),
              ),
              const SizedBox(height: 16),
              FilledButton(
                style: FilledButton.styleFrom(
                  backgroundColor: Colors.white,
                  foregroundColor: Colors.black,
                  minimumSize: const Size.fromHeight(48),
                  shape: const StadiumBorder(),
                ),
                onPressed: () =>
                    Navigator.pop(context, topicController.text.trim()),
                child: const Text('Send request'),
              ),
            ],
          ),
        );
      },
    );
    topicController.dispose();
    if (topic == null || !mounted) return;

    final room = _store.connect(
      event: widget.event,
      peer: peer,
      topic: topic,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(content: Text('Request sent — pending acceptance')),
    );
    await Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => EventChatPage(event: widget.event, roomId: room.id),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final text = AppConstants.textColor(context);
    final muted = AppConstants.textSecondaryColor(context);
    return Scaffold(
      backgroundColor: AppConstants.backgroundColor(context),
      appBar: AppBar(
        backgroundColor: AppConstants.backgroundColor(context),
        foregroundColor: text,
        elevation: 0,
        title: const Text('Participants'),
      ),
      body: ListenableBuilder(
        listenable: _store,
        builder: (context, _) {
          final people = _filtered;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SingleChildScrollView(
                scrollDirection: Axis.horizontal,
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 8),
                child: Row(
                  children: [
                    _FilterChip(
                      label: 'All',
                      selected: _filter == null,
                      onTap: () => setState(() => _filter = null),
                    ),
                    _FilterChip(
                      label: 'Sponsors',
                      selected: _filter == ParticipantRole.sponsor,
                      onTap: () =>
                          setState(() => _filter = ParticipantRole.sponsor),
                    ),
                    _FilterChip(
                      label: 'Partners',
                      selected: _filter == ParticipantRole.partner,
                      onTap: () =>
                          setState(() => _filter = ParticipantRole.partner),
                    ),
                    _FilterChip(
                      label: 'Exhibitors',
                      selected: _filter == ParticipantRole.exhibitor,
                      onTap: () =>
                          setState(() => _filter = ParticipantRole.exhibitor),
                    ),
                    _FilterChip(
                      label: 'Delegates',
                      selected: _filter == ParticipantRole.delegate,
                      onTap: () =>
                          setState(() => _filter = ParticipantRole.delegate),
                    ),
                  ],
                ),
              ),
              Expanded(
                child: people.isEmpty
                    ? Center(
                        child: Text(
                          'No participants in this category.',
                          style: TextStyle(color: muted),
                        ),
                      )
                    : ListView.separated(
                        padding: const EdgeInsets.fromLTRB(16, 4, 16, 24),
                        itemCount: people.length,
                        separatorBuilder: (_, _) => const SizedBox(height: 8),
                        itemBuilder: (context, index) {
                          final peer = people[index];
                          final room =
                              _store.roomWithPeer(widget.event.id, peer.id);
                          return Material(
                            color: AppConstants.cardColor(context),
                            borderRadius: BorderRadius.circular(16),
                            child: Padding(
                              padding: const EdgeInsets.fromLTRB(
                                14,
                                12,
                                10,
                                12,
                              ),
                              child: Row(
                                children: [
                                  CircleAvatar(
                                    backgroundColor:
                                        AppConstants.elevatedColor(context),
                                    child: Text(
                                      peer.name.isEmpty
                                          ? '?'
                                          : peer.name[0].toUpperCase(),
                                      style: TextStyle(
                                        color: text,
                                        fontWeight: FontWeight.w700,
                                      ),
                                    ),
                                  ),
                                  const SizedBox(width: 12),
                                  Expanded(
                                    child: Column(
                                      crossAxisAlignment:
                                          CrossAxisAlignment.start,
                                      children: [
                                        Text(
                                          peer.name,
                                          style: TextStyle(
                                            color: text,
                                            fontWeight: FontWeight.w700,
                                          ),
                                        ),
                                        const SizedBox(height: 2),
                                        Text(
                                          [
                                            peer.company,
                                            if (peer.title.isNotEmpty)
                                              peer.title,
                                          ].join(' · '),
                                          style: TextStyle(
                                            color: muted,
                                            fontSize: 12,
                                          ),
                                        ),
                                        const SizedBox(height: 6),
                                        Container(
                                          padding: const EdgeInsets.symmetric(
                                            horizontal: 8,
                                            vertical: 3,
                                          ),
                                          decoration: BoxDecoration(
                                            borderRadius:
                                                BorderRadius.circular(999),
                                            border: Border.all(
                                              color: AppConstants.borderColor(
                                                context,
                                              ),
                                            ),
                                          ),
                                          child: Text(
                                            peer.roleLabel,
                                            style: TextStyle(
                                              color: muted,
                                              fontSize: 11,
                                              fontWeight: FontWeight.w600,
                                            ),
                                          ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  TextButton(
                                    onPressed: () => _connect(peer),
                                    child: Text(
                                      room == null
                                          ? 'Connect'
                                          : room.isPending
                                              ? 'Pending'
                                              : 'Chat',
                                    ),
                                  ),
                                ],
                              ),
                            ),
                          );
                        },
                      ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _FilterChip extends StatelessWidget {
  const _FilterChip({
    required this.label,
    required this.selected,
    required this.onTap,
  });

  final String label;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = AppConstants.textColor(context);
    return Padding(
      padding: const EdgeInsets.only(right: 8),
      child: ChoiceChip(
        label: Text(label),
        selected: selected,
        onSelected: (_) => onTap(),
        labelStyle: TextStyle(
          color: selected ? Colors.black : text,
          fontWeight: FontWeight.w600,
          fontSize: 12,
        ),
        selectedColor: Colors.white,
        backgroundColor: AppConstants.cardColor(context),
        side: BorderSide(color: AppConstants.borderColor(context)),
      ),
    );
  }
}
