import 'package:flutter/material.dart';

import '../../core/app_constants.dart';
import '../contacts/contact_detail_page.dart';
import 'event_contact_bridge.dart';
import 'event_models.dart';
import 'events_api.dart';

class BadgeOpenPage extends StatefulWidget {
  const BadgeOpenPage({super.key, required this.slug});

  final String slug;

  @override
  State<BadgeOpenPage> createState() => _BadgeOpenPageState();
}

class _BadgeOpenPageState extends State<BadgeOpenPage> {
  final _api = EventsApi();
  String? _error;
  String? _notice;
  EventParticipant? _card;
  EventItem? _event;
  bool _loading = true;

  @override
  void initState() {
    super.initState();
    _open();
  }

  Future<void> _open() async {
    try {
      final data = await _api.badge(widget.slug);
      EventParticipant? card;
      EventItem? event;
      if (data['card'] is Map) {
        card = EventParticipant.fromJson(
          Map<String, dynamic>.from(data['card'] as Map),
        );
      }
      if (data['event'] is Map) {
        event = EventItem.fromJson(
          Map<String, dynamic>.from(data['event'] as Map),
        );
      }
      try {
        final scan = await _api.scanBadge(widget.slug);
        card = scan.card;
        event = scan.event ?? event;
        if (event != null) {
          await upsertEventContact(peer: card, event: event);
        }
        _notice = card.personalHidden == true
            ? 'Added to Leads. Personal details stay hidden until they accept.'
            : 'Added to Leads.';
      } catch (err) {
        _notice = err.toString();
      }
      if (!mounted) return;
      setState(() {
        _card = card;
        _event = event;
        _loading = false;
      });
    } catch (err) {
      if (!mounted) return;
      setState(() {
        _error = err.toString();
        _loading = false;
      });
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
        title: const Text('Event badge'),
      ),
      body: _loading
          ? const Center(child: CircularProgressIndicator())
          : Padding(
              padding: const EdgeInsets.all(20),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  if (_error != null)
                    Text(_error!, style: TextStyle(color: muted)),
                  if (_card != null) ...[
                    Text(
                      _card!.name,
                      style: TextStyle(
                        color: text,
                        fontSize: 24,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                    const SizedBox(height: 6),
                    Text(
                      '${_card!.title} · ${_card!.company}',
                      style: TextStyle(color: muted),
                    ),
                    if (_event != null) ...[
                      const SizedBox(height: 6),
                      Text(_event!.name, style: TextStyle(color: muted)),
                    ],
                    const SizedBox(height: 12),
                    Text(
                      _card!.personalHidden
                          ? 'Phone and email stay hidden until this person accepts.'
                          : '${_card!.phone}  ${_card!.email}',
                      style: TextStyle(color: muted),
                    ),
                    if (_notice != null) ...[
                      const SizedBox(height: 12),
                      Text(_notice!, style: TextStyle(color: text)),
                    ],
                    const SizedBox(height: 20),
                    SizedBox(
                      width: double.infinity,
                      child: FilledButton(
                        onPressed: () async {
                          if (_card == null || _event == null) return;
                          final contact = await upsertEventContact(
                            peer: _card!,
                            event: _event!,
                          );
                          if (!context.mounted) return;
                          await Navigator.of(context).push(
                            MaterialPageRoute<void>(
                              builder: (_) =>
                                  ContactDetailPage(contactId: contact.id),
                            ),
                          );
                        },
                        child: const Text('Open lead'),
                      ),
                    ),
                  ],
                ],
              ),
            ),
    );
  }
}
