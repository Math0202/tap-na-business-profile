import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:home_widget/home_widget.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../app_constants.dart';
import '../models/profile_data.dart';
import '../models/vcard.dart';
import 'lock_screen_qr_service.dart';

class WidgetSyncService {
  Future<void> configure() async {
    try {
      await HomeWidget.setAppGroupId(AppConstants.appGroupId);
    } catch (_) {}
  }

  Future<void> sync(ProfileData profile) async {
    try {
      await configure();
      await HomeWidget.saveWidgetData<String>('widget_name', profile.safeName);
      await HomeWidget.saveWidgetData<String>('widget_title', profile.title);
      await HomeWidget.saveWidgetData<String>(
        'widget_company',
        profile.company,
      );
      await HomeWidget.saveWidgetData<String>(
        'widget_url',
        profile.publicProfileUrl,
      );

      final url = profile.publicProfileUrl.trim();
      // Always rewrite QR plates so a previous tenant's bitmap cannot linger.
      final onlinePlate = _QrPlate(data: url, centerIcon: Icons.wifi);
      await HomeWidget.renderFlutterWidget(
        onlinePlate,
        key: 'widget_qr_online',
        logicalSize: const Size(384, 384),
      );
      await HomeWidget.renderFlutterWidget(
        onlinePlate,
        key: 'widget_qr',
        logicalSize: const Size(384, 384),
      );

      final vcard = buildShareVcard(profile).trim();
      await HomeWidget.renderFlutterWidget(
        _QrPlate(data: vcard, centerIcon: Icons.wifi_off),
        key: 'widget_qr_offline',
        logicalSize: const Size(384, 384),
      );

      final avatar = profile.localImagePath;
      if (avatar != null && File(avatar).existsSync()) {
        await _renderAvatar(avatar);
      } else {
        await HomeWidget.saveWidgetData<String>('widget_avatar', '');
      }

      await _updateAll();
      await LockScreenQrService.instance.refreshQr();
    } catch (_) {}
  }

  Future<void> clear() async {
    try {
      await HomeWidget.saveWidgetData<String>('widget_name', '');
      await HomeWidget.saveWidgetData<String>('widget_title', '');
      await HomeWidget.saveWidgetData<String>('widget_company', '');
      await HomeWidget.saveWidgetData<String>('widget_url', '');
      await HomeWidget.saveWidgetData<String>('widget_qr', '');
      await HomeWidget.saveWidgetData<String>('widget_qr_online', '');
      await HomeWidget.saveWidgetData<String>('widget_qr_offline', '');
      await HomeWidget.saveWidgetData<String>('widget_avatar', '');
      await _updateAll();
    } catch (_) {}
  }

  Future<void> _renderAvatar(String path) async {
    final bytes = await File(path).readAsBytes();
    if (bytes.isEmpty) return;
    final codec = await ui.instantiateImageCodec(
      bytes,
      targetWidth: 160,
      targetHeight: 160,
    );
    final frame = await codec.getNextFrame();
    try {
      await HomeWidget.renderFlutterWidget(
        SizedBox(
          width: 160,
          height: 160,
          child: ClipOval(
            child: RawImage(
              image: frame.image,
              fit: BoxFit.cover,
              width: 160,
              height: 160,
            ),
          ),
        ),
        key: 'widget_avatar',
        logicalSize: const Size(160, 160),
      );
    } finally {
      frame.image.dispose();
    }
  }

  Future<void> _updateAll() async {
    for (final name in AppConstants.androidWidgetNames) {
      try {
        await HomeWidget.updateWidget(
          name: name,
          androidName: name,
          iOSName: name,
          qualifiedAndroidName: '${AppConstants.androidApplicationId}.$name',
        );
      } catch (_) {}
    }
  }
}

class _QrPlate extends StatelessWidget {
  const _QrPlate({required this.data, required this.centerIcon});

  final String data;
  final IconData centerIcon;

  @override
  Widget build(BuildContext context) {
    // Match widget panel (#2A2A2A) so QR sits cleanly in the unified card.
    return ColoredBox(
      color: const Color(0xFF2A2A2A),
      child: Padding(
        padding: const EdgeInsets.all(4),
        child: ClipRRect(
          borderRadius: BorderRadius.circular(16),
          child: ColoredBox(
            color: Colors.white,
            child: Stack(
              alignment: Alignment.center,
              children: [
                Padding(
                  padding: const EdgeInsets.all(16),
                  child: data.isEmpty
                      ? const SizedBox.expand()
                      : QrImageView(
                          data: data,
                          size: 336,
                          padding: EdgeInsets.zero,
                          backgroundColor: Colors.white,
                          errorCorrectionLevel: QrErrorCorrectLevel.H,
                          // Match digital business card: circular eyes + dots.
                          eyeStyle: const QrEyeStyle(
                            eyeShape: QrEyeShape.circle,
                            color: Colors.black,
                          ),
                          dataModuleStyle: const QrDataModuleStyle(
                            dataModuleShape: QrDataModuleShape.circle,
                            color: Colors.black,
                          ),
                        ),
                ),
                Container(
                  width: 56,
                  height: 56,
                  decoration: BoxDecoration(
                    color: Colors.white,
                    borderRadius: BorderRadius.circular(12),
                  ),
                  alignment: Alignment.center,
                  child: Icon(centerIcon, color: Colors.black, size: 30),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
