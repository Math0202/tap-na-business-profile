import 'dart:async';

import 'package:flutter/material.dart';

import '../../core/app_constants.dart';
import 'contact_media.dart';
import 'contacts_api.dart';
import 'saved_contact.dart';

class LeadChatPage extends StatefulWidget {
  const LeadChatPage({
    super.key,
    required this.contact,
    required this.room,
  });

  final SavedContact contact;
  final LeadChatRoom room;

  @override
  State<LeadChatPage> createState() => _LeadChatPageState();
}

class _LeadChatPageState extends State<LeadChatPage> {
  final _controller = TextEditingController();
  final _scroll = ScrollController();
  final _api = ContactsApi();
  late LeadChatRoom _room;
  Timer? _poll;
  bool _sending = false;
  bool _refreshing = false;

  @override
  void initState() {
    super.initState();
    _room = widget.room;
    _poll = Timer.periodic(const Duration(seconds: 3), (_) => _refresh());
    WidgetsBinding.instance.addPostFrameCallback((_) => _jumpToEnd());
  }

  @override
  void dispose() {
    _poll?.cancel();
    _controller.dispose();
    _scroll.dispose();
    super.dispose();
  }

  Future<void> _refresh() async {
    if (_refreshing || _sending) return;
    _refreshing = true;
    try {
      final next = await _api.fetchLeadChat(_room.id);
      if (!mounted) return;
      final grew = next.messages.length != _room.messages.length;
      setState(() => _room = next);
      if (grew) _jumpToEnd();
    } catch (_) {
      /* keep the current thread if a refresh fails */
    } finally {
      _refreshing = false;
    }
  }

  Future<void> _send() async {
    final text = _controller.text.trim();
    if (text.isEmpty || _sending) return;
    setState(() => _sending = true);
    try {
      final notice = await _api.sendLeadMessage(_room.id, text);
      _controller.clear();
      final next = await _api.fetchLeadChat(_room.id);
      if (!mounted) return;
      setState(() => _room = next);
      _jumpToEnd();
      if (notice.channel.isNotEmpty) {
        ScaffoldMessenger.of(context).showSnackBar(
          SnackBar(content: Text(notice.confirmation)),
        );
      }
    } on ContactsApiException catch (err) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        SnackBar(content: Text(err.message)),
      );
    } finally {
      if (mounted) setState(() => _sending = false);
    }
  }

  void _jumpToEnd() {
    if (!_scroll.hasClients) return;
    _scroll.animateTo(
      _scroll.position.maxScrollExtent,
      duration: const Duration(milliseconds: 220),
      curve: Curves.easeOut,
    );
  }

  @override
  Widget build(BuildContext context) {
    final text = AppConstants.textColor(context);
    final muted = AppConstants.textSecondaryColor(context);
    final name = _room.peerName.trim().isNotEmpty
        ? _room.peerName.trim()
        : widget.contact.displayName;
    final company = _room.peerCompany.trim().isNotEmpty
        ? _room.peerCompany.trim()
        : widget.contact.company.trim();

    return Scaffold(
      backgroundColor: AppConstants.backgroundColor(context),
      appBar: AppBar(
        backgroundColor: AppConstants.backgroundColor(context),
        foregroundColor: text,
        elevation: 0,
        title: Row(
          children: [
            ContactCircleAvatar(contact: widget.contact, size: 36),
            const SizedBox(width: 10),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    name,
                    style: TextStyle(
                      color: text,
                      fontWeight: FontWeight.w700,
                      fontSize: 16,
                    ),
                  ),
                  if (company.isNotEmpty)
                    Text(
                      company,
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
          Expanded(
            child: _room.messages.isEmpty
                ? Center(
                    child: Text(
                      'Send a message to start the conversation.',
                      style: TextStyle(color: muted),
                    ),
                  )
                : ListView.builder(
                    controller: _scroll,
                    padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
                    itemCount: _room.messages.length,
                    itemBuilder: (context, index) {
                      final msg = _room.messages[index];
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
                      enabled: !_sending,
                      style: TextStyle(color: text),
                      textInputAction: TextInputAction.send,
                      decoration: InputDecoration(
                        hintText: 'Message…',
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
                      onSubmitted: (_) => _send(),
                    ),
                  ),
                  const SizedBox(width: 8),
                  IconButton.filled(
                    onPressed: _sending ? null : _send,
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
  }
}
