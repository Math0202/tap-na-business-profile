import 'package:flutter/material.dart';

import '../../core/app_constants.dart';
import '../../core/tap_icon.dart';
import 'event_catalog_pages.dart';
import 'event_demo_store.dart';
import 'event_meet_requests_page.dart';
import 'event_models.dart';
import 'event_network_page.dart';
import 'event_participants_page.dart';

class EventDetailPage extends StatefulWidget {
  const EventDetailPage({super.key, required this.event});

  final EventItem event;

  @override
  State<EventDetailPage> createState() => _EventDetailPageState();
}

class _EventDetailPageState extends State<EventDetailPage> {
  final _store = EventDemoStore.instance;
  bool _joining = false;

  @override
  void initState() {
    super.initState();
    _store.ensureEvent(widget.event.id);
  }

  void _openFeature(EventFeature feature) {
    final event = _store.eventById(widget.event.id) ?? widget.event;
    final Widget? page = switch (feature.id) {
      'participants' => EventParticipantsPage(event: event),
      'meet-requests' => EventMeetRequestsPage(event: event),
      'my-network' => EventNetworkPage(event: event),
      'products-services' => EventProductsPage(event: event),
      'matchmaking' => EventMatchmakingPage(event: event),
      'programme' => EventProgrammePage(event: event),
      'floor-map' => EventFloorMapPage(event: event),
      'tap-network' => EventTapNetworkPage(event: event),
      _ => null,
    };
    if (page == null) return;
    Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));
  }

  Future<void> _join() async {
    setState(() => _joining = true);
    try {
      await _store.join(widget.event.id);
    } catch (err) {
      if (!mounted) return;
      ScaffoldMessenger.of(
        context,
      ).showSnackBar(SnackBar(content: Text(err.toString())));
    } finally {
      if (mounted) setState(() => _joining = false);
    }
  }

  @override
  Widget build(BuildContext context) {
    final text = AppConstants.textColor(context);
    final muted = AppConstants.textSecondaryColor(context);
    return Scaffold(
      backgroundColor: AppConstants.backgroundColor(context),
      body: ListenableBuilder(
        listenable: _store,
        builder: (context, _) {
          final event = _store.eventById(widget.event.id) ?? widget.event;
          return CustomScrollView(
            slivers: [
              SliverAppBar(
                pinned: true,
                expandedHeight: 220,
                backgroundColor: AppConstants.backgroundColor(context),
                foregroundColor: text,
                flexibleSpace: FlexibleSpaceBar(
                  background: Stack(
                    fit: StackFit.expand,
                    children: [
                      Image.network(
                        event.imageUrl,
                        fit: BoxFit.cover,
                        errorBuilder: (_, _, _) => ColoredBox(
                          color: AppConstants.elevatedColor(context),
                        ),
                      ),
                      const DecoratedBox(
                        decoration: BoxDecoration(
                          gradient: LinearGradient(
                            begin: Alignment.topCenter,
                            end: Alignment.bottomCenter,
                            colors: [Color(0x33000000), Color(0x99000000)],
                          ),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
              SliverToBoxAdapter(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(20, 16, 20, 32),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        event.name,
                        style: TextStyle(
                          color: text,
                          fontSize: 24,
                          fontWeight: FontWeight.w800,
                          height: 1.2,
                        ),
                      ),
                      const SizedBox(height: 8),
                      Text(
                        '${event.dateLabel} · ${event.venue}',
                        style: TextStyle(
                          color: muted,
                          fontSize: 14,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(height: 10),
                      Text(
                        event.blurb,
                        style: TextStyle(
                          color: muted,
                          fontSize: 14,
                          height: 1.4,
                        ),
                      ),
                      const SizedBox(height: 16),
                      if (!event.joined)
                        SizedBox(
                          width: double.infinity,
                          child: FilledButton(
                            onPressed: _joining ? null : _join,
                            child: Text(
                              _joining ? 'Joining…' : 'Join this event',
                            ),
                          ),
                        )
                      else
                        Text(
                          'You are registered${event.myRole.isEmpty ? '' : ' as ${event.myRole}'}.',
                          style: TextStyle(
                            color: text,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      const SizedBox(height: 28),
                      Text(
                        'Explore',
                        style: TextStyle(
                          color: text,
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 12),
                      GridView.builder(
                        shrinkWrap: true,
                        physics: const NeverScrollableScrollPhysics(),
                        itemCount: eventFeatures.length,
                        gridDelegate:
                            const SliverGridDelegateWithFixedCrossAxisCount(
                              crossAxisCount: 2,
                              mainAxisSpacing: 12,
                              crossAxisSpacing: 12,
                              childAspectRatio: 1.15,
                            ),
                        itemBuilder: (context, index) {
                          final feature = eventFeatures[index];
                          final count = _store.countFor(event.id, feature.id);
                          return _FeatureTile(
                            feature: feature,
                            count: count,
                            onTap: () => _openFeature(feature),
                          );
                        },
                      ),
                    ],
                  ),
                ),
              ),
            ],
          );
        },
      ),
    );
  }
}

class _FeatureTile extends StatelessWidget {
  const _FeatureTile({
    required this.feature,
    required this.count,
    required this.onTap,
  });

  final EventFeature feature;
  final int count;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final text = AppConstants.textColor(context);
    final muted = AppConstants.textSecondaryColor(context);
    return Material(
      color: AppConstants.cardColor(context),
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(14, 14, 14, 12),
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Row(
                children: [
                  TapIcon(feature.icon, size: 24, color: text),
                  const Spacer(),
                  Container(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 8,
                      vertical: 3,
                    ),
                    decoration: BoxDecoration(
                      color: AppConstants.elevatedColor(context),
                      borderRadius: BorderRadius.circular(999),
                    ),
                    child: Text(
                      '$count',
                      style: TextStyle(
                        color: text,
                        fontSize: 12,
                        fontWeight: FontWeight.w800,
                      ),
                    ),
                  ),
                ],
              ),
              const Spacer(),
              Text(
                feature.title,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: text,
                  fontSize: 14,
                  fontWeight: FontWeight.w700,
                  height: 1.2,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                feature.description,
                maxLines: 2,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(color: muted, fontSize: 11, height: 1.25),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
