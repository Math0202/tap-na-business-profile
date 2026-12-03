import 'package:flutter/material.dart';
import 'package:material_symbols_icons/symbols.dart';

import '../../core/app_constants.dart';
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
      backgroundColor: AppConstants.bg,
      body: switch (_index) {
        0 => OwnerHome(
          profile: widget.profile,
          errorMessage: widget.errorMessage,
          offline: widget.offline,
        ),
        1 => const ScanPage(),
        2 => const NotesPage(),
        3 => const ContactsPage(),
        _ => SettingsPage(profile: widget.profile, onLogout: widget.onLogout),
      },
      bottomNavigationBar: NavigationBar(
        backgroundColor: AppConstants.bgElevated,
        indicatorColor: AppConstants.btnSecondary,
        selectedIndex: _index,
        labelBehavior: NavigationDestinationLabelBehavior.alwaysShow,
        destinations: const [
          NavigationDestination(icon: Icon(Symbols.home), label: 'Home'),
          NavigationDestination(
            icon: Icon(Symbols.qr_code_scanner),
            label: 'Scan',
          ),
          NavigationDestination(icon: Icon(Symbols.mic), label: 'Notes'),
          NavigationDestination(icon: Icon(Symbols.contacts), label: 'Contacts'),
          NavigationDestination(icon: Icon(Symbols.person), label: 'Profile'),
        ],
        onDestinationSelected: (index) => setState(() => _index = index),
      ),
    );
  }
}
