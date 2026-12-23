import 'package:flutter/material.dart';
import 'package:flutter_lucide_animated/flutter_lucide_animated.dart' as lucide;

import '../../core/app_constants.dart';
import '../../core/tap_icon.dart';
import 'event_demo_store.dart';
import 'event_detail_page.dart';
import 'event_models.dart';

class EventsPage extends StatefulWidget {
  const EventsPage({super.key});

  @override
  State<EventsPage> createState() => _EventsPageState();
}

class _EventsPageState extends State<EventsPage> {
  final _store = EventDemoStore.instance;

  @override
  void initState() {
    super.initState();
    _store.refreshList();
  }

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final navClearance = 120 + bottomInset;
    return Scaffold(
      backgroundColor: AppConstants.backgroundColor(context),
      extendBody: true,
      body: SafeArea(
        bottom: false,
        child: ListenableBuilder(
          listenable: _store,
          builder: (context, _) {
            if (_store.loadingList && _store.events.isEmpty) {
              return const Center(child: CircularProgressIndicator());
            }
            if (_store.events.isEmpty) {
              return Center(
                child: Padding(
                  padding: const EdgeInsets.all(32),
                  child: Text(
                    _store.lastError ?? 'No events yet.',
                    textAlign: TextAlign.center,
                    style: TextStyle(
                      color: AppConstants.textSecondaryColor(context),
                    ),
                  ),
                ),
              );
            }
            return RefreshIndicator(
              onRefresh: _store.refreshList,
              child: ListView.separated(
                padding: EdgeInsets.fromLTRB(20, 8, 20, navClearance),
                itemCount: _store.events.length,
                separatorBuilder: (_, _) => const SizedBox(height: 8),
                itemBuilder: (context, index) {
                  return _EventTile(event: _store.events[index]);
                },
              ),
            );
          },
        ),
      ),
    );
  }
}

class _EventTile extends StatelessWidget {
  const _EventTile({required this.event});

  final EventItem event;

  @override
  Widget build(BuildContext context) {
    final text = AppConstants.textColor(context);
    final muted = AppConstants.textSecondaryColor(context);
    return Material(
      color: AppConstants.cardColor(context),
      borderRadius: BorderRadius.circular(16),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () {
          Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => EventDetailPage(event: event),
            ),
          );
        },
        child: IntrinsicHeight(
          child: Row(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            children: [
              SizedBox(
                width: 96,
                child: Image.network(
                  event.imageUrl,
                  fit: BoxFit.cover,
                  errorBuilder: (_, _, _) => ColoredBox(
                    color: AppConstants.elevatedColor(context),
                    child: Icon(Icons.event, color: muted),
                  ),
                ),
              ),
              Expanded(
                child: Padding(
                  padding: const EdgeInsets.fromLTRB(12, 12, 8, 12),
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        event.name,
                        style: TextStyle(
                          color: text,
                          fontSize: 15,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      const SizedBox(height: 4),
                      Text(
                        '${event.dateLabel} · ${event.venue}',
                        style: TextStyle(
                          color: muted,
                          fontSize: 12,
                          fontWeight: FontWeight.w500,
                        ),
                      ),
                      const SizedBox(height: 6),
                      Text(
                        event.blurb,
                        maxLines: 2,
                        overflow: TextOverflow.ellipsis,
                        style:
                            TextStyle(color: muted, fontSize: 12, height: 1.3),
                      ),
                      if (event.joined) ...[
                        const SizedBox(height: 6),
                        Text(
                          'Joined${event.myRole.isEmpty ? '' : ' · ${event.myRole}'}',
                          style: TextStyle(
                            color: text,
                            fontSize: 11,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
              ),
              Padding(
                padding: const EdgeInsets.only(right: 8),
                child: Center(
                  child: TapIcon(lucide.chevron_right, color: muted, size: 20),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
