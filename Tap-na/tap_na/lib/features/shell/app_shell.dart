import 'dart:ui';

import 'package:flutter/material.dart';
import 'package:flutter_lucide_animated/flutter_lucide_animated.dart' as lucide;

import '../../core/app_constants.dart';
import '../../core/tap_icon.dart';
import '../../core/models/profile_data.dart';
import '../contacts/contacts_page.dart';
import '../home/owner_home.dart';
import '../notes/notes_page.dart';
import '../scan/scan_page.dart';
import '../settings/settings_page.dart';

class AppShell extends StatefulWidget {
  const AppShell({
    super.key,
    required this.profile,
    required this.onLogout,
    this.errorMessage,
    this.offline = false,
  });

  final ProfileData profile;
  final Future<void> Function() onLogout;
  final String? errorMessage;
  final bool offline;

  @override
  State<AppShell> createState() => _AppShellState();
}

class _AppShellState extends State<AppShell> {
  int _index = 0;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: AppConstants.backgroundColor(context),
      extendBody: true,
      body: switch (_index) {
        0 => OwnerHome(
          profile: widget.profile,
          errorMessage: widget.errorMessage,
          offline: widget.offline,
        ),
        1 => ScanPage(onBack: () => setState(() => _index = 0)),
        2 => const NotesPage(),
        3 => const ContactsPage(),
        _ => SettingsPage(profile: widget.profile, onLogout: widget.onLogout),
      },
      bottomNavigationBar: _index == 1
          ? null
          : _GlassNavBar(
              index: _index,
              onSelected: (index) => setState(() => _index = index),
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
  _NavDestination(lucide.home, 'Home'),
  _NavDestination(lucide.scan_text, 'Scan'),
  _NavDestination(lucide.mic, 'Notes'),
  _NavDestination(lucide.users, 'Contacts'),
  _NavDestination(lucide.user, 'Profile'),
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
                    fontSize: 9.5,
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
