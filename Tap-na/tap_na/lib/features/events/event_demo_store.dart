import 'package:flutter/foundation.dart';

import 'event_models.dart';

/// In-memory demo data + connect/chat state for Events (no DB).
class EventDemoStore extends ChangeNotifier {
  EventDemoStore._() {
    _seed();
  }

  static final EventDemoStore instance = EventDemoStore._();

  final Map<String, List<EventParticipant>> _participants = {};
  final Map<String, List<EventProduct>> _products = {};
  final Map<String, List<MatchLead>> _leads = {};
  final Map<String, List<ProgrammeSession>> _sessions = {};
  final Map<String, List<FloorZone>> _zones = {};
  final Map<String, List<TapConnection>> _taps = {};
  final List<EventChatRoom> _rooms = [];
  int _seq = 0;

  List<EventParticipant> participants(String eventId) =>
      List.unmodifiable(_participants[eventId] ?? const []);

  List<EventProduct> products(String eventId) =>
      List.unmodifiable(_products[eventId] ?? const []);

  List<MatchLead> leads(String eventId) =>
      List.unmodifiable(_leads[eventId] ?? const []);

  List<ProgrammeSession> sessions(String eventId) =>
      List.unmodifiable(_sessions[eventId] ?? const []);

  List<FloorZone> zones(String eventId) =>
      List.unmodifiable(_zones[eventId] ?? const []);

  List<TapConnection> taps(String eventId) =>
      List.unmodifiable(_taps[eventId] ?? const []);

  List<EventChatRoom> roomsFor(String eventId) =>
      _rooms.where((r) => r.eventId == eventId).toList(growable: false);

  List<EventChatRoom> pendingRooms(String eventId) => roomsFor(eventId)
      .where((r) => r.status == ChatStatus.pending)
      .toList(growable: false);

  List<EventChatRoom> scheduledRooms(String eventId) => roomsFor(eventId)
      .where((r) => r.status == ChatStatus.accepted)
      .toList(growable: false);

  List<EventChatRoom> networkChats(String eventId) => roomsFor(eventId)
      .where((r) => r.status != ChatStatus.declined)
      .toList(growable: false);

  EventChatRoom? roomById(String roomId) {
    for (final room in _rooms) {
      if (room.id == roomId) return room;
    }
    return null;
  }

  EventChatRoom? roomWithPeer(String eventId, String peerId) {
    for (final room in _rooms) {
      if (room.eventId == eventId &&
          room.peerId == peerId &&
          room.status != ChatStatus.declined) {
        return room;
      }
    }
    return null;
  }

  int countFor(String eventId, String featureId) {
    switch (featureId) {
      case 'participants':
        return participants(eventId).length;
      case 'meet-requests':
        return pendingRooms(eventId).length + scheduledRooms(eventId).length;
      case 'my-network':
        return networkChats(eventId).length + taps(eventId).length;
      case 'products-services':
        return products(eventId).length;
      case 'matchmaking':
        return leads(eventId).length;
      case 'programme':
        return sessions(eventId).length;
      case 'floor-map':
        return zones(eventId).length;
      case 'tap-network':
        return taps(eventId).length;
      default:
        return 0;
    }
  }

  EventChatRoom connect({
    required EventItem event,
    required EventParticipant peer,
    String topic = '',
  }) {
    final existing = roomWithPeer(event.id, peer.id);
    if (existing != null) return existing;

    final topicTrim = topic.trim();
    final intro =
        'Hi ${peer.name}, I would like to connect with you at ${event.name} on ${event.dateLabel}.'
        '${topicTrim.isEmpty ? '' : ' I want to talk about: $topicTrim.'}';

    final room = EventChatRoom(
      id: _nextId('room'),
      eventId: event.id,
      peerId: peer.id,
      peerName: peer.name,
      peerCompany: peer.company,
      direction: ChatDirection.outgoing,
      status: ChatStatus.pending,
      topic: topicTrim,
      messages: [
        ChatMessage(
          id: _nextId('msg'),
          text: intro,
          fromMe: true,
          sentAt: DateTime.now(),
        ),
      ],
    );
    _rooms.insert(0, room);
    notifyListeners();
    return room;
  }

  void accept(String roomId) {
    final room = roomById(roomId);
    if (room == null || room.status != ChatStatus.pending) return;
    room.status = ChatStatus.accepted;
    room.meetTimeLabel ??= 'Tomorrow, 11:00';
    room.meetVenue ??= 'Meeting lounge B';
    room.messages.add(
      ChatMessage(
        id: _nextId('msg'),
        text: 'Great - looking forward to meeting at ${room.meetVenue}.',
        fromMe: false,
        sentAt: DateTime.now(),
      ),
    );
    notifyListeners();
  }

  void decline(String roomId) {
    final room = roomById(roomId);
    if (room == null || room.status != ChatStatus.pending) return;
    room.status = ChatStatus.declined;
    notifyListeners();
  }

  void sendMessage(String roomId, String text) {
    final trimmed = text.trim();
    if (trimmed.isEmpty) return;
    final room = roomById(roomId);
    if (room == null || room.status != ChatStatus.accepted) return;
    room.messages.add(
      ChatMessage(
        id: _nextId('msg'),
        text: trimmed,
        fromMe: true,
        sentAt: DateTime.now(),
      ),
    );
    notifyListeners();
  }

  String _nextId(String prefix) {
    _seq += 1;
    return '$prefix-$_seq';
  }

  void _seed() {
    for (final event in mockEvents) {
      _participants[event.id] = _buildParticipants(event.id);
      _products[event.id] = _buildProducts(event.id);
      _leads[event.id] = _buildLeads(event.id);
      _sessions[event.id] = _buildSessions(event.id);
      _zones[event.id] = _buildZones(event.id);
      _taps[event.id] = _buildTaps(event.id);
    }

    // Seed incoming pending + one accepted for first event.
    final first = mockEvents.first;
    final peers = _participants[first.id]!;
    final incomingPeer = peers.firstWhere(
      (p) => p.role == ParticipantRole.sponsor,
      orElse: () => peers.first,
    );
    final incoming = EventChatRoom(
      id: _nextId('room'),
      eventId: first.id,
      peerId: incomingPeer.id,
      peerName: incomingPeer.name,
      peerCompany: incomingPeer.company,
      direction: ChatDirection.incoming,
      status: ChatStatus.pending,
      topic: 'Partnership opportunities',
    );
    incoming.messages.add(
      ChatMessage(
        id: _nextId('msg'),
        text:
            'Hi, I would like to connect with you at ${first.name} on ${first.dateLabel}. I want to talk about: Partnership opportunities.',
        fromMe: false,
        sentAt: DateTime.now().subtract(const Duration(hours: 2)),
      ),
    );
    _rooms.add(incoming);

    final acceptedPeer = peers.firstWhere(
      (p) => p.role == ParticipantRole.exhibitor,
      orElse: () => peers[1],
    );
    final accepted = EventChatRoom(
      id: _nextId('room'),
      eventId: first.id,
      peerId: acceptedPeer.id,
      peerName: acceptedPeer.name,
      peerCompany: acceptedPeer.company,
      direction: ChatDirection.outgoing,
      status: ChatStatus.accepted,
      topic: 'Product demo',
      meetTimeLabel: 'Today, 15:30',
      meetVenue: 'Booth C12',
    );
    accepted.messages.addAll([
      ChatMessage(
        id: _nextId('msg'),
        text:
            'Hi ${acceptedPeer.name}, I would like to connect with you at ${first.name} on ${first.dateLabel}. I want to talk about: Product demo.',
        fromMe: true,
        sentAt: DateTime.now().subtract(const Duration(days: 1)),
      ),
      ChatMessage(
        id: _nextId('msg'),
        text: 'Happy to meet at Booth C12 this afternoon.',
        fromMe: false,
        sentAt: DateTime.now().subtract(const Duration(hours: 20)),
      ),
    ]);
    _rooms.add(accepted);

    // Second event: one incoming pending.
    if (mockEvents.length > 1) {
      final second = mockEvents[1];
      final p = _participants[second.id]!.first;
      final room = EventChatRoom(
        id: _nextId('room'),
        eventId: second.id,
        peerId: p.id,
        peerName: p.name,
        peerCompany: p.company,
        direction: ChatDirection.incoming,
        status: ChatStatus.pending,
        topic: 'Supply chain intro',
      );
      room.messages.add(
        ChatMessage(
          id: _nextId('msg'),
          text:
              'Hi, I would like to connect with you at ${second.name} on ${second.dateLabel}. I want to talk about: Supply chain intro.',
          fromMe: false,
          sentAt: DateTime.now().subtract(const Duration(hours: 5)),
        ),
      );
      _rooms.add(room);
    }
  }

  List<EventParticipant> _buildParticipants(String eventId) {
    final base = <EventParticipant>[
      const EventParticipant(
        id: 'p-ama',
        name: 'Ama Mensah',
        company: 'Orbit Capital',
        role: ParticipantRole.sponsor,
        title: 'Partner',
      ),
      const EventParticipant(
        id: 'p-james',
        name: 'James Okello',
        company: 'Nile Soft',
        role: ParticipantRole.exhibitor,
        title: 'CEO',
      ),
      const EventParticipant(
        id: 'p-lindiwe',
        name: 'Lindiwe Dlamini',
        company: 'Savanna Pay',
        role: ParticipantRole.partner,
        title: 'Head of Growth',
      ),
      const EventParticipant(
        id: 'p-noah',
        name: 'Noah Kamau',
        company: 'GridForge',
        role: ParticipantRole.exhibitor,
        title: 'Founder',
      ),
      const EventParticipant(
        id: 'p-fatima',
        name: 'Fatima Hassan',
        company: 'Atlas Bank',
        role: ParticipantRole.sponsor,
        title: 'Innovation Lead',
      ),
      const EventParticipant(
        id: 'p-thabo',
        name: 'Thabo Molefe',
        company: 'BrightPath Logistics',
        role: ParticipantRole.partner,
        title: 'BD Manager',
      ),
      const EventParticipant(
        id: 'p-elena',
        name: 'Elena Costa',
        company: 'Horizon Ventures',
        role: ParticipantRole.delegate,
        title: 'Investor',
      ),
      const EventParticipant(
        id: 'p-kwame',
        name: 'Kwame Boateng',
        company: 'Accra Labs',
        role: ParticipantRole.delegate,
        title: 'Product Manager',
      ),
      const EventParticipant(
        id: 'p-sara',
        name: 'Sara Njoroge',
        company: 'EcoWatt',
        role: ParticipantRole.exhibitor,
        title: 'Sales Director',
      ),
      const EventParticipant(
        id: 'p-daniel',
        name: 'Daniel Moyo',
        company: 'TradeLink EA',
        role: ParticipantRole.delegate,
        title: 'Buyer',
      ),
      const EventParticipant(
        id: 'p-priya',
        name: 'Priya Shah',
        company: 'CloudNest',
        role: ParticipantRole.partner,
        title: 'Partnerships',
      ),
      const EventParticipant(
        id: 'p-ibrahim',
        name: 'Ibrahim Diallo',
        company: 'Sahel Mobility',
        role: ParticipantRole.delegate,
        title: 'COO',
      ),
    ];
    return [
      for (final p in base)
        EventParticipant(
          id: '$eventId-${p.id}',
          name: p.name,
          company: p.company,
          role: p.role,
          title: p.title,
        ),
    ];
  }

  List<EventProduct> _buildProducts(String eventId) => [
        EventProduct(
          id: '$eventId-prod-1',
          name: 'Smart POS terminal',
          company: 'Savanna Pay',
          category: 'Payments',
        ),
        EventProduct(
          id: '$eventId-prod-2',
          name: 'Fleet tracking API',
          company: 'BrightPath Logistics',
          category: 'Logistics',
        ),
        EventProduct(
          id: '$eventId-prod-3',
          name: 'Solar microgrid kit',
          company: 'EcoWatt',
          category: 'Energy',
        ),
        EventProduct(
          id: '$eventId-prod-4',
          name: 'KYC onboarding suite',
          company: 'Atlas Bank',
          category: 'Fintech',
        ),
        EventProduct(
          id: '$eventId-prod-5',
          name: 'B2B marketplace',
          company: 'TradeLink EA',
          category: 'Commerce',
        ),
        EventProduct(
          id: '$eventId-prod-6',
          name: 'Cloud CRM for SMEs',
          company: 'CloudNest',
          category: 'SaaS',
        ),
      ];

  List<MatchLead> _buildLeads(String eventId) => [
        MatchLead(
          id: '$eventId-lead-1',
          name: 'Elena Costa',
          company: 'Horizon Ventures',
          reason: 'Looking for Series A fintech in East Africa',
          scoreLabel: '94% match',
        ),
        MatchLead(
          id: '$eventId-lead-2',
          name: 'Thabo Molefe',
          company: 'BrightPath Logistics',
          reason: 'Needs payments partner for cross-border fleets',
          scoreLabel: '88% match',
        ),
        MatchLead(
          id: '$eventId-lead-3',
          name: 'Sara Njoroge',
          company: 'EcoWatt',
          reason: 'Interested in distributor intros',
          scoreLabel: '81% match',
        ),
        MatchLead(
          id: '$eventId-lead-4',
          name: 'Priya Shah',
          company: 'CloudNest',
          reason: 'Shared ICP: mid-market SaaS buyers',
          scoreLabel: '76% match',
        ),
      ];

  List<ProgrammeSession> _buildSessions(String eventId) => [
        ProgrammeSession(
          id: '$eventId-ses-1',
          title: 'Opening keynote: Building for scale',
          timeLabel: 'Day 1 · 09:00',
          venue: 'Main Hall',
          speaker: 'Ama Mensah',
        ),
        ProgrammeSession(
          id: '$eventId-ses-2',
          title: 'Panel: Payments across borders',
          timeLabel: 'Day 1 · 11:30',
          venue: 'Hall A',
          speaker: 'Fatima Hassan',
        ),
        ProgrammeSession(
          id: '$eventId-ses-3',
          title: 'Workshop: Pitch clinic',
          timeLabel: 'Day 1 · 14:00',
          venue: 'Room 3',
          speaker: 'Elena Costa',
        ),
        ProgrammeSession(
          id: '$eventId-ses-4',
          title: 'Founder fireside',
          timeLabel: 'Day 2 · 10:00',
          venue: 'Main Hall',
          speaker: 'Noah Kamau',
        ),
        ProgrammeSession(
          id: '$eventId-ses-5',
          title: 'Closing networking mixer',
          timeLabel: 'Day 2 · 17:00',
          venue: 'Terrace',
          speaker: 'Event hosts',
        ),
      ];

  List<FloorZone> _buildZones(String eventId) => [
        FloorZone(
          id: '$eventId-z-1',
          name: 'Sponsor village',
          hall: 'Hall A',
          note: 'Booths A1-A20',
        ),
        FloorZone(
          id: '$eventId-z-2',
          name: 'Startup alley',
          hall: 'Hall B',
          note: 'Booths B1-B40',
        ),
        FloorZone(
          id: '$eventId-z-3',
          name: 'Meeting lounges',
          hall: 'Level 2',
          note: 'Book via Meet requests',
        ),
        FloorZone(
          id: '$eventId-z-4',
          name: 'Registration & badges',
          hall: 'Lobby',
          note: 'Open from 08:00',
        ),
      ];

  List<TapConnection> _buildTaps(String eventId) => [
        TapConnection(
          id: '$eventId-tap-1',
          name: 'Kwame Boateng',
          company: 'Accra Labs',
          tappedAtLabel: 'Yesterday, 16:12',
        ),
        TapConnection(
          id: '$eventId-tap-2',
          name: 'Daniel Moyo',
          company: 'TradeLink EA',
          tappedAtLabel: 'Today, 09:40',
        ),
        TapConnection(
          id: '$eventId-tap-3',
          name: 'Ibrahim Diallo',
          company: 'Sahel Mobility',
          tappedAtLabel: 'Today, 10:05',
        ),
      ];
}
