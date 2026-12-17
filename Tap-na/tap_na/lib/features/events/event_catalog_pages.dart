import 'package:flutter/material.dart';

import '../../core/app_constants.dart';
import 'event_demo_store.dart';
import 'event_models.dart';

class EventProductsPage extends StatelessWidget {
  const EventProductsPage({super.key, required this.event});

  final EventItem event;

  @override
  Widget build(BuildContext context) {
    final items = EventDemoStore.instance.products(event.id);
    return _CatalogScaffold(
      title: 'Products & services',
      emptyLabel: 'No products listed yet.',
      itemCount: items.length,
      itemBuilder: (context, index) {
        final item = items[index];
        return _SimpleTile(
          title: item.name,
          subtitle: '${item.company} · ${item.category}',
        );
      },
    );
  }
}

class EventMatchmakingPage extends StatelessWidget {
  const EventMatchmakingPage({super.key, required this.event});

  final EventItem event;

  @override
  Widget build(BuildContext context) {
    final items = EventDemoStore.instance.leads(event.id);
    return _CatalogScaffold(
      title: 'Matchmaking',
      emptyLabel: 'No matches yet.',
      itemCount: items.length,
      itemBuilder: (context, index) {
        final item = items[index];
        return _SimpleTile(
          title: item.name,
          subtitle: '${item.company}\n${item.reason}',
          trailing: item.scoreLabel,
        );
      },
    );
  }
}

class EventProgrammePage extends StatelessWidget {
  const EventProgrammePage({super.key, required this.event});

  final EventItem event;

  @override
  Widget build(BuildContext context) {
    final items = EventDemoStore.instance.sessions(event.id);
    return _CatalogScaffold(
      title: 'Programme',
      emptyLabel: 'Programme coming soon.',
      itemCount: items.length,
      itemBuilder: (context, index) {
        final item = items[index];
        return _SimpleTile(
          title: item.title,
          subtitle: '${item.timeLabel} · ${item.venue}\n${item.speaker}',
        );
      },
    );
  }
}

class EventFloorMapPage extends StatelessWidget {
  const EventFloorMapPage({super.key, required this.event});

  final EventItem event;

  @override
  Widget build(BuildContext context) {
    final items = EventDemoStore.instance.zones(event.id);
    return _CatalogScaffold(
      title: 'Floor map',
      emptyLabel: 'Floor map not available.',
      itemCount: items.length,
      itemBuilder: (context, index) {
        final item = items[index];
        return _SimpleTile(
          title: item.name,
          subtitle: '${item.hall} · ${item.note}',
        );
      },
    );
  }
}

class EventTapNetworkPage extends StatelessWidget {
  const EventTapNetworkPage({super.key, required this.event});

  final EventItem event;

  @override
  Widget build(BuildContext context) {
    final text = AppConstants.textColor(context);
    final muted = AppConstants.textSecondaryColor(context);
    final taps = EventDemoStore.instance.taps(event.id);
    return Scaffold(
      backgroundColor: AppConstants.backgroundColor(context),
      appBar: AppBar(
        backgroundColor: AppConstants.backgroundColor(context),
        foregroundColor: text,
        elevation: 0,
        title: const Text('Tap to network'),
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
        children: [
          Text(
            'Hold phones together to exchange details at ${event.name}. Recent taps appear below (demo data).',
            style: TextStyle(color: muted, height: 1.35),
          ),
          const SizedBox(height: 16),
          ...taps.map(
            (tap) => Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: _SimpleTile(
                title: tap.name,
                subtitle: '${tap.company} · ${tap.tappedAtLabel}',
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CatalogScaffold extends StatelessWidget {
  const _CatalogScaffold({
    required this.title,
    required this.emptyLabel,
    required this.itemCount,
    required this.itemBuilder,
  });

  final String title;
  final String emptyLabel;
  final int itemCount;
  final IndexedWidgetBuilder itemBuilder;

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
        title: Text(title),
      ),
      body: itemCount == 0
          ? Center(child: Text(emptyLabel, style: TextStyle(color: muted)))
          : ListView.separated(
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
              itemCount: itemCount,
              separatorBuilder: (_, _) => const SizedBox(height: 8),
              itemBuilder: itemBuilder,
            ),
    );
  }
}

class _SimpleTile extends StatelessWidget {
  const _SimpleTile({
    required this.title,
    required this.subtitle,
    this.trailing,
  });

  final String title;
  final String subtitle;
  final String? trailing;

  @override
  Widget build(BuildContext context) {
    final text = AppConstants.textColor(context);
    final muted = AppConstants.textSecondaryColor(context);
    return Material(
      color: AppConstants.cardColor(context),
      borderRadius: BorderRadius.circular(16),
      child: Padding(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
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
                    style: TextStyle(color: muted, fontSize: 12, height: 1.35),
                  ),
                ],
              ),
            ),
            if (trailing != null) ...[
              const SizedBox(width: 8),
              Text(
                trailing!,
                style: TextStyle(
                  color: text,
                  fontSize: 12,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ],
        ),
      ),
    );
  }
}
