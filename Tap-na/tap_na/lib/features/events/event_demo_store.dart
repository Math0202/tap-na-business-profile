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

  EventParticipant? participantById(String eventId, String peerId) {
    for (final peer in participants(eventId)) {
      if (peer.id == peerId) return peer;
    }
    return null;
  }

  String? avatarForPeer(String eventId, String peerId, {String? peerName}) {
    final peer = participantById(eventId, peerId);
    if (peer != null && peer.avatarUrl.isNotEmpty) return peer.avatarUrl;
    for (final tap in taps(eventId)) {
      if (tap.name == peerName && tap.avatarUrl.isNotEmpty) {
        return tap.avatarUrl;
      }
    }
    if (peerName != null && peerName.isNotEmpty) {
      return eventAvatarUrl(peerName);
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
      EventParticipant(
        id: 'p-ama',
        name: 'Ama Mensah',
        company: 'Orbit Capital',
        role: ParticipantRole.speaker,
        title: 'Keynote speaker',
        avatarUrl: eventAvatarUrl('$eventId-ama'),
        logoUrl: eventLogoUrl('Orbit Capital'),
      ),
      EventParticipant(
        id: 'p-james',
        name: 'James Okello',
        company: 'Nile Soft',
        role: ParticipantRole.exhibitor,
        title: 'CEO',
        avatarUrl: eventAvatarUrl('$eventId-james'),
        logoUrl: eventLogoUrl('Nile Soft'),
      ),
      EventParticipant(
        id: 'p-lindiwe',
        name: 'Lindiwe Dlamini',
        company: 'Savanna Pay',
        role: ParticipantRole.partner,
        title: 'Head of Growth',
        avatarUrl: eventAvatarUrl('$eventId-lindiwe'),
        logoUrl: eventLogoUrl('Savanna Pay'),
      ),
      EventParticipant(
        id: 'p-noah',
        name: 'Noah Kamau',
        company: 'GridForge',
        role: ParticipantRole.speaker,
        title: 'Founder',
        avatarUrl: eventAvatarUrl('$eventId-noah'),
        logoUrl: eventLogoUrl('GridForge'),
      ),
      EventParticipant(
        id: 'p-fatima',
        name: 'Fatima Hassan',
        company: 'Atlas Bank',
        role: ParticipantRole.sponsor,
        title: 'Innovation Lead',
        avatarUrl: eventAvatarUrl('$eventId-fatima'),
        logoUrl: eventLogoUrl('Atlas Bank'),
      ),
      EventParticipant(
        id: 'p-thabo',
        name: 'Thabo Molefe',
        company: 'BrightPath Logistics',
        role: ParticipantRole.partner,
        title: 'BD Manager',
        avatarUrl: eventAvatarUrl('$eventId-thabo'),
        logoUrl: eventLogoUrl('BrightPath Logistics'),
      ),
      EventParticipant(
        id: 'p-elena',
        name: 'Elena Costa',
        company: 'Horizon Ventures',
        role: ParticipantRole.speaker,
        title: 'Investor',
        avatarUrl: eventAvatarUrl('$eventId-elena'),
        logoUrl: eventLogoUrl('Horizon Ventures'),
      ),
      EventParticipant(
        id: 'p-kwame',
        name: 'Kwame Boateng',
        company: 'Accra Labs',
        role: ParticipantRole.delegate,
        title: 'Product Manager',
        avatarUrl: eventAvatarUrl('$eventId-kwame'),
        logoUrl: eventLogoUrl('Accra Labs'),
      ),
      EventParticipant(
        id: 'p-sara',
        name: 'Sara Njoroge',
        company: 'EcoWatt',
        role: ParticipantRole.exhibitor,
        title: 'Sales Director',
        avatarUrl: eventAvatarUrl('$eventId-sara'),
        logoUrl: eventLogoUrl('EcoWatt'),
      ),
      EventParticipant(
        id: 'p-daniel',
        name: 'Daniel Moyo',
        company: 'TradeLink EA',
        role: ParticipantRole.delegate,
        title: 'Buyer',
        avatarUrl: eventAvatarUrl('$eventId-daniel'),
        logoUrl: eventLogoUrl('TradeLink EA'),
      ),
      EventParticipant(
        id: 'p-priya',
        name: 'Priya Shah',
        company: 'CloudNest',
        role: ParticipantRole.partner,
        title: 'Partnerships',
        avatarUrl: eventAvatarUrl('$eventId-priya'),
        logoUrl: eventLogoUrl('CloudNest'),
      ),
      EventParticipant(
        id: 'p-ibrahim',
        name: 'Ibrahim Diallo',
        company: 'Sahel Mobility',
        role: ParticipantRole.delegate,
        title: 'COO',
        avatarUrl: eventAvatarUrl('$eventId-ibrahim'),
        logoUrl: eventLogoUrl('Sahel Mobility'),
      ),
      EventParticipant(
        id: 'p-zara',
        name: 'Zara Ndhlovu',
        company: 'SecureNam',
        role: ParticipantRole.sponsor,
        title: 'CISO',
        avatarUrl: eventAvatarUrl('$eventId-zara'),
        logoUrl: eventLogoUrl('SecureNam'),
      ),
      EventParticipant(
        id: 'p-marcus',
        name: 'Marcus Adeyemi',
        company: 'Lagos Cyber Lab',
        role: ParticipantRole.speaker,
        title: 'Security researcher',
        avatarUrl: eventAvatarUrl('$eventId-marcus'),
        logoUrl: eventLogoUrl('Lagos Cyber Lab'),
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
          avatarUrl: p.avatarUrl,
          logoUrl: p.logoUrl,
        ),
    ];
  }

  List<EventProduct> _buildProducts(String eventId) => [
        EventProduct(
          id: '$eventId-prod-1',
          name: 'Smart POS terminal',
          company: 'Savanna Pay',
          category: 'Payments',
          imageUrl: eventProductImageUrl('$eventId-prod-1'),
        ),
        EventProduct(
          id: '$eventId-prod-2',
          name: 'Fleet tracking API',
          company: 'BrightPath Logistics',
          category: 'Logistics',
          imageUrl: eventProductImageUrl('$eventId-prod-2'),
        ),
        EventProduct(
          id: '$eventId-prod-3',
          name: 'Solar microgrid kit',
          company: 'EcoWatt',
          category: 'Energy',
          imageUrl: eventProductImageUrl('$eventId-prod-3'),
        ),
        EventProduct(
          id: '$eventId-prod-4',
          name: 'KYC onboarding suite',
          company: 'Atlas Bank',
          category: 'Fintech',
          imageUrl: eventProductImageUrl('$eventId-prod-4'),
        ),
        EventProduct(
          id: '$eventId-prod-5',
          name: 'B2B marketplace',
          company: 'TradeLink EA',
          category: 'Commerce',
          imageUrl: eventProductImageUrl('$eventId-prod-5'),
        ),
        EventProduct(
          id: '$eventId-prod-6',
          name: 'Cloud CRM for SMEs',
          company: 'CloudNest',
          category: 'SaaS',
          imageUrl: eventProductImageUrl('$eventId-prod-6'),
        ),
      ];

  List<MatchLead> _buildLeads(String eventId) => [
        MatchLead(
          id: '$eventId-lead-1',
          name: 'Elena Costa',
          company: 'Horizon Ventures',
          reason: 'Looking for Series A fintech in East Africa',
          scoreLabel: '94% match',
          avatarUrl: eventAvatarUrl('$eventId-elena'),
          logoUrl: eventLogoUrl('Horizon Ventures'),
        ),
        MatchLead(
          id: '$eventId-lead-2',
          name: 'Thabo Molefe',
          company: 'BrightPath Logistics',
          reason: 'Needs payments partner for cross-border fleets',
          scoreLabel: '88% match',
          avatarUrl: eventAvatarUrl('$eventId-thabo'),
          logoUrl: eventLogoUrl('BrightPath Logistics'),
        ),
        MatchLead(
          id: '$eventId-lead-3',
          name: 'Sara Njoroge',
          company: 'EcoWatt',
          reason: 'Interested in distributor intros',
          scoreLabel: '81% match',
          avatarUrl: eventAvatarUrl('$eventId-sara'),
          logoUrl: eventLogoUrl('EcoWatt'),
        ),
        MatchLead(
          id: '$eventId-lead-4',
          name: 'Priya Shah',
          company: 'CloudNest',
          reason: 'Shared ICP: mid-market SaaS buyers',
          scoreLabel: '76% match',
          avatarUrl: eventAvatarUrl('$eventId-priya'),
          logoUrl: eventLogoUrl('CloudNest'),
        ),
      ];

  List<ProgrammeSession> _buildSessions(String eventId) => [
        ProgrammeSession(
          id: '$eventId-ses-1',
          title: 'Opening keynote: Building for scale',
          timeLabel: 'Day 1 · 09:00',
          venue: 'Main Hall',
          speaker: 'Ama Mensah',
          speakerAvatarUrl: eventAvatarUrl('$eventId-ama'),
        ),
        ProgrammeSession(
          id: '$eventId-ses-2',
          title: 'Panel: Payments across borders',
          timeLabel: 'Day 1 · 11:30',
          venue: 'Hall A',
          speaker: 'Fatima Hassan',
          speakerAvatarUrl: eventAvatarUrl('$eventId-fatima'),
        ),
        ProgrammeSession(
          id: '$eventId-ses-3',
          title: 'Workshop: Pitch clinic',
          timeLabel: 'Day 1 · 14:00',
          venue: 'Room 3',
          speaker: 'Elena Costa',
          speakerAvatarUrl: eventAvatarUrl('$eventId-elena'),
        ),
        ProgrammeSession(
          id: '$eventId-ses-4',
          title: 'Founder fireside',
          timeLabel: 'Day 2 · 10:00',
          venue: 'Main Hall',
          speaker: 'Noah Kamau',
          speakerAvatarUrl: eventAvatarUrl('$eventId-noah'),
        ),
        ProgrammeSession(
          id: '$eventId-ses-5',
          title: 'Closing networking mixer',
          timeLabel: 'Day 2 · 17:00',
          venue: 'Terrace',
          speaker: 'Event hosts',
          speakerAvatarUrl: eventLogoUrl('Event hosts'),
        ),
      ];

  List<FloorZone> _buildZones(String eventId) => [
        FloorZone(
          id: '$eventId-z-1',
          name: 'Sponsor village',
          hall: 'Hall A',
          note: 'Booths A1-A20',
          imageUrl: eventZoneImageUrl('$eventId-z-1'),
        ),
        FloorZone(
          id: '$eventId-z-2',
          name: 'Startup alley',
          hall: 'Hall B',
          note: 'Booths B1-B40',
          imageUrl: eventZoneImageUrl('$eventId-z-2'),
        ),
        FloorZone(
          id: '$eventId-z-3',
          name: 'Meeting lounges',
          hall: 'Level 2',
          note: 'Book via Meet requests',
          imageUrl: eventZoneImageUrl('$eventId-z-3'),
        ),
        FloorZone(
          id: '$eventId-z-4',
          name: 'Registration & badges',
          hall: 'Lobby',
          note: 'Open from 08:00',
          imageUrl: eventZoneImageUrl('$eventId-z-4'),
        ),
      ];

  List<TapConnection> _buildTaps(String eventId) => [
        TapConnection(
          id: '$eventId-tap-1',
          name: 'Kwame Boateng',
          company: 'Accra Labs',
          tappedAtLabel: 'Yesterday, 16:12',
          avatarUrl: eventAvatarUrl('$eventId-kwame'),
        ),
        TapConnection(
          id: '$eventId-tap-2',
          name: 'Daniel Moyo',
          company: 'TradeLink EA',
          tappedAtLabel: 'Today, 09:40',
          avatarUrl: eventAvatarUrl('$eventId-daniel'),
        ),
        TapConnection(
          id: '$eventId-tap-3',
          name: 'Ibrahim Diallo',
          company: 'Sahel Mobility',
          tappedAtLabel: 'Today, 10:05',
          avatarUrl: eventAvatarUrl('$eventId-ibrahim'),
        ),
      ];
}
