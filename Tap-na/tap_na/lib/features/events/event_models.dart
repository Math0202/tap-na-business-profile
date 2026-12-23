import 'package:flutter_lucide_animated/flutter_lucide_animated.dart' as lucide;

class InterestCategory {
  const InterestCategory({
    required this.id,
    required this.label,
    required this.hint,
    required this.items,
  });

  final String id;
  final String label;
  final String hint;
  final List<String> items;

  factory InterestCategory.fromJson(Map<String, dynamic> json) {
    final items = <String>[];
    if (json['items'] is List) {
      for (final item in json['items'] as List) {
        final label = '$item'.trim();
        if (label.isNotEmpty) items.add(label);
      }
    }
    return InterestCategory(
      id: '${json['id'] ?? ''}'.trim(),
      label: '${json['label'] ?? ''}'.trim(),
      hint: '${json['hint'] ?? ''}'.trim(),
      items: items,
    );
  }
}

enum ParticipantRole { sponsor, partner, exhibitor, speaker, delegate }

enum ChatStatus { pending, accepted, declined }

enum ChatDirection { incoming, outgoing }

class EventItem {
  const EventItem({
    required this.id,
    required this.name,
    required this.venue,
    required this.dateLabel,
    required this.blurb,
    required this.imageUrl,
    this.joined = false,
    this.myRole = '',
  });

  final String id;
  final String name;
  final String venue;
  final String dateLabel;
  final String blurb;
  final String imageUrl;
  final bool joined;
  final String myRole;

  EventItem copyWith({bool? joined, String? myRole}) {
    return EventItem(
      id: id,
      name: name,
      venue: venue,
      dateLabel: dateLabel,
      blurb: blurb,
      imageUrl: imageUrl,
      joined: joined ?? this.joined,
      myRole: myRole ?? this.myRole,
    );
  }

  factory EventItem.fromJson(Map<String, dynamic> json) {
    return EventItem(
      id: '${json['id'] ?? ''}',
      name: '${json['name'] ?? ''}',
      venue: '${json['venue'] ?? ''}',
      dateLabel: '${json['dateLabel'] ?? ''}',
      blurb: '${json['blurb'] ?? ''}',
      imageUrl: '${json['imageUrl'] ?? ''}',
      joined: json['joined'] == true,
      myRole: '${json['myRole'] ?? ''}',
    );
  }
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

class EventParticipant {
  const EventParticipant({
    required this.id,
    required this.name,
    required this.company,
    required this.role,
    this.title = '',
    this.avatarUrl = '',
    this.logoUrl = '',
    this.profileId = '',
    this.phone = '',
    this.email = '',
    this.personalHidden = true,
  });

  final String id;
  final String name;
  final String company;
  final ParticipantRole role;
  final String title;
  final String avatarUrl;
  final String logoUrl;
  final String profileId;
  final String phone;
  final String email;
  final bool personalHidden;

  factory EventParticipant.fromJson(Map<String, dynamic> json) {
    return EventParticipant(
      id: '${json['id'] ?? ''}',
      name: '${json['name'] ?? ''}',
      company: '${json['company'] ?? ''}',
      role: parseParticipantRole('${json['role'] ?? 'delegate'}'),
      title: '${json['title'] ?? ''}',
      avatarUrl: '${json['avatarUrl'] ?? ''}',
      logoUrl: '${json['logoUrl'] ?? ''}',
      profileId: '${json['profileId'] ?? ''}',
      phone: '${json['phone'] ?? ''}',
      email: '${json['email'] ?? ''}',
      personalHidden: json['personalHidden'] != false,
    );
  }

  String get roleLabel {
    switch (role) {
      case ParticipantRole.sponsor:
        return 'Sponsor';
      case ParticipantRole.partner:
        return 'Partner';
      case ParticipantRole.exhibitor:
        return 'Exhibitor';
      case ParticipantRole.speaker:
        return 'Speaker';
      case ParticipantRole.delegate:
        return 'Delegate';
    }
  }
}

class EventProduct {
  const EventProduct({
    required this.id,
    required this.name,
    required this.company,
    required this.category,
    this.imageUrl = '',
  });

  final String id;
  final String name;
  final String company;
  final String category;
  final String imageUrl;

  factory EventProduct.fromJson(Map<String, dynamic> json) {
    return EventProduct(
      id: '${json['id'] ?? ''}',
      name: '${json['name'] ?? ''}',
      company: '${json['company'] ?? ''}',
      category: '${json['category'] ?? ''}',
      imageUrl: '${json['imageUrl'] ?? ''}',
    );
  }
}

class MatchLead {
  const MatchLead({
    required this.id,
    required this.name,
    required this.company,
    required this.reason,
    required this.scoreLabel,
    this.avatarUrl = '',
    this.logoUrl = '',
  });

  final String id;
  final String name;
  final String company;
  final String reason;
  final String scoreLabel;
  final String avatarUrl;
  final String logoUrl;

  factory MatchLead.fromJson(Map<String, dynamic> json) {
    return MatchLead(
      id: '${json['id'] ?? ''}',
      name: '${json['name'] ?? ''}',
      company: '${json['company'] ?? ''}',
      reason: '${json['reason'] ?? ''}',
      scoreLabel: '${json['scoreLabel'] ?? ''}',
      avatarUrl: '${json['avatarUrl'] ?? ''}',
      logoUrl: '${json['logoUrl'] ?? ''}',
    );
  }
}

class ProgrammeSession {
  const ProgrammeSession({
    required this.id,
    required this.title,
    required this.timeLabel,
    required this.venue,
    required this.speaker,
    this.speakerAvatarUrl = '',
  });

  final String id;
  final String title;
  final String timeLabel;
  final String venue;
  final String speaker;
  final String speakerAvatarUrl;

  factory ProgrammeSession.fromJson(Map<String, dynamic> json) {
    return ProgrammeSession(
      id: '${json['id'] ?? ''}',
      title: '${json['title'] ?? ''}',
      timeLabel: '${json['timeLabel'] ?? ''}',
      venue: '${json['venue'] ?? ''}',
      speaker: '${json['speaker'] ?? ''}',
      speakerAvatarUrl: '${json['speakerAvatarUrl'] ?? ''}',
    );
  }
}

class FloorZone {
  const FloorZone({
    required this.id,
    required this.name,
    required this.hall,
    required this.note,
    this.imageUrl = '',
  });

  final String id;
  final String name;
  final String hall;
  final String note;
  final String imageUrl;

  factory FloorZone.fromJson(Map<String, dynamic> json) {
    return FloorZone(
      id: '${json['id'] ?? ''}',
      name: '${json['name'] ?? ''}',
      hall: '${json['hall'] ?? ''}',
      note: '${json['note'] ?? ''}',
      imageUrl: '${json['imageUrl'] ?? ''}',
    );
  }
}

class TapConnection {
  const TapConnection({
    required this.id,
    required this.name,
    required this.company,
    required this.tappedAtLabel,
    this.avatarUrl = '',
  });

  final String id;
  final String name;
  final String company;
  final String tappedAtLabel;
  final String avatarUrl;

  factory TapConnection.fromJson(Map<String, dynamic> json) {
    return TapConnection(
      id: '${json['id'] ?? ''}',
      name: '${json['name'] ?? ''}',
      company: '${json['company'] ?? ''}',
      tappedAtLabel: '${json['tappedAtLabel'] ?? ''}',
      avatarUrl: '${json['avatarUrl'] ?? ''}',
    );
  }
}

class ChatMessage {
  ChatMessage({
    required this.id,
    required this.text,
    required this.fromMe,
    required this.sentAt,
  });

  final String id;
  final String text;
  final bool fromMe;
  final DateTime sentAt;
}

class EventChatRoom {
  EventChatRoom({
    required this.id,
    required this.eventId,
    required this.peerId,
    required this.peerName,
    required this.peerCompany,
    required this.direction,
    required this.status,
    this.topic = '',
    this.meetTimeLabel,
    this.meetVenue,
    List<ChatMessage>? messages,
  }) : messages = List<ChatMessage>.from(messages ?? const []);

  final String id;
  final String eventId;
  final String peerId;
  final String peerName;
  final String peerCompany;
  final ChatDirection direction;
  ChatStatus status;
  final String topic;
  String? meetTimeLabel;
  String? meetVenue;
  final List<ChatMessage> messages;

  bool get isPending => status == ChatStatus.pending;
  bool get isAccepted => status == ChatStatus.accepted;
}

const mockEvents = <EventItem>[
  EventItem(
    id: 'africa-tech-summit',
    name: 'Africa Tech Summit',
    venue: 'KICC, Nairobi',
    dateLabel: '12-14 Mar 2026',
    blurb:
        'Connect with sponsors, exhibitors, investors, and partners across African tech.',
    imageUrl:
        'https://images.unsplash.com/photo-1540575467063-178a50c2df87?w=1200&q=80',
  ),
  EventItem(
    id: 'east-africa-trade-expo',
    name: 'East Africa Trade Expo',
    venue: 'Sarit Centre, Nairobi',
    dateLabel: '5-7 May 2026',
    blurb:
        'B2B matchmaking for manufacturers, distributors, and growth-stage buyers.',
    imageUrl:
        'https://images.unsplash.com/photo-1511578314322-379afb476865?w=1200&q=80',
  ),
  EventItem(
    id: 'fintech-connect',
    name: 'Fintech Connect Africa',
    venue: 'Radisson Blu, Nairobi',
    dateLabel: '18-19 Jun 2026',
    blurb:
        'Meet founders, banks, and investors shaping the next wave of payments.',
    imageUrl:
        'https://images.unsplash.com/photo-1556761175-5973dc0f32e7?w=1200&q=80',
  ),
  EventItem(
    id: 'green-energy-forum',
    name: 'Green Energy Forum',
    venue: 'Safari Park Hotel',
    dateLabel: '2-3 Sep 2026',
    blurb:
        'Discover products, services, and partners in renewable energy and climate tech.',
    imageUrl:
        'https://images.unsplash.com/photo-1492684223066-81342ee5ff30?w=1200&q=80',
  ),
  EventItem(
    id: 'nicsc-2027',
    name: 'Namibia International Cybersecurity Conference',
    venue: 'Windhoek, Namibia',
    dateLabel: '21-23 Apr 2027',
    blurb:
        'EOIs open for speakers, sponsors, exhibitors, and delegates at Namibia\'s premier cybersecurity gathering.',
    imageUrl:
        'https://www.dstech.com.na/assets/custom/images/cyber-conference/flyers/flyer-1.jpeg',
  ),
];

const eventFeatures = <EventFeature>[
  EventFeature(
    id: 'participants',
    title: 'Participants',
    description:
        'Browse sponsors, partners, exhibitors, speakers, and delegates at this event.',
    icon: lucide.users,
  ),
  EventFeature(
    id: 'meet-requests',
    title: 'Meet requests',
    description: 'Pending requests and scheduled meetings.',
    icon: lucide.calendar_days,
  ),
  EventFeature(
    id: 'my-network',
    title: 'My Network',
    description: 'Chat rooms, taps, and connections for this event.',
    icon: lucide.heart_handshake,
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
        'Get matched with leads and prospects based on your interests.',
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

EventItem? eventById(String id) {
  for (final event in mockEvents) {
    if (event.id == id) return event;
  }
  return null;
}

ChatStatus parseChatStatus(String raw) {
  switch (raw.trim().toLowerCase()) {
    case 'accepted':
      return ChatStatus.accepted;
    case 'declined':
      return ChatStatus.declined;
    default:
      return ChatStatus.pending;
  }
}

ChatDirection parseChatDirection(String raw) {
  return raw.trim().toLowerCase() == 'incoming'
      ? ChatDirection.incoming
      : ChatDirection.outgoing;
}

ParticipantRole parseParticipantRole(String raw) {
  switch (raw.trim().toLowerCase()) {
    case 'sponsor':
      return ParticipantRole.sponsor;
    case 'partner':
      return ParticipantRole.partner;
    case 'exhibitor':
      return ParticipantRole.exhibitor;
    case 'speaker':
      return ParticipantRole.speaker;
    default:
      return ParticipantRole.delegate;
  }
}

String participantRoleLabel(ParticipantRole role) {
  switch (role) {
    case ParticipantRole.sponsor:
      return 'Sponsor';
    case ParticipantRole.partner:
      return 'Partner';
    case ParticipantRole.exhibitor:
      return 'Exhibitor';
    case ParticipantRole.speaker:
      return 'Speaker';
    case ParticipantRole.delegate:
      return 'Delegate';
  }
}

String eventAvatarUrl(String seed, {int size = 150}) =>
    'https://i.pravatar.cc/$size?u=${Uri.encodeComponent(seed)}';

String eventLogoUrl(String company) =>
    'https://ui-avatars.com/api/?name=${Uri.encodeComponent(company)}'
    '&background=1f2937&color=ffffff&size=128&bold=true&format=png';

String eventProductImageUrl(String seed) =>
    'https://picsum.photos/seed/${Uri.encodeComponent(seed)}/240/240';

String eventZoneImageUrl(String seed) =>
    'https://picsum.photos/seed/${Uri.encodeComponent(seed)}/320/200';
