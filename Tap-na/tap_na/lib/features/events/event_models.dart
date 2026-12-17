import 'package:flutter_lucide_animated/flutter_lucide_animated.dart' as lucide;

class EventItem {
  const EventItem({
    required this.id,
    required this.name,
    required this.venue,
    required this.dateLabel,
    required this.blurb,
  });

  final String id;
  final String name;
  final String venue;
  final String dateLabel;
  final String blurb;
}

class EventFeature {
  const EventFeature({
    required this.id,
    required this.title,
    required this.description,
    required this.icon,
  });

  final String id;
  final String title;
  final String description;
  final lucide.LucideAnimatedIconData icon;
}

const mockEvents = <EventItem>[
  EventItem(
    id: 'africa-tech-summit',
    name: 'Africa Tech Summit',
    venue: 'KICC, Nairobi',
    dateLabel: '12-14 Mar 2026',
    blurb:
        'Connect with sponsors, exhibitors, investors, and partners across African tech.',
  ),
  EventItem(
    id: 'east-africa-trade-expo',
    name: 'East Africa Trade Expo',
    venue: 'Sarit Centre, Nairobi',
    dateLabel: '5-7 May 2026',
    blurb:
        'B2B matchmaking for manufacturers, distributors, and growth-stage buyers.',
  ),
  EventItem(
    id: 'fintech-connect',
    name: 'Fintech Connect Africa',
    venue: 'Radisson Blu, Nairobi',
    dateLabel: '18-19 Jun 2026',
    blurb:
        'Meet founders, banks, and investors shaping the next wave of payments.',
  ),
  EventItem(
    id: 'green-energy-forum',
    name: 'Green Energy Forum',
    venue: 'Safari Park Hotel',
    dateLabel: '2-3 Sep 2026',
    blurb:
        'Discover products, services, and partners in renewable energy and climate tech.',
  ),
];

const eventFeatures = <EventFeature>[
  EventFeature(
    id: 'participants',
    title: 'Participants',
    description:
        'Browse profiles of sponsors, exhibitors, investors, and partners at this event.',
    icon: lucide.users,
  ),
  EventFeature(
    id: 'meet-requests',
    title: 'Meet requests',
    description:
        'Request a meeting with a reason, chat, time, venue, reminders, and calendar.',
    icon: lucide.calendar_days,
  ),
  EventFeature(
    id: 'products-services',
    title: 'Products & services',
    description: 'Explore products and services showcased by exhibitors.',
    icon: lucide.boxes,
  ),
  EventFeature(
    id: 'matchmaking',
    title: 'Matchmaking',
    description:
        'Get matched with leads and prospects based on your interests, products, and services.',
    icon: lucide.sparkles,
  ),
  EventFeature(
    id: 'programme',
    title: 'Programme',
    description: 'View sessions, speakers, and the event schedule.',
    icon: lucide.book_text,
  ),
  EventFeature(
    id: 'floor-map',
    title: 'Floor map',
    description: 'Find halls, booths, and venues on the event floor map.',
    icon: lucide.map_pin,
  ),
  EventFeature(
    id: 'tap-network',
    title: 'Tap to network',
    description:
        'Tap phones to exchange details instantly - two-way networking.',
    icon: lucide.smartphone_nfc,
  ),
];
