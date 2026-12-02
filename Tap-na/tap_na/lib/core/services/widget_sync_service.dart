import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:home_widget/home_widget.dart';
import 'package:qr_flutter/qr_flutter.dart';

import '../app_constants.dart';
import '../models/profile_data.dart';
import '../models/vcard.dart';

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

      final onlineUrl = profile.publicProfileUrl.trim();
      if (onlineUrl.isNotEmpty) {
        // Modest size: RemoteViews reject oversized bitmaps on many phones.
        await HomeWidget.renderFlutterWidget(
          _QrPlate(data: onlineUrl, wifiOn: true),
          key: 'widget_qr_online',
          logicalSize: const Size(384, 384),
        );
        await HomeWidget.renderFlutterWidget(
          _QrPlate(data: onlineUrl, wifiOn: true),
          key: 'widget_qr',
          logicalSize: const Size(384, 384),
        );
      }

      final vcard = buildShareVcard(profile).trim();
      if (vcard.isNotEmpty) {
        await HomeWidget.renderFlutterWidget(
          _QrPlate(data: vcard, wifiOn: false),
          key: 'widget_qr_offline',
          logicalSize: const Size(384, 384),
        );
      }

      final avatar = profile.localImagePath;
      if (avatar != null && File(avatar).existsSync()) {
        await _renderAvatar(avatar);
      }

      await _updateAll();
    } catch (_) {}
  }

  Future<void> clear() async {
    try {
      await HomeWidget.saveWidgetData<String>('widget_name', '');
      await HomeWidget.saveWidgetData<String>('widget_title', '');
      await HomeWidget.saveWidgetData<String>('widget_company', '');
      await HomeWidget.saveWidgetData<String>('widget_url', '');
      await _updateAll();
    } catch (_) {}
  }

  Future<void> _renderAvatar(String path) async {
    final bytes = await File(path).readAsBytes();
    if (bytes.isEmpty) return;
    final codec = await ui.instantiateImageCodec(
      bytes,
      targetWidth: 96,
      targetHeight: 96,
    );
    final frame = await codec.getNextFrame();
    try {
      await HomeWidget.renderFlutterWidget(
        SizedBox(
          width: 96,
          height: 96,
          child: ClipOval(
            child: RawImage(
              image: frame.image,
              fit: BoxFit.cover,
              width: 96,
              height: 96,
            ),
          ),
        ),
        key: 'widget_avatar',
        logicalSize: const Size(96, 96),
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
  const _QrPlate({required this.data, required this.wifiOn});

  final String data;
  final bool wifiOn;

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
            child: Padding(
              padding: const EdgeInsets.all(16),
              child: Stack(
                alignment: Alignment.center,
                children: [
                  QrImageView(
                    data: data,
                    size: 336,
                    padding: EdgeInsets.zero,
                    backgroundColor: Colors.white,
                    errorCorrectionLevel: QrErrorCorrectLevel.H,
                    eyeStyle: const QrEyeStyle(
                      eyeShape: QrEyeShape.square,
                      color: Colors.black,
                    ),
                    dataModuleStyle: const QrDataModuleStyle(
                      dataModuleShape: QrDataModuleShape.square,
                      color: Colors.black,
                    ),
                  ),
                  Container(
                    width: 52,
                    height: 52,
                    decoration: const BoxDecoration(
                      color: Colors.white,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      wifiOn ? Icons.wifi : Icons.wifi_off,
                      color: Colors.black,
                      size: 28,
                    ),
                  ),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }
}
