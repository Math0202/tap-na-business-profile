import 'dart:io';

import 'package:flutter/services.dart';
import 'package:permission_handler/permission_handler.dart';

import '../models/profile_data.dart';

class LockScreenQrService {
  LockScreenQrService._();
  static final LockScreenQrService instance = LockScreenQrService._();

  static const _channel = MethodChannel('com.tapna.app/lock_qr');
  bool _active = false;

  Future<bool> ensurePermission() async {
    if (!Platform.isAndroid) return false;
    final status = await Permission.notification.status;
    if (status.isGranted || status.isLimited) return true;
    final next = await Permission.notification.request();
    return next.isGranted || next.isLimited;
  }

  Future<void> show(ProfileData profile) async {
    if (!Platform.isAndroid) return;
    _active = true;
    final allowed = await ensurePermission();
    if (!allowed) return;
    try {
      await _channel.invokeMethod<void>('show', {
        'name': profile.safeName,
        'title': profile.title,
        'company': profile.company,
      });
    } catch (_) {}
  }

  Future<void> refresh(ProfileData profile) async {
    if (!_active) return;
    await show(profile);
  }

  Future<void> refreshQr() async {
    if (!_active || !Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<void>('refresh');
    } catch (_) {}
  }

  Future<void> hide() async {
    _active = false;
    if (!Platform.isAndroid) return;
    try {
      await _channel.invokeMethod<void>('hide');
    } catch (_) {}
  }
}
