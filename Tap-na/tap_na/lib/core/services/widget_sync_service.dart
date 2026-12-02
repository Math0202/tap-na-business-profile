import 'dart:io';
import 'dart:ui' as ui;

import 'package:flutter/material.dart';
import 'package:home_widget/home_widget.dart';
import 'package:http/http.dart' as http;
import 'package:path_provider/path_provider.dart';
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
        await HomeWidget.renderFlutterWidget(
          _QrPlate(data: onlineUrl, online: true),
          key: 'widget_qr_online',
          logicalSize: const Size(384, 384),
        );
        // Legacy key for any leftover consumers.
        await HomeWidget.renderFlutterWidget(
          _QrPlate(data: onlineUrl, online: true),
          key: 'widget_qr',
          logicalSize: const Size(384, 384),
        );
      }

      final offlinePayload = buildShareVcard(profile).trim();
      if (offlinePayload.isNotEmpty) {
        await HomeWidget.renderFlutterWidget(
          _QrPlate(data: offlinePayload, online: false),
          key: 'widget_qr_offline',
          logicalSize: const Size(384, 384),
        );
      }

      final avatar = profile.localImagePath;
      if (avatar != null && File(avatar).existsSync()) {
        await _renderAvatar(avatar);
      }

      await _renderLogo(profile);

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

  Future<void> _renderLogo(ProfileData profile) async {
    final cached = await _cachedLogoPath();
    final path = cached ?? await _downloadFallbackLogo();
    if (path == null || !File(path).existsSync()) return;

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
          child: DecoratedBox(
            decoration: BoxDecoration(
              color: Colors.white,
              borderRadius: BorderRadius.circular(24),
            ),
            child: Padding(
              padding: const EdgeInsets.all(12),
              child: RawImage(
                image: frame.image,
                fit: BoxFit.contain,
                width: 136,
                height: 136,
              ),
            ),
          ),
        ),
        key: 'widget_logo',
        logicalSize: const Size(160, 160),
      );
    } finally {
      frame.image.dispose();
    }
  }

  Future<String?> _cachedLogoPath() async {
    try {
      final directory = await getApplicationDocumentsDirectory();
      final file = File('${directory.path}/tapna_logo.bin');
      if (file.existsSync() && await file.length() > 0) return file.path;
    } catch (_) {}
    return null;
  }

  Future<String?> _downloadFallbackLogo() async {
    try {
      final response = await http.get(Uri.parse(AppConstants.logoUrl));
      if (response.statusCode != 200 || response.bodyBytes.isEmpty) return null;
      final directory = await getApplicationDocumentsDirectory();
      final file = File('${directory.path}/tapna_logo.bin');
      await file.writeAsBytes(response.bodyBytes);
      return file.path;
    } catch (_) {
      return null;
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
  const _QrPlate({required this.data, required this.online});

  final String data;
  final bool online;

  @override
  Widget build(BuildContext context) {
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
                    width: 56,
                    height: 56,
                    decoration: const BoxDecoration(
                      color: Colors.white,
                      shape: BoxShape.circle,
                    ),
                    child: Icon(
                      online ? Icons.wifi : Icons.wifi_off,
                      color: Colors.black,
                      size: 30,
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
