import 'package:flutter/material.dart';

import '../../core/app_constants.dart';
import 'event_chat_page.dart';
import 'event_contact_bridge.dart';
import 'event_demo_store.dart';
import 'event_media_widgets.dart';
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
  final _search = TextEditingController();

  @override
  void initState() {
    super.initState();
    _search.addListener(() => setState(() {}));
    _store.ensureEvent(widget.event.id);
  }

  @override
  void dispose() {
    _search.dispose();
    super.dispose();
  }

  List<EventParticipant> get _filtered {
    final q = _search.text.trim().toLowerCase();
    var all = _store.participants(widget.event.id);
    if (_filter != null) {
      all = all.where((p) => p.role == _filter).toList(growable: false);
    }
    if (q.isEmpty) return all;
    return all
        .where((p) {
          return p.name.toLowerCase().contains(q) ||
              p.company.toLowerCase().contains(q) ||
              p.title.toLowerCase().contains(q) ||
              p.roleLabel.toLowerCase().contains(q);
        })
        .toList(growable: false);
  }

  Future<void> _onAction(EventParticipant peer) async {
    final existing = _store.roomWithPeer(widget.event.id, peer.id);
    if (existing != null && existing.isAccepted) {
      await openEventPeerProfile(
        context: context,
        event: widget.event,
        peerId: peer.id,
        roomId: existing.id,
      );
      return;
    }
    if (existing != null && existing.isPending) {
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

    try {
      final room = await _store.connect(
        event: widget.event,
        peer: peer,
        topic: topic,
      );
      if (!mounted || room == null) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(content: Text('Request sent — pending acceptance')),
      );
      await Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => EventChatPage(event: widget.event, roomId: room.id),
        ),
      );
    } catch (err) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(err.toString())),
      );
    }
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
        title: EventAppBarSearch(
          controller: _search,
          hintText: 'Search participants',
        ),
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
                      label: 'Speakers',
                      selected: _filter == ParticipantRole.speaker,
                      onTap: () =>
                          setState(() => _filter = ParticipantRole.speaker),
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
                          'No participants match.',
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
                                  Stack(
                                    clipBehavior: Clip.none,
                                    children: [
                                      EventAvatar(
                                        name: peer.name,
                                        url: peer.avatarUrl,
                                      ),
                                      Positioned(
                                        right: -4,
                                        bottom: -2,
                                        child: EventLogoMark(
                                          company: peer.company,
                                          url: peer.logoUrl,
                                          size: 20,
                                        ),
                                      ),
                                    ],
                                  ),
                                  const SizedBox(width: 14),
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
                                  _ConnectStateButton(
                                    room: room,
                                    onPressed: () => _onAction(peer),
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

class _ConnectStateButton extends StatelessWidget {
  const _ConnectStateButton({
    required this.room,
    required this.onPressed,
  });

  final EventChatRoom? room;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    late final Color bg;
    late final Color fg;
    late final IconData icon;
    late final String label;

    if (room == null) {
      bg = Colors.white;
      fg = Colors.black;
      icon = Icons.person_add_alt_1;
      label = 'Connect';
    } else if (room!.isPending) {
      bg = const Color(0xFFFFB300);
      fg = const Color(0xFF3E2723);
      icon = Icons.hourglass_top_rounded;
      label = 'Pending';
    } else {
      bg = const Color(0xFF2E7D32);
      fg = Colors.white;
      icon = Icons.chat_bubble_outline;
      label = 'Chat';
    }

    return TextButton.icon(
      onPressed: onPressed,
      style: TextButton.styleFrom(
        backgroundColor: bg,
        foregroundColor: fg,
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
        shape: const StadiumBorder(),
        textStyle: const TextStyle(fontWeight: FontWeight.w700, fontSize: 12),
      ),
      icon: Icon(icon, size: 16),
      label: Text(label),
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
