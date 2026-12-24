import 'dart:async';

import 'package:flutter/services.dart';

class DeepLinkService {
  DeepLinkService._();
  static final DeepLinkService instance = DeepLinkService._();

  static const _channel = MethodChannel('com.tapna.app/links');
  final _controller = StreamController<Uri>.broadcast();
  bool _started = false;

  Stream<Uri> get stream => _controller.stream;

  Future<void> start() async {
    if (_started) return;
    _started = true;
    _channel.setMethodCallHandler((call) async {
      if (call.method == 'onLink') {
        final raw = '${call.arguments ?? ''}'.trim();
        final uri = Uri.tryParse(raw);
        if (uri != null) _controller.add(uri);
      }
    });
  }

  Future<Uri?> initialLink() async {
    try {
      final raw = await _channel.invokeMethod<String>('getInitialLink');
      if (raw == null || raw.trim().isEmpty) return null;
      return Uri.tryParse(raw.trim());
    } catch (_) {
      return null;
    }
  }

  static String? badgeSlugFrom(Uri uri) {
    final host = uri.host.toLowerCase();
    if (host == 'app.tapnam.com' &&
        uri.pathSegments.length >= 2 &&
        uri.pathSegments.first == 'c') {
      return uri.pathSegments[1];
    }
    if (uri.scheme == 'tapna' && uri.host == 'badge' && uri.pathSegments.isNotEmpty) {
      return uri.pathSegments.first;
    }
    return null;
  }

  /// Card or app-profile slug that should open a mutual lead exchange.
  static String? exchangeSlugFrom(Uri uri) {
    if (uri.pathSegments.length < 2) return null;
    final host = uri.host.toLowerCase();
    final kind = uri.pathSegments.first;
    final slug = uri.pathSegments[1].trim();
    if (slug.isEmpty) return null;
    if ((host == 'tapnam.com' || host == 'www.tapnam.com') &&
        kind == 'c' &&
        slug.length == 6) {
      return slug;
    }
    if (host == 'app.tapnam.com' && kind == 'p' && slug.length >= 12) {
      return slug;
    }
    return null;
  }

  static String? exchangeSlugFromRaw(String raw) {
    final uri = Uri.tryParse(raw.trim());
    if (uri == null) return null;
    return exchangeSlugFrom(uri);
  }

  /// AppShell tab for lock-screen / widget shortcuts, or null if this is not one.
  static int? shellTabFrom(Uri uri) {
    if (uri.scheme != 'tapna') return null;
    switch (uri.host.toLowerCase()) {
      case 'scan':
        return 1;
      case 'leads':
        return 4;
      default:
        return null;
    }
  }
}
