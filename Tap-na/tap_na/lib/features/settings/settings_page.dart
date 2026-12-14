import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_lucide_animated/flutter_lucide_animated.dart' as lucide;
import 'package:url_launcher/url_launcher.dart';

import '../../core/app_constants.dart';
import '../../core/tap_icon.dart';
import '../../core/models/profile_data.dart';
import '../home/card_editor_sheet.dart';
import '../widget/pin_widget.dart';
import '../widget/widget_previews.dart';

class SettingsPage extends StatelessWidget {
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
  Widget build(BuildContext context) {
    final textColor = AppConstants.textColor(context);
    final isDark = AppConstants.isDark(context);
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
            const SizedBox(height: 4),
            const Text(
              'Pin a 2x2 QR or a 4x2 card. These are the only widget sizes.',
              style: TextStyle(color: AppConstants.textSecondary, fontSize: 13),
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
            const SizedBox(height: 28),
            _TextLink(label: 'Support', url: AppConstants.supportUrl),
            _TextLink(label: 'Privacy', url: AppConstants.privacyUrl),
            const SizedBox(height: 12),
            OutlinedButton.icon(
              style: OutlinedButton.styleFrom(
                foregroundColor: textColor,
                side: BorderSide(color: AppConstants.borderColor(context)),
                minimumSize: const Size.fromHeight(48),
                shape: const StadiumBorder(),
              ),
              onPressed: onLogout,
              icon: TapIcon(lucide.logout, color: textColor),
              label: const Text('Log out'),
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
      onProfileUpdated?.call(result!.profile!);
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
