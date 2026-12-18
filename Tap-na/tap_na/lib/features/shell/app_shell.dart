import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_lucide_animated/flutter_lucide_animated.dart' as lucide;

import '../../core/app_constants.dart';
import '../../core/tap_icon.dart';
import '../../core/models/profile_data.dart';
import '../contacts/contact_store.dart';
import '../contacts/contacts_page.dart';
import '../contacts/export_contacts_sheet.dart';
import '../events/events_page.dart';
import '../home/cards_page.dart';
import '../notes/note_recording_session.dart';
import '../notes/notes_page.dart';
import '../notes/record_note_page.dart';
import '../notes/recording_floater.dart';
import '../scan/scan_page.dart';
import '../settings/settings_page.dart';

/// Bottom-nav tab indices for [AppShell].
abstract final class _ShellTab {
  static const cards = 0;
  static const scan = 1;
  static const events = 2;
  static const notes = 3;
  static const contacts = 4;
}

class AppShell extends StatefulWidget {
  const AppShell({
    super.key,
    required this.profile,
    required this.onLogout,
    this.errorMessage,
    this.offline = false,
    this.initialTab = 0,
    this.openTabToken = 0,
    this.openTab,
    this.onProfileUpdated,
  });

  final ProfileData profile;
  final Future<void> Function() onLogout;
  final String? errorMessage;
  final bool offline;
  final int initialTab;
  /// Bumps when a home-widget (or deep link) asks to open [openTab].
  final int openTabToken;
  final int? openTab;
  final ValueChanged<ProfileData>? onProfileUpdated;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  late int _index;
  bool _immersive = false;
  final _noteSearch = TextEditingController();
  final _contactSearch = TextEditingController();
  final _notesNavKey = GlobalKey<NavigatorState>();
  final _floaterKey = GlobalKey<RecordingFloaterState>();
  int _seenOpenTabToken = 0;

  @override
  void initState() {
    super.initState();
    _index = widget.initialTab.clamp(0, _destinations.length - 1);
    _seenOpenTabToken = widget.openTabToken;
  }

  @override
  void didUpdateWidget(covariant AppShell oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (widget.openTabToken != _seenOpenTabToken && widget.openTab != null) {
      _seenOpenTabToken = widget.openTabToken;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!mounted) return;
        _selectTab(widget.openTab!);
      });
    }
  }

  @override
  void dispose() {
    _noteSearch.dispose();
    _contactSearch.dispose();
    super.dispose();
  }

  void _selectTab(int index) {
    final next = index.clamp(0, _destinations.length - 1);
    if (next == _index) return;
    _floaterKey.currentState?.minimize();
    setState(() {
      _index = next;
      if (next != _ShellTab.notes) _immersive = false;
    });
  }

  void _openActiveRecording() {
    final note = NoteRecordingSession.instance.note;
    if (note == null) return;
    _selectTab(_ShellTab.notes);
    WidgetsBinding.instance.addPostFrameCallback((_) {
      final nav = _notesNavKey.currentState;
      if (nav == null) return;
      nav.push(
        MaterialPageRoute<void>(
          settings: const RouteSettings(name: 'record'),
          builder: (_) => RecordNotePage(note: note),
        ),
      );
    });
  }

  void _handleBack() {
    final notes = _notesNavKey.currentState;
    if (notes != null && notes.canPop()) {
      notes.pop();
      return;
    }
    if (Navigator.of(context).canPop()) {
      Navigator.of(context).pop();
      return;
    }
    if (_index != _ShellTab.cards) {
      _selectTab(_ShellTab.cards);
    }
  }

  String? get _headerTitle {
    switch (_index) {
      case _ShellTab.cards:
        return 'Cards';
      case _ShellTab.events:
        return 'Events';
      default:
        return null;
    }
  }

  TextEditingController? get _headerSearch {
    switch (_index) {
      case _ShellTab.notes:
        return _noteSearch;
      case _ShellTab.contacts:
        return _contactSearch;
      default:
        return null;
    }
  }

  String get _headerSearchHint =>
      _index == _ShellTab.contacts ? 'Search contact' : 'Find my ai note';

  Future<void> _exportContacts() async {
    await ContactStore.instance.ensureLoaded();
    final q = _contactSearch.text.trim().toLowerCase();
    final contacts = ContactStore.instance.contacts.where((contact) {
      if (q.isEmpty) return true;
      final haystack = [
        contact.name,
        contact.company,
        contact.phone,
        contact.email,
        contact.title,
        ...contact.tags,
      ].join(' ').toLowerCase();
      return haystack.contains(q);
    }).toList();
    if (!mounted) return;
    await showExportContactsSheet(
      context: context,
      people: contacts.map(ExportablePerson.fromContact).toList(),
      fileStem: 'tap-na-contacts',
    );
  }

  void _showNotifications() {
    final text = AppConstants.textColor(context);
    showModalBottomSheet<void>(
      context: context,
      useRootNavigator: true,
      backgroundColor: AppConstants.cardColor(context),
      builder: (context) {
        return SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(24, 20, 24, 24),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  'Notifications',
                  style: TextStyle(
                    color: text,
                    fontSize: 18,
                    fontWeight: FontWeight.w700,
                  ),
                ),
                const SizedBox(height: 8),
                Text(
                  'No notifications yet.',
                  style: TextStyle(
                    color: AppConstants.textSecondaryColor(context),
                  ),
                ),
              ],
            ),
          ),
        );
      },
    );
  }

  @override
  Widget build(BuildContext context) {
    final iconColor = AppConstants.textColor(context);
    final showChrome = _index != _ShellTab.scan && !_immersive;
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    final floaterBottom = showChrome ? 96.0 + bottomInset : 24.0 + bottomInset;
    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, _) {
        if (didPop) return;
        _handleBack();
      },
      child: Scaffold(
      backgroundColor: AppConstants.backgroundColor(context),
      extendBody: true,
      drawer: Drawer(
        backgroundColor: AppConstants.backgroundColor(context),
        width: MediaQuery.sizeOf(context).width * 0.88,
        child: SettingsPage(
          profile: widget.profile,
          onLogout: widget.onLogout,
          onProfileUpdated: widget.onProfileUpdated,
        ),
      ),
      appBar: showChrome
          ? _FixedGlassHeader(
              iconColor: iconColor,
              onNotifications: _showNotifications,
              onExport: _index == _ShellTab.contacts ? _exportContacts : null,
              title: _headerTitle,
              search: _headerSearch,
              searchHint: _headerSearchHint,
            )
          : null,
      body: Stack(
        children: [
          Positioned.fill(
            child: switch (_index) {
              _ShellTab.cards => CardsPage(
                profile: widget.profile,
                errorMessage: widget.errorMessage,
                offline: widget.offline,
                onProfileUpdated: widget.onProfileUpdated,
              ),
              _ShellTab.scan => ScanPage(
                onBack: () => _selectTab(_ShellTab.cards),
                onContactSaved: (_) => _selectTab(_ShellTab.contacts),
              ),
              _ShellTab.events => const EventsPage(),
              _ShellTab.notes => NotesPage(
                search: _noteSearch,
                navigatorKey: _notesNavKey,
                onImmersiveChanged: (immersive) {
                  if (!mounted || _immersive == immersive) return;
                  setState(() => _immersive = immersive);
                },
              ),
              _ => ContactsPage(search: _contactSearch),
            },
          ),
          Positioned.fill(
            child: RecordingFloater(
              key: _floaterKey,
              bottomInset: floaterBottom,
              onOpenRecorder: _openActiveRecording,
            ),
          ),
        ],
      ),
      bottomNavigationBar: showChrome
          ? _GlassNavBar(
              index: _index,
              onSelected: _selectTab,
            )
          : null,
    ),
    );
  }
}

class _NavDestination {
  const _NavDestination(this.icon, this.label);

  final lucide.LucideAnimatedIconData icon;
  final String label;
}

const _destinations = <_NavDestination>[
  _NavDestination(lucide.id_card, 'Cards'),
  _NavDestination(lucide.scan_text, 'Scan'),
  _NavDestination(lucide.calendar_days, 'Events'),
  _NavDestination(lucide.mic, 'AI Notetaker'),
  _NavDestination(lucide.users, 'Contacts'),
];

class _GlassNavBar extends StatelessWidget {
  const _GlassNavBar({required this.index, required this.onSelected});

  final int index;
  final ValueChanged<int> onSelected;

  @override
  Widget build(BuildContext context) {
    final bottomInset = MediaQuery.paddingOf(context).bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(8, 0, 8, 18 + bottomInset),
      child: Align(
        alignment: Alignment.bottomCenter,
        heightFactor: 1,
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 544),
          child: DecoratedBox(
            decoration: BoxDecoration(
              borderRadius: BorderRadius.circular(999),
              boxShadow: const [
                BoxShadow(
                  color: Color(0x40000000),
                  blurRadius: 30,
                  offset: Offset(0, 10),
                ),
              ],
            ),
            child: ClipRRect(
              borderRadius: BorderRadius.circular(999),
              child: BackdropFilter(
                filter: ImageFilter.blur(sigmaX: 22, sigmaY: 22),
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    borderRadius: BorderRadius.circular(999),
                    gradient: const LinearGradient(
                      begin: Alignment.topLeft,
                      end: Alignment.bottomRight,
                      colors: [
                        Color(0x8CFFFFFF),
                        Color(0x2EFFFFFF),
                        Color(0x47FFFFFF),
                      ],
                      stops: [0, 0.42, 1],
                    ),
                    border: Border.all(color: const Color(0x73FFFFFF)),
                  ),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(
                      horizontal: 5,
                      vertical: 6,
                    ),
                    child: Row(
                      children: [
                        for (var i = 0; i < _destinations.length; i++)
                          _GlassNavItem(
                            destination: _destinations[i],
                            selected: i == index,
                            onTap: () => onSelected(i),
                          ),
                      ],
                    ),
                  ),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _GlassNavItem extends StatefulWidget {
  const _GlassNavItem({
    required this.destination,
    required this.selected,
    required this.onTap,
  });

  final _NavDestination destination;
  final bool selected;
  final VoidCallback onTap;

  @override
  State<_GlassNavItem> createState() => _GlassNavItemState();
}

class _GlassNavItemState extends State<_GlassNavItem> {
  bool _pressed = false;

  @override
  Widget build(BuildContext context) {
    final color = widget.selected
        ? const Color(0xFF0A0A0A)
        : const Color(0x66000000);
    return Expanded(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTapDown: (_) => setState(() => _pressed = true),
        onTapUp: (_) => setState(() => _pressed = false),
        onTapCancel: () => setState(() => _pressed = false),
        onTap: widget.onTap,
        child: AnimatedScale(
          scale: _pressed ? 0.96 : 1,
          duration: const Duration(milliseconds: 150),
          child: AnimatedContainer(
            duration: const Duration(milliseconds: 150),
            padding: const EdgeInsets.symmetric(vertical: 6, horizontal: 2),
            decoration: BoxDecoration(
              color: widget.selected
                  ? const Color(0xB8FFFFFF)
                  : Colors.transparent,
              borderRadius: BorderRadius.circular(999),
            ),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                TapIcon(
                  widget.destination.icon,
                  size: 18,
                  color: color,
                  onTap: widget.onTap,
                ),
                const SizedBox(height: 2),
                Text(
                  widget.destination.label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: TextStyle(
                    color: color,
                    fontSize: widget.destination.label == 'AI Notetaker'
                        ? 7.5
                        : 8.5,
                    fontWeight: FontWeight.w600,
                    height: 1.1,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

class _FixedGlassHeader extends StatelessWidget implements PreferredSizeWidget {
  const _FixedGlassHeader({
    required this.iconColor,
    required this.onNotifications,
    this.onExport,
    this.search,
    this.searchHint = 'Find my ai note',
    this.title,
  });

  final Color iconColor;
  final VoidCallback onNotifications;
  final VoidCallback? onExport;
  final TextEditingController? search;
  final String searchHint;
  final String? title;

  @override
  Size get preferredSize => const Size.fromHeight(kToolbarHeight);

  @override
  Widget build(BuildContext context) {
    final top = MediaQuery.paddingOf(context).top;
    return SizedBox(
      height: top + kToolbarHeight,
      child: ClipRect(
        child: BackdropFilter(
          filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
          child: ColoredBox(
            color: const Color(0x33FFFFFF),
            child: Padding(
              padding: EdgeInsets.only(top: top),
              child: SizedBox(
                height: kToolbarHeight,
                child: Row(
                  children: [
                    Builder(
                      builder: (barContext) => IconButton(
                        tooltip: 'Menu',
                        onPressed: () => Scaffold.of(barContext).openDrawer(),
                        icon: lucide.LucideAnimatedIcon(
                          icon: lucide.menu,
                          size: 22,
                          color: iconColor,
                          trigger: lucide.AnimationTrigger.manual,
                        ),
                      ),
                    ),
                    Expanded(
                      child: search != null
                          ? _HeaderSearchField(
                              controller: search!,
                              hintText: searchHint,
                            )
                          : (title == null || title!.isEmpty)
                          ? const SizedBox.shrink()
                          : Text(
                              title!,
                              textAlign: TextAlign.center,
                              style: TextStyle(
                                color: iconColor,
                                fontSize: 18,
                                fontWeight: FontWeight.w800,
                              ),
                            ),
                    ),
                    if (onExport != null)
                      IconButton(
                        tooltip: 'Export',
                        onPressed: onExport,
                        icon: Icon(Icons.ios_share_outlined, color: iconColor),
                      ),
                    IconButton(
                      tooltip: 'Notifications',
                      onPressed: onNotifications,
                      icon: lucide.LucideAnimatedIcon(
                        icon: lucide.bell,
                        size: 22,
                        color: iconColor,
                        trigger: lucide.AnimationTrigger.manual,
                      ),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _HeaderSearchField extends StatelessWidget {
  const _HeaderSearchField({
    required this.controller,
    required this.hintText,
  });

  final TextEditingController controller;
  final String hintText;

  @override
  Widget build(BuildContext context) {
    final icon = AppConstants.textColor(context);
    return Padding(
      padding: const EdgeInsets.only(right: 4),
      child: SizedBox(
        height: 36,
        child: TextField(
          controller: controller,
          style: TextStyle(color: icon, fontSize: 14),
          cursorColor: icon,
          textAlignVertical: TextAlignVertical.center,
          decoration: InputDecoration(
            hintText: hintText,
            hintStyle: TextStyle(
              color: icon.withValues(alpha: 0.55),
              fontSize: 14,
            ),
            prefixIcon: Icon(Icons.search, color: icon, size: 18),
            prefixIconConstraints: const BoxConstraints(
              minWidth: 32,
              minHeight: 32,
            ),
            filled: true,
            fillColor: const Color(0x22FFFFFF),
            isDense: true,
            isCollapsed: true,
            contentPadding: EdgeInsets.zero,
            constraints: const BoxConstraints(maxHeight: 36),
            border: OutlineInputBorder(
              borderRadius: BorderRadius.circular(999),
              borderSide: BorderSide.none,
            ),
          ),
        ),
      ),
    );
  }
}
