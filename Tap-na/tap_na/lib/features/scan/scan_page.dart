import 'dart:async';
import 'dart:convert';
import 'dart:io';
import 'dart:math' as math;
import 'dart:ui';

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:image_picker/image_picker.dart';
import 'package:flutter_lucide_animated/flutter_lucide_animated.dart' as lucide;
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/app_constants.dart';
import '../../core/app_overlays.dart';
import '../../core/tap_icon.dart';
import '../contacts/contact_media.dart';
import '../contacts/contact_store.dart';
import '../contacts/contacts_api.dart';
import '../contacts/lead_exchange.dart';
import '../contacts/saved_contact.dart';
import '../events/badge_open_page.dart';
import '../../core/services/deep_link_service.dart';

enum ScanMode { qr, card, badge }

class ScanPage extends StatefulWidget {
  const ScanPage({super.key, required this.onBack, this.onContactSaved});

  final VoidCallback onBack;
  final ValueChanged<SavedContact>? onContactSaved;

  @override
  State<ScanPage> createState() => _ScanPageState();
}

class _ScanPageState extends State<ScanPage> {
  static final _picker = ImagePicker();

  ScanMode _mode = ScanMode.card;
  MobileScannerController? _scanner;
  CameraController? _camera;
  int _ticket = 0;
  bool _handling = false;
  bool _busy = false;
  bool _switching = false;
  bool _picking = false;
  bool _torch = false;
  String? _error;
  String? _scanPreviewPath;

  @override
  void initState() {
    super.initState();
    _openCamera();
  }

  @override
  void dispose() {
    _ticket++;
    _scanner?.dispose();
    _camera?.dispose();
    super.dispose();
  }

  Widget _controlsBar({required bool overlay}) {
    return Container(
      color: overlay ? Colors.black.withValues(alpha: 0.55) : AppConstants.bg,
      padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          _ModeToggle(
            mode: _mode,
            enabled: !_busy && !_picking,
            onChanged: _setMode,
          ),
          const SizedBox(height: 12),
          Row(
            mainAxisAlignment: MainAxisAlignment.spaceEvenly,
            children: [
              _RoundControl(
                iconData: Icons.photo_library_rounded,
                enabled: _mode != ScanMode.qr && !_busy && !_picking && !_switching,
                onPressed: _mode == ScanMode.qr || _busy || _picking || _switching
                    ? null
                    : _pickGallery,
              ),
              _Shutter(
                busy: _busy || _switching,
                enabled: _mode != ScanMode.qr && !_picking && !_switching,
                onPressed: _mode == ScanMode.qr || _picking || _switching
                    ? null
                    : _capture,
              ),
              _RoundControl(
                lucideIcon: _torch ? lucide.zap : lucide.zap_off,
                enabled: _torchReady,
                onPressed: _torchReady ? _toggleTorch : null,
              ),
            ],
          ),
        ],
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final badgeFullBleed = _mode == ScanMode.badge;
    return Scaffold(
      backgroundColor: Colors.black,
      body: Stack(
        fit: StackFit.expand,
        children: [
          SafeArea(
            bottom: !badgeFullBleed,
            child: badgeFullBleed
            ? Stack(
                fit: StackFit.expand,
                children: [
                  _preview(),
                  _ScanOverlay(mode: _mode),
                  Positioned(
                    left: 12,
                    top: 12,
                    child: _RoundControl(
                      lucideIcon: lucide.arrow_left,
                      onPressed: widget.onBack,
                    ),
                  ),
                  if (_error != null)
                    Center(
                      child: Padding(
                        padding: const EdgeInsets.all(32),
                        child: Column(
                          mainAxisSize: MainAxisSize.min,
                          children: [
                            Text(
                              _error!,
                              textAlign: TextAlign.center,
                              style: const TextStyle(color: Colors.white),
                            ),
                            const SizedBox(height: 12),
                            TextButton(
                              onPressed: _openCamera,
                              child: const Text('Try again'),
                            ),
                          ],
                        ),
                      ),
                    ),
                  Positioned(
                    left: 0,
                    right: 0,
                    bottom: 0,
                    child: SafeArea(top: false, child: _controlsBar(overlay: true)),
                  ),
                ],
              )
            : Column(
                children: [
                  Expanded(
                    child: Stack(
                      fit: StackFit.expand,
                      children: [
                        _preview(),
                        _ScanOverlay(mode: _mode),
                        Positioned(
                          left: 12,
                          top: 12,
                          child: _RoundControl(
                            lucideIcon: lucide.arrow_left,
                            onPressed: widget.onBack,
                          ),
                        ),
                        if (_error != null)
                          Center(
                            child: Padding(
                              padding: const EdgeInsets.all(32),
                              child: Column(
                                mainAxisSize: MainAxisSize.min,
                                children: [
                                  Text(
                                    _error!,
                                    textAlign: TextAlign.center,
                                    style: const TextStyle(color: Colors.white),
                                  ),
                                  const SizedBox(height: 12),
                                  TextButton(
                                    onPressed: _openCamera,
                                    child: const Text('Try again'),
                                  ),
                                ],
                              ),
                            ),
                          ),
                      ],
                    ),
                  ),
                  _controlsBar(overlay: false),
                ],
              ),
          ),
          if (_busy && _scanPreviewPath != null)
            Positioned.fill(
              child: _ScanningCardView(path: _scanPreviewPath!),
            ),
        ],
      ),
    );
  }

  Widget _preview() {
    if (_switching) return const ColoredBox(color: Colors.black);
    final scanner = _scanner;
    final camera = _camera;
    final cameraReady = camera != null && camera.value.isInitialized;
    if (_mode == ScanMode.qr && scanner != null) {
      return MobileScanner(controller: scanner, onDetect: _onDetect);
    }
    if (_mode != ScanMode.qr && cameraReady) {
      return CameraPreview(camera);
    }
    return const ColoredBox(color: Colors.black);
  }

  Future<void> _setMode(ScanMode mode) async {
    if (_mode == mode || _busy || _picking) return;
    final previous = _mode;
    setState(() {
      _mode = mode;
      _torch = false;
      _error = null;
    });
    final stayOnCamera = previous != ScanMode.qr && mode != ScanMode.qr;
    final cameraLive = _camera != null && _camera!.value.isInitialized;
    if (stayOnCamera && cameraLive) {
      try {
        await _camera!.setFlashMode(FlashMode.off);
      } catch (_) {}
      return;
    }
    await _openCamera();
  }

  Future<void> _openCamera() async {
    final ticket = ++_ticket;
    final previousScanner = _scanner;
    final previousCamera = _camera;
    if (mounted) {
      setState(() {
        _switching = true;
        _scanner = null;
        _camera = null;
        _error = null;
      });
    } else {
      _scanner = null;
      _camera = null;
    }
    try {
      await previousScanner?.stop();
    } catch (_) {}
    try {
      await previousScanner?.dispose();
    } catch (_) {}
    try {
      await previousCamera?.dispose();
    } catch (_) {}
    await Future<void>.delayed(const Duration(milliseconds: 120));
    if (!mounted || ticket != _ticket) return;

    final permission = await Permission.camera.request();
    if (!mounted || ticket != _ticket) return;
    if (!permission.isGranted) {
      setState(() {
        _error = 'Allow camera access to scan.';
        _switching = false;
      });
      return;
    }

    try {
      if (_mode == ScanMode.qr) {
        final scanner = MobileScannerController(
          detectionSpeed: DetectionSpeed.noDuplicates,
          facing: CameraFacing.back,
        );
        if (!mounted || ticket != _ticket) {
          await scanner.dispose();
          return;
        }
        setState(() {
          _scanner = scanner;
          _error = null;
          _switching = false;
        });
        return;
      }

      final cameras = await availableCameras();
      if (!mounted || ticket != _ticket) return;
      if (cameras.isEmpty) {
        setState(() {
          _error = 'No camera found on this device.';
          _switching = false;
        });
        return;
      }
      final back = cameras.cast<CameraDescription?>().firstWhere(
        (camera) => camera?.lensDirection == CameraLensDirection.back,
        orElse: () => cameras.first,
      );
      if (back == null) {
        setState(() {
          _error = 'No camera found on this device.';
          _switching = false;
        });
        return;
      }
      final controller = CameraController(
        back,
        ResolutionPreset.medium,
        enableAudio: false,
      );
      await controller.initialize();
      if (!mounted || ticket != _ticket) {
        await controller.dispose();
        return;
      }
      setState(() {
        _camera = controller;
        _error = null;
        _switching = false;
      });
    } catch (_) {
      if (!mounted || ticket != _ticket) return;
      setState(() {
        _error = 'Could not open the camera.';
        _switching = false;
      });
    }
  }

  Future<void> _onDetect(BarcodeCapture capture) async {
    if (_handling || _mode != ScanMode.qr) return;
    final raw = capture.barcodes.isEmpty
        ? null
        : capture.barcodes.first.rawValue?.trim();
    if (raw == null || raw.isEmpty) return;
    _handling = true;
    try {
      await _scanner?.stop();
      if (!mounted) return;
      final badgeUri = Uri.tryParse(raw);
      final badgeSlug =
          badgeUri == null ? null : DeepLinkService.badgeSlugFrom(badgeUri);
      if (badgeSlug != null && badgeSlug.isNotEmpty) {
        await Navigator.of(context, rootNavigator: true).push(
          MaterialPageRoute<void>(
            builder: (_) => BadgeOpenPage(slug: badgeSlug),
          ),
        );
        return;
      }
      final exchangeSlug = DeepLinkService.exchangeSlugFromRaw(raw);
      if (exchangeSlug != null && exchangeSlug.isNotEmpty) {
        await openLeadExchange(context, exchangeSlug, channel: 'qr');
        return;
      }
      await showModalBottomSheet<void>(
        context: context,
        useRootNavigator: true,
        isScrollControlled: true,
        backgroundColor: AppConstants.card,
        shape: const RoundedRectangleBorder(
          borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
        ),
        builder: (context) => _QrResultSheet(raw: raw),
      );
    } finally {
      _handling = false;
      if (mounted && _mode == ScanMode.qr) {
        try {
          await _scanner?.start();
        } catch (_) {}
      }
    }
  }

  Future<({String base64, String mime})> _encodeScanImage(String path) async {
    var bytes = await File(path).readAsBytes();
    var mime = path.toLowerCase().endsWith('.png') ? 'image/png' : 'image/jpeg';
    if (bytes.lengthInBytes > 1500 * 1024) {
      final codec = await instantiateImageCodec(bytes, targetWidth: 1280);
      final frame = await codec.getNextFrame();
      final png = await frame.image.toByteData(format: ImageByteFormat.png);
      frame.image.dispose();
      if (png == null) {
        throw ContactsApiException(
          'Photo is too large. Try a closer shot of the card.',
        );
      }
      bytes = png.buffer.asUint8List();
      mime = 'image/png';
    }
    if (bytes.lengthInBytes > 1500 * 1024) {
      throw ContactsApiException(
        'Photo is too large. Try a closer shot of the card.',
      );
    }
    return (base64: base64Encode(bytes), mime: mime);
  }

  Future<void> _readCardPhoto(String path) async {
    final badge = _mode == ScanMode.badge;
    setState(() {
      _busy = true;
      _scanPreviewPath = path;
    });
    var fields = const CardScanFields();
    String? hint;
    try {
      final encoded = await _encodeScanImage(path);
      fields = await ContactsApi().scanCard(
        imageBase64: encoded.base64,
        mimeType: encoded.mime,
        kind: badge ? 'event_badge' : 'business_card',
      );
      if (fields.warning.isNotEmpty) hint = fields.warning;
    } catch (err) {
      hint = err is ContactsApiException
          ? err.message
          : 'Type name and company from the photo.';
    }
    if (!mounted) return;
    setState(() {
      _busy = false;
      _scanPreviewPath = null;
    });
    final saved = await showAppModalBottomSheet<SavedContact>(
      context: context,
      isScrollControlled: true,
      backgroundColor: AppConstants.card,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.vertical(top: Radius.circular(24)),
      ),
      builder: (context) => _CardResultSheet(
        photoPath: path,
        fields: fields,
        source: badge ? 'event_badge' : 'business_card',
        hint: hint,
      ),
    );
    if (saved != null && mounted) {
      widget.onContactSaved?.call(saved);
    }
  }

  Future<void> _capture() async {
    final camera = _camera;
    if (_busy || camera == null || !camera.value.isInitialized) return;
    try {
      final shot = await camera.takePicture();
      if (!mounted) return;
      await _readCardPhoto(shot.path);
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: AppConstants.card,
          content: Text('Could not capture the photo.'),
        ),
      );
    }
  }

  bool get _torchReady {
    if (_mode == ScanMode.qr) return _scanner != null;
    final camera = _camera;
    return camera != null && camera.value.isInitialized;
  }

  Future<void> _pickGallery() async {
    if (_busy || _picking || _switching || _mode == ScanMode.qr) return;
    setState(() => _picking = true);
    try {
      try {
        await _camera?.pausePreview();
      } catch (_) {}
      final picked = await _picker.pickImage(
        source: ImageSource.gallery,
        maxWidth: 1280,
        imageQuality: 72,
      );
      if (picked == null || !mounted) return;
      await _readCardPhoto(picked.path);
    } on PlatformException catch (err) {
      if (!mounted || err.code == 'already_active') return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: AppConstants.card,
          content: Text('Could not open the gallery.'),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: AppConstants.card,
          content: Text('Could not open the gallery.'),
        ),
      );
    } finally {
      try {
        await _camera?.resumePreview();
      } catch (_) {}
      if (mounted) setState(() => _picking = false);
    }
  }

  Future<void> _toggleTorch() async {
    final next = !_torch;
    try {
      if (_mode == ScanMode.qr) {
        final scanner = _scanner;
        if (scanner == null) return;
        await scanner.toggleTorch();
      } else {
        final camera = _camera;
        if (camera == null || !camera.value.isInitialized) return;
        await camera.setFlashMode(next ? FlashMode.torch : FlashMode.off);
      }
      if (mounted) setState(() => _torch = next);
    } catch (_) {}
  }
}

class _ModeToggle extends StatelessWidget {
  const _ModeToggle({
    required this.mode,
    required this.onChanged,
    this.enabled = true,
  });

  final ScanMode mode;
  final ValueChanged<ScanMode> onChanged;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        boxShadow: const [
          BoxShadow(
            color: Color(0x30000000),
            blurRadius: 20,
            offset: Offset(0, 8),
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
              padding: const EdgeInsets.all(4),
              child: Row(
                children: [
                  _chip('QR Code', ScanMode.qr, lucide.scan_text),
                  _chip('Business Card', ScanMode.card, lucide.id_card),
                  _chip('Event Badge', ScanMode.badge, lucide.badge_alert),
                ],
              ),
            ),
          ),
        ),
      ),
    );
  }

  Widget _chip(
    String label,
    ScanMode value,
    lucide.LucideAnimatedIconData icon,
  ) {
    final selected = mode == value;
    final color = selected ? const Color(0xFF0A0A0A) : const Color(0x99000000);
    return Expanded(
      child: GestureDetector(
        behavior: HitTestBehavior.opaque,
        onTap: enabled ? () => onChanged(value) : null,
        child: AnimatedContainer(
          duration: const Duration(milliseconds: 180),
          padding: const EdgeInsets.symmetric(vertical: 8, horizontal: 2),
          decoration: BoxDecoration(
            color: selected ? const Color(0xB8FFFFFF) : Colors.transparent,
            borderRadius: BorderRadius.circular(999),
          ),
          child: Column(
            mainAxisSize: MainAxisSize.min,
            children: [
              TapIcon(
                icon,
                size: 18,
                color: color,
              ),
              const SizedBox(height: 2),
              Text(
                label,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(
                  color: color,
                  fontSize: 10.5,
                  fontWeight: FontWeight.w700,
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _Shutter extends StatelessWidget {
  const _Shutter({
    required this.busy,
    required this.enabled,
    required this.onPressed,
  });

  final bool busy;
  final bool enabled;
  final VoidCallback? onPressed;

  @override
  Widget build(BuildContext context) {
    return Opacity(
      opacity: enabled ? 1 : 0.35,
      child: Material(
        color: Colors.white,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: enabled && !busy ? onPressed : null,
          child: SizedBox(
            width: 64,
            height: 64,
            child: busy
                ? const Padding(
                    padding: EdgeInsets.all(18),
                    child: CircularProgressIndicator(
                      strokeWidth: 2,
                      color: Colors.black,
                    ),
                  )
                : Center(
                    child: Container(
                      width: 48,
                      height: 48,
                      decoration: BoxDecoration(
                        shape: BoxShape.circle,
                        border: Border.all(color: Colors.black, width: 3),
                      ),
                    ),
                  ),
          ),
        ),
      ),
    );
  }
}

class _RoundControl extends StatelessWidget {
  const _RoundControl({
    super.key,
    this.lucideIcon,
    this.iconData,
    required this.onPressed,
    this.enabled = true,
  });

  final lucide.LucideAnimatedIconData? lucideIcon;
  final IconData? iconData;
  final VoidCallback? onPressed;
  final bool enabled;

  @override
  Widget build(BuildContext context) {
    const color = Color(0xFF0A0A0A);
    Widget iconWidget;
    if (iconData != null) {
      iconWidget = Icon(iconData, color: color, size: 20);
    } else if (lucideIcon != null) {
      iconWidget = TapIcon(
        lucideIcon!,
        color: color,
        size: 20,
        onTap: enabled ? onPressed : null,
      );
    } else {
      iconWidget = const SizedBox();
    }

    return Opacity(
      opacity: enabled ? 1 : 0.35,
      child: Container(
        width: 48,
        height: 48,
        decoration: const BoxDecoration(
          shape: BoxShape.circle,
          boxShadow: [
            BoxShadow(
              color: Color(0x30000000),
              blurRadius: 16,
              offset: Offset(0, 6),
            ),
          ],
        ),
        child: ClipOval(
          child: BackdropFilter(
            filter: ImageFilter.blur(sigmaX: 18, sigmaY: 18),
            child: DecoratedBox(
              decoration: BoxDecoration(
                shape: BoxShape.circle,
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
              child: Material(
                color: Colors.transparent,
                shape: const CircleBorder(),
                child: InkWell(
                  customBorder: const CircleBorder(),
                  onTap: enabled ? onPressed : null,
                  child: Center(child: iconWidget),
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _ScanOverlay extends StatefulWidget {
  const _ScanOverlay({required this.mode});

  final ScanMode mode;

  @override
  State<_ScanOverlay> createState() => _ScanOverlayState();
}

class _ScanOverlayState extends State<_ScanOverlay>
    with SingleTickerProviderStateMixin {
  late final AnimationController _controller;
  ScanMode _from = ScanMode.qr;
  ScanMode _to = ScanMode.qr;

  @override
  void initState() {
    super.initState();
    _from = widget.mode;
    _to = widget.mode;
    _controller = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 320),
      value: 1,
    );
  }

  @override
  void didUpdateWidget(covariant _ScanOverlay oldWidget) {
    super.didUpdateWidget(oldWidget);
    if (oldWidget.mode == widget.mode) return;
    _from = oldWidget.mode;
    _to = widget.mode;
    _controller.forward(from: 0);
  }

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = Size(constraints.maxWidth, constraints.maxHeight);
        return AnimatedBuilder(
          animation: _controller,
          builder: (context, _) {
            final t = Curves.easeInOut.transform(_controller.value);
            final hole = Rect.lerp(
              _scanHole(size, _from),
              _scanHole(size, _to),
              t,
            )!;
            final cardOpacity = _to == ScanMode.card
                ? 1.0
                : (_from == ScanMode.card ? 1 - t : 0.0);
            return Stack(
              fit: StackFit.expand,
              children: [
                CustomPaint(
                  size: size,
                  painter: _FramePainter(hole: hole),
                ),
                Positioned(
                  left: 20,
                  right: 20,
                  top: widget.mode == ScanMode.badge
                      ? math.max(52.0, hole.top - 36.0)
                      : math.max(16.0, hole.top - 76.0),
                  child: Column(
                    mainAxisSize: MainAxisSize.min,
                    children: [
                      Text(
                        widget.mode == ScanMode.badge
                            ? 'Scan event badge'
                            : 'Scan contact information',
                        textAlign: TextAlign.center,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 16,
                          fontWeight: FontWeight.w700,
                          letterSpacing: 0.2,
                          shadows: [
                            Shadow(color: Colors.black54, blurRadius: 8),
                          ],
                        ),
                      ),
                      if (widget.mode != ScanMode.badge) ...[
                        const SizedBox(height: 4),
                        const Text(
                          'Capture name & Company info, we will add the info to your contacts.',
                          textAlign: TextAlign.center,
                          style: TextStyle(
                            color: Color(0xD9FFFFFF),
                            fontSize: 12,
                            fontWeight: FontWeight.w500,
                            shadows: [
                              Shadow(color: Colors.black54, blurRadius: 8),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                if (cardOpacity > 0.01)
                  Positioned.fromRect(
                    rect: hole,
                    child: IgnorePointer(
                      child: Opacity(
                        opacity: cardOpacity.clamp(0.0, 1.0),
                        child: Container(
                          padding: const EdgeInsets.all(20),
                          alignment: Alignment.center,
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            children: const [
                              Icon(
                                Icons.business_center_outlined,
                                color: Color(0x55FFFFFF),
                                size: 32,
                              ),
                              SizedBox(height: 8),
                              Text(
                                'FULL NAME',
                                style: TextStyle(
                                  color: Color(0x66FFFFFF),
                                  fontSize: 18,
                                  fontWeight: FontWeight.w800,
                                  letterSpacing: 2.0,
                                ),
                              ),
                              SizedBox(height: 4),
                              Text(
                                'COMPANY',
                                style: TextStyle(
                                  color: Color(0x44FFFFFF),
                                  fontSize: 12,
                                  fontWeight: FontWeight.w600,
                                  letterSpacing: 1.5,
                                ),
                              ),
                            ],
                          ),
                        ),
                      ),
                    ),
                  ),
              ],
            );
          },
        );
      },
    );
  }
}

Rect _scanHole(Size size, ScanMode mode) {
  final center = size.center(Offset.zero);
  switch (mode) {
    case ScanMode.qr:
      final side = math.min(size.width * 0.72, size.height * 0.62);
      return Rect.fromCenter(center: center, width: side, height: side);
    case ScanMode.card:
      var width = math.min(size.width * 0.88, size.height);
      var height = width / 1.65;
      if (height > size.height * 0.48) {
        height = size.height * 0.48;
        width = height * 1.65;
      }
      return Rect.fromCenter(center: center, width: width, height: height);
    case ScanMode.badge:
      // Maximize badge framing: nearly full-bleed with thin margins.
      final marginX = size.width * 0.03;
      final marginTop = size.height * 0.08;
      final marginBottom = size.height * 0.20;
      var width = size.width - marginX * 2;
      var height = size.height - marginTop - marginBottom;
      final maxPortrait = width * 1.7;
      if (height > maxPortrait) height = maxPortrait;
      final badgeCenter = Offset(
        center.dx,
        marginTop + height / 2,
      );
      return Rect.fromCenter(
        center: badgeCenter,
        width: width,
        height: height,
      );
  }
}

class _FramePainter extends CustomPainter {
  const _FramePainter({required this.hole});

  final Rect hole;

  @override
  void paint(Canvas canvas, Size size) {
    const radius = 18.0;
    final full = Path()..addRect(Offset.zero & size);
    final opening = Path()
      ..addRRect(RRect.fromRectAndRadius(hole, const Radius.circular(radius)));
    final dim = Path.combine(PathOperation.difference, full, opening);
    canvas.drawPath(dim, Paint()..color = const Color(0x99000000));

    final corner = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3.5
      ..strokeCap = StrokeCap.round;
    const arm = 18.0;
    final r = hole;
    final path = Path()
      // Top-Left corner
      ..moveTo(r.left, r.top + radius + arm)
      ..lineTo(r.left, r.top + radius)
      ..arcToPoint(
        Offset(r.left + radius, r.top),
        radius: const Radius.circular(radius),
      )
      ..lineTo(r.left + radius + arm, r.top)
      // Top-Right corner
      ..moveTo(r.right - radius - arm, r.top)
      ..lineTo(r.right - radius, r.top)
      ..arcToPoint(
        Offset(r.right, r.top + radius),
        radius: const Radius.circular(radius),
      )
      ..lineTo(r.right, r.top + radius + arm)
      // Bottom-Right corner
      ..moveTo(r.right, r.bottom - radius - arm)
      ..lineTo(r.right, r.bottom - radius)
      ..arcToPoint(
        Offset(r.right - radius, r.bottom),
        radius: const Radius.circular(radius),
      )
      ..lineTo(r.right - radius - arm, r.bottom)
      // Bottom-Left corner
      ..moveTo(r.left + radius + arm, r.bottom)
      ..lineTo(r.left + radius, r.bottom)
      ..arcToPoint(
        Offset(r.left, r.bottom - radius),
        radius: const Radius.circular(radius),
      )
      ..lineTo(r.left, r.bottom - radius - arm);

    canvas.drawPath(path, corner);
  }

  @override
  bool shouldRepaint(covariant _FramePainter oldDelegate) {
    return oldDelegate.hole != hole;
  }
}

class _QrResultSheet extends StatefulWidget {
  const _QrResultSheet({required this.raw});

  final String raw;

  @override
  State<_QrResultSheet> createState() => _QrResultSheetState();
}

class _QrResultSheetState extends State<_QrResultSheet> {
  bool _opened = false;

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      unawaited(_maybeAutoOpen());
    });
  }

  Future<void> _maybeAutoOpen() async {
    final payload = parseQrPayload(widget.raw);
    if (!payload.isLaunchable || payload.uri == null || _opened) return;
    // Auto-open launchable non-vCard payloads in the matching app.
    if (payload.isVcard) return;
    _opened = true;
    try {
      if (await canLaunchUrl(payload.uri!)) {
        await launchUrl(payload.uri!, mode: LaunchMode.externalApplication);
      }
    } catch (_) {}
  }

  Future<void> _open(Uri uri) async {
    try {
      if (await canLaunchUrl(uri)) {
        await launchUrl(uri, mode: LaunchMode.externalApplication);
      }
    } catch (_) {}
  }

  @override
  Widget build(BuildContext context) {
    final payload = parseQrPayload(widget.raw);
    final summary = payload.isVcard
        ? [
            if (payload.name.isNotEmpty) payload.name,
            if (payload.title.isNotEmpty) payload.title,
            if (payload.company.isNotEmpty) payload.company,
            if (payload.phone.isNotEmpty) payload.phone,
            if (payload.email.isNotEmpty) payload.email,
          ].join('\n')
        : payload.raw;
    final showSave = payload.isVcard ||
        (!payload.isLaunchable && payload.raw.trim().isNotEmpty) ||
        payload.name.trim().isNotEmpty;

    return Padding(
      padding: const EdgeInsets.fromLTRB(20, 20, 20, 28),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          const Text(
            'Scanned QR',
            style: TextStyle(
              color: Colors.white,
              fontSize: 18,
              fontWeight: FontWeight.w700,
            ),
          ),
          const SizedBox(height: 12),
          ConstrainedBox(
            constraints: const BoxConstraints(maxHeight: 180),
            child: SingleChildScrollView(
              child: Text(
                summary.isEmpty ? payload.raw : summary,
                style: const TextStyle(color: AppConstants.textSecondary),
              ),
            ),
          ),
          const SizedBox(height: 16),
          if (payload.isLaunchable && payload.uri != null)
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: AppConstants.btnSecondary,
                foregroundColor: Colors.white,
                shape: const StadiumBorder(),
              ),
              onPressed: () => _open(payload.uri!),
              child: const Text('Open'),
            ),
          if (showSave) ...[
            const SizedBox(height: 8),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: Colors.white,
                foregroundColor: Colors.black,
                shape: const StadiumBorder(),
              ),
              onPressed: () async {
                final name = payload.name.trim().isEmpty
                    ? 'Scanned QR'
                    : payload.name.trim();
                await ContactStore.instance.create(
                  source: 'qr',
                  name: name,
                  phone: payload.phone,
                  email: payload.email,
                  company: payload.company,
                  title: payload.title,
                  note: payload.isVcard ? '' : payload.note,
                );
                if (context.mounted) Navigator.pop(context);
              },
              child: const Text('Save to Leads'),
            ),
          ],
        ],
      ),
    );
  }
}

class _ScanningCardView extends StatelessWidget {
  const _ScanningCardView({required this.path});

  final String path;

  @override
  Widget build(BuildContext context) {
    return ColoredBox(
      color: Colors.black,
      child: Stack(
        fit: StackFit.expand,
        children: [
          Image.file(File(path), fit: BoxFit.contain),
          const ColoredBox(color: Color(0x99000000)),
          const SafeArea(
            child: Center(
              child: Column(
                mainAxisSize: MainAxisSize.min,
                children: [
                  SizedBox(
                    width: 36,
                    height: 36,
                    child: CircularProgressIndicator(
                      strokeWidth: 3,
                      color: Colors.white,
                    ),
                  ),
                  SizedBox(height: 16),
                  Text(
                    'Scanning card',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 20,
                      fontWeight: FontWeight.w800,
                    ),
                  ),
                  SizedBox(height: 6),
                  Text(
                    'Reading name, company, and contact details…',
                    textAlign: TextAlign.center,
                    style: TextStyle(color: Color(0xFFD4D4D8)),
                  ),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _CardResultSheet extends StatefulWidget {
  const _CardResultSheet({
    required this.photoPath,
    required this.fields,
    required this.source,
    this.hint,
  });

  final String photoPath;
  final CardScanFields fields;
  final String source;
  final String? hint;

  @override
  State<_CardResultSheet> createState() => _CardResultSheetState();
}

class _CardResultSheetState extends State<_CardResultSheet> {
  late final TextEditingController _name;
  late final TextEditingController _company;
  late final TextEditingController _title;
  late final TextEditingController _phone;
  late final TextEditingController _email;
  late final TextEditingController _website;
  late final TextEditingController _location;
  bool _saving = false;
  String? _error;

  @override
  void initState() {
    super.initState();
    final fields = widget.fields;
    _name = TextEditingController(text: fields.name);
    _company = TextEditingController(text: fields.company);
    _title = TextEditingController(text: fields.title);
    _phone = TextEditingController(text: fields.phone);
    _email = TextEditingController(text: fields.email);
    _website = TextEditingController(text: fields.website);
    _location = TextEditingController(text: fields.location);
  }

  @override
  void dispose() {
    _name.dispose();
    _company.dispose();
    _title.dispose();
    _phone.dispose();
    _email.dispose();
    _website.dispose();
    _location.dispose();
    super.dispose();
  }

  Future<void> _confirm() async {
    final name = _name.text.trim();
    final company = _company.text.trim();
    if (name.isEmpty || company.isEmpty) {
      setState(() => _error = 'Name and company are required.');
      return;
    }
    setState(() {
      _saving = true;
      _error = null;
    });
    try {
      final contact = await ContactStore.instance.create(
        source: widget.source,
        name: name,
        company: company,
        title: _title.text.trim(),
        phone: _phone.text.trim(),
        email: _email.text.trim(),
        website: _website.text.trim(),
        location: _location.text.trim(),
        cardImagePath: widget.photoPath,
        enrichmentStatus: 'enriching',
        enrichmentStage: 'Starting…',
      );
      unawaited(() async {
        try {
          final ocrParts = [
            widget.fields.ocrRaw.trim(),
            if (widget.fields.ambiguousNotes.trim().isNotEmpty)
              'ambiguousNotes: ${widget.fields.ambiguousNotes.trim()}',
          ].where((p) => p.isNotEmpty);
          final snap = await ContactsApi().enrich(
            id: contact.id,
            name: contact.name,
            company: contact.company,
            phone: contact.phone,
            email: contact.email,
            country: contact.country,
            title: contact.title,
            about: contact.about,
            location: contact.location,
            website: contact.website,
            ocrRaw: ocrParts.join('\n'),
            force: true,
          );
          final latest = ContactStore.instance.find(contact.id) ?? contact;
          await ContactStore.instance.update(
            latest.copyWith(
              enrichmentStatus: snap.status,
              enrichmentStage: snap.enrichmentStage,
              enrichment: snap.enrichment,
              website: snap.website.isNotEmpty ? snap.website : latest.website,
              linkedinUrl: snap.linkedinUrl.isNotEmpty
                  ? snap.linkedinUrl
                  : latest.linkedinUrl,
              logoUrl: snap.logoUrl.isNotEmpty ? snap.logoUrl : latest.logoUrl,
              photoUrl: snap.photoUrl.isNotEmpty ? snap.photoUrl : latest.photoUrl,
              bannerUrl: resolvedContactBannerUrl(
                logoUrl: snap.logoUrl.isNotEmpty ? snap.logoUrl : latest.logoUrl,
                photoUrl: '',
              ),
            ),
          );
        } catch (_) {}
      }());
      if (mounted) Navigator.of(context).pop(contact);
    } catch (err) {
      if (!mounted) return;
      setState(() {
        _saving = false;
        _error = err.toString();
      });
    }
  }

  InputDecoration _decoration(String label) {
    return InputDecoration(
      labelText: label,
      labelStyle: const TextStyle(color: AppConstants.textMuted),
      filled: true,
      fillColor: const Color(0xFF1F1F1F),
      border: OutlineInputBorder(
        borderRadius: BorderRadius.circular(12),
        borderSide: BorderSide.none,
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final inset = MediaQuery.viewInsetsOf(context).bottom;
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 20, 20, 20 + inset),
      child: SingleChildScrollView(
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Text(
              widget.source == 'event_badge'
                  ? 'Confirm badge details'
                  : 'Confirm card details',
              style: const TextStyle(
                color: Colors.white,
                fontSize: 18,
                fontWeight: FontWeight.w700,
              ),
            ),
            const SizedBox(height: 12),
            ClipRRect(
              borderRadius: BorderRadius.circular(12),
              child: Image.file(
                File(widget.photoPath),
                height: 88,
                width: double.infinity,
                fit: BoxFit.cover,
              ),
            ),
            if (widget.hint != null && widget.hint!.trim().isNotEmpty) ...[
              const SizedBox(height: 10),
              Text(
                widget.hint!,
                style: const TextStyle(color: Color(0xFFFBBF24), height: 1.35),
              ),
            ],
            const SizedBox(height: 12),
            TextField(
              controller: _name,
              style: const TextStyle(color: Colors.white),
              textCapitalization: TextCapitalization.words,
              decoration: _decoration('Name'),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _company,
              style: const TextStyle(color: Colors.white),
              textCapitalization: TextCapitalization.words,
              decoration: _decoration('Company'),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _title,
              style: const TextStyle(color: Colors.white),
              decoration: _decoration('Title'),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _phone,
              style: const TextStyle(color: Colors.white),
              keyboardType: TextInputType.phone,
              decoration: _decoration('Phone'),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _email,
              style: const TextStyle(color: Colors.white),
              keyboardType: TextInputType.emailAddress,
              decoration: _decoration('Email'),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _website,
              style: const TextStyle(color: Colors.white),
              keyboardType: TextInputType.url,
              decoration: _decoration('Website'),
            ),
            const SizedBox(height: 8),
            TextField(
              controller: _location,
              style: const TextStyle(color: Colors.white),
              decoration: _decoration('Address'),
            ),
            if (_error != null) ...[
              const SizedBox(height: 8),
              Text(_error!, style: const TextStyle(color: Color(0xFFFCA5A5))),
            ],
            const SizedBox(height: 16),
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: Colors.white,
                foregroundColor: Colors.black,
                minimumSize: const Size.fromHeight(48),
                shape: const StadiumBorder(),
              ),
              onPressed: _saving ? null : _confirm,
              child: _saving
                  ? const SizedBox(
                      width: 22,
                      height: 22,
                      child: CircularProgressIndicator(strokeWidth: 2),
                    )
                  : const Text('Save to Leads'),
            ),
          ],
        ),
      ),
    );
  }
}
