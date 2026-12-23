import 'package:flutter/material.dart';

import '../../core/app_constants.dart';
import 'event_demo_store.dart';
import 'event_media_widgets.dart';
import 'event_models.dart';

class EventProductsPage extends StatefulWidget {
  const EventProductsPage({super.key, required this.event});

  final EventItem event;

  @override
  State<EventProductsPage> createState() => _EventProductsPageState();
}

class _EventProductsPageState extends State<EventProductsPage> {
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
    return ListenableBuilder(
      listenable: EventDemoStore.instance,
      builder: (context, _) {
        final q = _search.text.trim().toLowerCase();
        final items = EventDemoStore.instance
            .products(widget.event.id)
            .where(
              (item) =>
                  q.isEmpty ||
                  item.name.toLowerCase().contains(q) ||
                  item.company.toLowerCase().contains(q) ||
                  item.category.toLowerCase().contains(q),
            )
            .toList(growable: false);
        return _CatalogScaffold(
          search: _search,
          searchHint: 'Search products',
          emptyLabel: 'No products listed yet.',
          itemCount: items.length,
          itemBuilder: (context, index) {
            final item = items[index];
            return _RichTile(
              leading: EventThumb(
                url: item.imageUrl,
                fallbackIcon: Icons.inventory_2_outlined,
              ),
              title: item.name,
              subtitle: '${item.company} · ${item.category}',
            );
          },
        );
      },
    );
  }
}

class EventMatchmakingPage extends StatefulWidget {
  const EventMatchmakingPage({super.key, required this.event});

  final EventItem event;

  @override
  State<EventMatchmakingPage> createState() => _EventMatchmakingPageState();
}

class _EventMatchmakingPageState extends State<EventMatchmakingPage> {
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
    return ListenableBuilder(
      listenable: EventDemoStore.instance,
      builder: (context, _) {
        final q = _search.text.trim().toLowerCase();
        final items = EventDemoStore.instance
            .leads(widget.event.id)
            .where(
              (item) =>
                  q.isEmpty ||
                  item.name.toLowerCase().contains(q) ||
                  item.company.toLowerCase().contains(q) ||
                  item.reason.toLowerCase().contains(q),
            )
            .toList(growable: false);
        return _CatalogScaffold(
          search: _search,
          searchHint: 'Search matches',
          emptyLabel: 'No matches yet.',
          itemCount: items.length,
          itemBuilder: (context, index) {
            final item = items[index];
            return _RichTile(
              leading: Stack(
                clipBehavior: Clip.none,
                children: [
                  EventAvatar(name: item.name, url: item.avatarUrl),
                  Positioned(
                    right: -4,
                    bottom: -2,
                    child: EventLogoMark(
                      company: item.company,
                      url: item.logoUrl,
                      size: 18,
                    ),
                  ),
                ],
              ),
              title: item.name,
              subtitle: '${item.company}\n${item.reason}',
              trailing: _ScorePill(label: item.scoreLabel),
            );
          },
        );
      },
    );
  }
}

class EventProgrammePage extends StatefulWidget {
  const EventProgrammePage({super.key, required this.event});

  final EventItem event;

  @override
  State<EventProgrammePage> createState() => _EventProgrammePageState();
}

class _EventProgrammePageState extends State<EventProgrammePage> {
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
    return ListenableBuilder(
      listenable: EventDemoStore.instance,
      builder: (context, _) {
        final q = _search.text.trim().toLowerCase();
        final items = EventDemoStore.instance
            .sessions(widget.event.id)
            .where(
              (item) =>
                  q.isEmpty ||
                  item.title.toLowerCase().contains(q) ||
                  item.speaker.toLowerCase().contains(q) ||
                  item.venue.toLowerCase().contains(q),
            )
            .toList(growable: false);
        return _CatalogScaffold(
          search: _search,
          searchHint: 'Search programme',
          emptyLabel: 'Programme coming soon.',
          itemCount: items.length,
          itemBuilder: (context, index) {
            final item = items[index];
            return _RichTile(
              leading: EventAvatar(
                name: item.speaker,
                url: item.speakerAvatarUrl,
              ),
              title: item.title,
              subtitle: '${item.timeLabel} · ${item.venue}\n${item.speaker}',
            );
          },
        );
      },
    );
  }
}

class EventFloorMapPage extends StatefulWidget {
  const EventFloorMapPage({super.key, required this.event});

  final EventItem event;

  @override
  State<EventFloorMapPage> createState() => _EventFloorMapPageState();
}

class _EventFloorMapPageState extends State<EventFloorMapPage> {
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
    return ListenableBuilder(
      listenable: EventDemoStore.instance,
      builder: (context, _) {
        final q = _search.text.trim().toLowerCase();
        final items = EventDemoStore.instance
            .zones(widget.event.id)
            .where(
              (item) =>
                  q.isEmpty ||
                  item.name.toLowerCase().contains(q) ||
                  item.hall.toLowerCase().contains(q) ||
                  item.note.toLowerCase().contains(q),
            )
            .toList(growable: false);
        return _CatalogScaffold(
          search: _search,
          searchHint: 'Search floor map',
          emptyLabel: 'Floor map not available.',
          itemCount: items.length,
          itemBuilder: (context, index) {
            final item = items[index];
            return _RichTile(
              leading: EventThumb(
                url: item.imageUrl,
                width: 72,
                height: 56,
                fallbackIcon: Icons.map_outlined,
              ),
              title: item.name,
              subtitle: '${item.hall} · ${item.note}',
            );
          },
        );
      },
    );
  }
}

class EventTapNetworkPage extends StatefulWidget {
  const EventTapNetworkPage({super.key, required this.event});

  final EventItem event;

  @override
  State<EventTapNetworkPage> createState() => _EventTapNetworkPageState();
}

class _EventTapNetworkPageState extends State<EventTapNetworkPage> {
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
    final muted = AppConstants.textSecondaryColor(context);
    return ListenableBuilder(
      listenable: EventDemoStore.instance,
      builder: (context, _) {
        final q = _search.text.trim().toLowerCase();
        final taps = EventDemoStore.instance
            .taps(widget.event.id)
            .where(
              (tap) =>
                  q.isEmpty ||
                  tap.name.toLowerCase().contains(q) ||
                  tap.company.toLowerCase().contains(q),
            )
            .toList(growable: false);
        return Scaffold(
          backgroundColor: AppConstants.backgroundColor(context),
          appBar: AppBar(
            backgroundColor: AppConstants.backgroundColor(context),
            foregroundColor: text,
            elevation: 0,
            title: EventAppBarSearch(
              controller: _search,
              hintText: 'Search taps',
            ),
          ),
          body: ListView(
            padding: const EdgeInsets.fromLTRB(16, 12, 16, 24),
            children: [
              Text(
                'Badge scans and phone taps at ${widget.event.name} appear below. Personal details stay hidden until accepted.',
                style: TextStyle(color: muted, height: 1.35),
              ),
              const SizedBox(height: 16),
              if (taps.isEmpty)
                Text('No taps yet.', style: TextStyle(color: muted))
              else
                ...taps.map(
                  (tap) => Padding(
                    padding: const EdgeInsets.only(bottom: 8),
                    child: _RichTile(
                      leading: EventAvatar(name: tap.name, url: tap.avatarUrl),
                      title: tap.name,
                      subtitle: '${tap.company} · ${tap.tappedAtLabel}',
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

class _CatalogScaffold extends StatelessWidget {
  const _CatalogScaffold({
    required this.search,
    required this.searchHint,
    required this.emptyLabel,
    required this.itemCount,
    required this.itemBuilder,
  });

  final TextEditingController search;
  final String searchHint;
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
        title: EventAppBarSearch(controller: search, hintText: searchHint),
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

class _RichTile extends StatelessWidget {
  const _RichTile({
    required this.title,
    required this.subtitle,
    this.leading,
    this.trailing,
  });

  final String title;
  final String subtitle;
  final Widget? leading;
  final Widget? trailing;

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
            if (leading != null) ...[
              leading!,
              const SizedBox(width: 12),
            ],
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
              trailing!,
            ],
          ],
        ),
      ),
    );
  }
}

class _ScorePill extends StatelessWidget {
  const _ScorePill({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 6),
      decoration: BoxDecoration(
        color: const Color(0xFF1565C0),
        borderRadius: BorderRadius.circular(999),
      ),
      child: Text(
        label,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 11,
          fontWeight: FontWeight.w700,
        ),
      ),
    );
  }
}
