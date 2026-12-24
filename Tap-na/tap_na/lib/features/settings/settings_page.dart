import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_lucide_animated/flutter_lucide_animated.dart' as lucide;
import 'package:url_launcher/url_launcher.dart';

import '../../core/app_constants.dart';
import '../../core/tap_icon.dart';
import '../../core/models/profile_data.dart';
import '../../core/services/account_api.dart';
import '../../core/services/biometric_gate.dart';
import '../../core/services/lock_screen_qr_service.dart';
import '../home/card_editor_sheet.dart';
import '../widget/pin_widget.dart';
import '../widget/widget_previews.dart';
import 'crm_connect_sheet.dart';

class SettingsPage extends StatefulWidget {
  const SettingsPage({
    super.key,
    required this.profile,
    required this.onLogout,
    this.onProfileUpdated,
  });

  final ProfileData profile;
  final Future<void> Function() onLogout;
  final ValueChanged<ProfileData>? onProfileUpdated;

  @override
  State<SettingsPage> createState() => _SettingsPageState();
}

class _SettingsPageState extends State<SettingsPage> {
  bool _lockScreenEnabled = true;
  bool _lockBusy = false;
  bool _deleteBusy = false;

  @override
  void initState() {
    super.initState();
    _loadLockPreference();
  }

  Future<void> _loadLockPreference() async {
    final enabled = await LockScreenQrService.instance.isEnabled();
    if (!mounted) return;
    setState(() => _lockScreenEnabled = enabled);
  }

  Future<void> _setLockScreen(bool enabled) async {
    if (_lockBusy) return;
    setState(() {
      _lockBusy = true;
      _lockScreenEnabled = enabled;
    });
    if (enabled && Platform.isAndroid) {
      final allowed = await LockScreenQrService.instance.ensurePermission();
      if (!allowed && mounted) {
        ScaffoldMessenger.of(context).showSnackBar(
          const SnackBar(
            content: Text(
              'Allow notifications to show your QR on the lock screen.',
            ),
          ),
        );
      }
    }
    await LockScreenQrService.instance.setEnabled(
      enabled,
      profile: widget.profile,
    );
    if (!mounted) return;
    setState(() => _lockBusy = false);
  }

  Future<void> _deleteAccount() async {
    if (_deleteBusy) return;
    final confirmed = await showDialog<bool>(
      context: context,
      builder: (context) {
        return AlertDialog(
          title: const Text('Delete account?'),
          content: const Text(
            'This removes your Tap Na profile, contacts, and notes. Confirm with fingerprint, face, or your device lock.',
          ),
          actions: [
            TextButton(
              onPressed: () => Navigator.pop(context, false),
              child: const Text('Cancel'),
            ),
            FilledButton(
              onPressed: () => Navigator.pop(context, true),
              child: const Text('Continue'),
            ),
          ],
        );
      },
    );
    if (confirmed != true || !mounted) return;
    setState(() => _deleteBusy = true);
    final bioError = await BiometricGate().confirm(
      reason: 'Confirm with biometrics to delete your Tap Na account',
    );
    if (!mounted) return;
    if (bioError != null) {
      setState(() => _deleteBusy = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(bioError)));
      return;
    }
    final error = await AccountApi().deleteAccount();
    if (!mounted) return;
    if (error != null) {
      setState(() => _deleteBusy = false);
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(error)));
      return;
    }
    await widget.onLogout();
  }

  @override
  Widget build(BuildContext context) {
    final textColor = AppConstants.textColor(context);
    final isDark = AppConstants.isDark(context);
    final profile = widget.profile;
    return Scaffold(
      backgroundColor: AppConstants.backgroundColor(context),
      body: SafeArea(
        child: ListView(
          padding: const EdgeInsets.fromLTRB(20, 20, 20, 32),
          children: [
            Row(
              children: [
                _SettingsAvatar(profile: profile),
                const SizedBox(width: 16),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        profile.safeName,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: TextStyle(
                          color: textColor,
                          fontSize: 20,
                          fontWeight: FontWeight.w700,
                        ),
                      ),
                      if (profile.title.trim().isNotEmpty)
                        Text(
                          profile.title.trim(),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: TextStyle(
                            color: AppConstants.textSecondaryColor(context),
                          ),
                        ),
                    ],
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            FilledButton.icon(
              style: FilledButton.styleFrom(
                backgroundColor: isDark ? Colors.white : AppConstants.ink,
                foregroundColor: isDark ? Colors.black : Colors.white,
                minimumSize: const Size.fromHeight(48),
                shape: const StadiumBorder(),
              ),
              onPressed: () => _editProfile(context, profile),
              icon: TapIcon(
                lucide.square_pen,
                size: 18,
                color: isDark ? Colors.black : Colors.white,
              ),
              label: const Text('Edit profile'),
            ),
            const SizedBox(height: 28),
            Text(
              'Home screen widgets',
              style: TextStyle(
                color: textColor,
                fontSize: 18,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 16),
            Row(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                WidgetPreviewOption(
                  title: 'Add 2x2 widget',
                  onTap: () => pinHomeWidget(context, AppConstants.widgetQrName),
                  child: WidgetQrPreview(size: 120, profile: profile),
                ),
                const SizedBox(width: 12),
                Expanded(
                  child: LayoutBuilder(
                    builder: (context, constraints) {
                      return WidgetPreviewOption(
                        title: 'Add 4x2 widget',
                        onTap: () =>
                            pinHomeWidget(context, AppConstants.widgetCardName),
                        child: WidgetCardPreview(
                          width: constraints.maxWidth,
                          height: 120,
                          profile: profile,
                        ),
                      );
                    },
                  ),
                ),
              ],
            ),
            const SizedBox(height: 20),
            SwitchListTile(
              contentPadding: EdgeInsets.zero,
              title: Text(
                'Lock screen widget',
                style: TextStyle(
                  color: textColor,
                  fontWeight: FontWeight.w700,
                ),
              ),
              subtitle: Text(
                'Show your QR on the lock screen when the phone is locked.',
                style: TextStyle(
                  color: AppConstants.textSecondaryColor(context),
                  fontSize: 13,
                ),
              ),
              value: _lockScreenEnabled,
              onChanged: _lockBusy ? null : _setLockScreen,
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: textColor,
                side: BorderSide(color: AppConstants.borderColor(context)),
                minimumSize: const Size.fromHeight(48),
                shape: const StadiumBorder(),
              ),
              onPressed: () => showCrmConnectSheet(context),
              icon: Icon(Icons.hub_outlined, color: textColor),
              label: const Text('Connect to CRM'),
            ),
            const SizedBox(height: 28),
            _TextLink(label: 'Support', url: AppConstants.supportUrl),
            _TextLink(label: 'Privacy', url: AppConstants.privacyUrl),
            _TextLink(
              label: 'Delete account online',
              url: AppConstants.deleteAccountUrl,
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: textColor,
                side: BorderSide(color: AppConstants.borderColor(context)),
                minimumSize: const Size.fromHeight(48),
                shape: const StadiumBorder(),
              ),
              onPressed: widget.onLogout,
              icon: TapIcon(lucide.logout, color: textColor),
              label: const Text('Log out'),
            ),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: const Color(0xFFEF4444),
                side: const BorderSide(color: Color(0xFFEF4444)),
                minimumSize: const Size.fromHeight(48),
                shape: const StadiumBorder(),
              ),
              onPressed: _deleteBusy ? null : _deleteAccount,
              icon: const Icon(Icons.delete_outline, color: Color(0xFFEF4444)),
              label: Text(_deleteBusy ? 'Deleting…' : 'Delete account'),
            ),
          ],
        ),
      ),
    );
  }

  Future<void> _editProfile(BuildContext context, ProfileData profile) async {
    final result = await showCardEditorSheet(
      context,
      profile: profile,
      mode: CardEditorMode.edit,
    );
    if (result?.profile != null) {
      widget.onProfileUpdated?.call(result!.profile!);
    }
  }
}

class _SettingsAvatar extends StatelessWidget {
  const _SettingsAvatar({required this.profile});

  final ProfileData profile;

  @override
  Widget build(BuildContext context) {
    final local = profile.localImagePath;
    ImageProvider? image;
    if (local != null && local.isNotEmpty && File(local).existsSync()) {
      image = FileImage(File(local));
    } else if (profile.profileImageUrl != null &&
        profile.profileImageUrl!.isNotEmpty) {
      image = NetworkImage(profile.profileImageUrl!);
    }
    return CircleAvatar(
      radius: 28,
      backgroundColor: AppConstants.btnSecondary,
      backgroundImage: image,
      child: image == null
          ? const TapIcon(lucide.user, color: Colors.white)
          : null,
    );
  }
}

class _TextLink extends StatelessWidget {
  const _TextLink({required this.label, required this.url});

  final String label;
  final String url;

  @override
  Widget build(BuildContext context) {
    return Align(
      alignment: Alignment.centerLeft,
      child: TextButton(
        onPressed: () => launchUrl(
          Uri.parse(url),
          mode: LaunchMode.externalApplication,
        ),
        child: Text(label, style: const TextStyle(color: AppConstants.textSecondary)),
      ),
    );
  }
}
