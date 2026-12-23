import 'package:flutter/material.dart';

import '../../core/app_constants.dart';
import 'event_demo_store.dart';
import 'event_media_widgets.dart';
import 'event_models.dart';

class EventChatPage extends StatefulWidget {
  const EventChatPage({
    super.key,
    required this.event,
    required this.roomId,
  });

  final EventItem event;
  final String roomId;

  @override
  State<EventChatPage> createState() => _EventChatPageState();
}

class _EventChatPageState extends State<EventChatPage> {
  final _controller = TextEditingController();
  final _store = EventDemoStore.instance;

  @override
  void initState() {
    super.initState();
    _store.ensureEvent(widget.event.id);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  Future<void> _send() async {
    await _store.sendMessage(widget.roomId, _controller.text);
    _controller.clear();
  }

  @override
  Widget build(BuildContext context) {
    final text = AppConstants.textColor(context);
    final muted = AppConstants.textSecondaryColor(context);
    return ListenableBuilder(
      listenable: _store,
      builder: (context, _) {
        final room = _store.roomById(widget.roomId);
        if (room == null || room.status == ChatStatus.declined) {
          return Scaffold(
            backgroundColor: AppConstants.backgroundColor(context),
            appBar: AppBar(
              backgroundColor: AppConstants.backgroundColor(context),
              foregroundColor: text,
              title: const Text('Chat'),
            ),
            body: Center(
              child: Text(
                'This conversation is no longer available.',
                style: TextStyle(color: muted),
              ),
            ),
          );
        }

        final canChat = room.isAccepted;
        final showAccept =
            room.isPending && room.direction == ChatDirection.incoming;
        final avatar = _store.avatarForPeer(
          widget.event.id,
          room.peerId,
          peerName: room.peerName,
        );

        return Scaffold(
          backgroundColor: AppConstants.backgroundColor(context),
          appBar: AppBar(
            backgroundColor: AppConstants.backgroundColor(context),
            foregroundColor: text,
            elevation: 0,
            title: Row(
              children: [
                EventAvatar(
                  name: room.peerName,
                  url: avatar,
                  size: 36,
                ),
                const SizedBox(width: 10),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        room.peerName,
                        style: TextStyle(
                          color: text,
                          fontWeight: FontWeight.w700,
                          fontSize: 16,
                        ),
                      ),
                      Text(
                        room.peerCompany,
                        style: TextStyle(color: muted, fontSize: 12),
                      ),
                    ],
                  ),
                ),
              ],
            ),
          ),
          body: Column(
            children: [
              if (room.isPending)
                Material(
                  color: AppConstants.cardColor(context),
                  child: Padding(
                    padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.stretch,
                      children: [
                        Text(
                          showAccept
                              ? 'They want to connect at ${widget.event.name}.'
                              : 'Waiting for ${room.peerName} to accept.',
                          style: TextStyle(color: muted, fontSize: 13),
                        ),
                        if (room.topic.isNotEmpty) ...[
                          const SizedBox(height: 4),
                          Text(
                            'Topic: ${room.topic}',
                            style: TextStyle(
                              color: text,
                              fontWeight: FontWeight.w600,
                              fontSize: 13,
                            ),
                          ),
                        ],
                        if (showAccept) ...[
                          const SizedBox(height: 12),
                          Row(
                            children: [
                              Expanded(
                                child: OutlinedButton(
                                  onPressed: () async {
                                    await _store.decline(room.id);
                                    if (context.mounted) {
                                      Navigator.of(context).pop();
                                    }
                                  },
                                  child: const Text('Decline'),
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: FilledButton(
                                  style: FilledButton.styleFrom(
                                    backgroundColor: Colors.white,
                                    foregroundColor: Colors.black,
                                  ),
                                  onPressed: () => _store.accept(room.id),
                                  child: const Text('Accept'),
                                ),
                              ),
                            ],
                          ),
                        ],
                      ],
                    ),
                  ),
                ),
              if (room.isAccepted && room.meetVenue != null)
                Padding(
                  padding: const EdgeInsets.fromLTRB(16, 10, 16, 0),
                  child: Text(
                    'Meet: ${room.meetTimeLabel ?? ''} · ${room.meetVenue}',
                    style: TextStyle(color: muted, fontSize: 12),
                  ),
                ),
              Expanded(
                child: ListView.builder(
                  padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
                  itemCount: room.messages.length,
                  itemBuilder: (context, index) {
                    final msg = room.messages[index];
                    return Align(
                      alignment: msg.fromMe
                          ? Alignment.centerRight
                          : Alignment.centerLeft,
                      child: Container(
                        margin: const EdgeInsets.only(bottom: 8),
                        padding: const EdgeInsets.symmetric(
                          horizontal: 12,
                          vertical: 10,
                        ),
                        constraints: BoxConstraints(
                          maxWidth: MediaQuery.sizeOf(context).width * 0.78,
                        ),
                        decoration: BoxDecoration(
                          color: msg.fromMe
                              ? Colors.white
                              : AppConstants.cardColor(context),
                          borderRadius: BorderRadius.circular(14),
                          border: Border.all(
                            color: AppConstants.borderColor(context),
                          ),
                        ),
                        child: Text(
                          msg.text,
                          style: TextStyle(
                            color: msg.fromMe ? Colors.black : text,
                            height: 1.35,
                          ),
                        ),
                      ),
                    );
                  },
                ),
              ),
              SafeArea(
                top: false,
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 8, 12, 12),
                  child: Row(
                    children: [
                      Expanded(
                        child: TextField(
                          controller: _controller,
                          enabled: canChat,
                          style: TextStyle(color: text),
                          decoration: InputDecoration(
                            hintText: canChat
                                ? 'Message…'
                                : 'Accept to start chatting',
                            hintStyle: TextStyle(color: muted),
                            filled: true,
                            fillColor: AppConstants.cardColor(context),
                            border: OutlineInputBorder(
                              borderRadius: BorderRadius.circular(999),
                              borderSide: BorderSide.none,
                            ),
                            contentPadding: const EdgeInsets.symmetric(
                              horizontal: 16,
                              vertical: 12,
                            ),
                          ),
                          onSubmitted: canChat ? (_) => _send() : null,
                        ),
                      ),
                      const SizedBox(width: 8),
                      IconButton.filled(
                        onPressed: canChat ? _send : null,
                        style: IconButton.styleFrom(
                          backgroundColor: Colors.white,
                          foregroundColor: Colors.black,
                        ),
                        icon: const Icon(Icons.send),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        );
      },
    );
  }
}
