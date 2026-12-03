import 'dart:math' as math;

import 'package:camera/camera.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:flutter_lucide_animated/flutter_lucide_animated.dart' as lucide;
import 'package:mobile_scanner/mobile_scanner.dart';
import 'package:permission_handler/permission_handler.dart';
import 'package:url_launcher/url_launcher.dart';

import '../../core/app_constants.dart';
import '../../core/tap_icon.dart';
import '../contacts/contact_store.dart';
import '../contacts/saved_contact.dart';

enum ScanMode { qr, card, badge }

class ScanPage extends StatefulWidget {
  const ScanPage({super.key});

  @override
  State<ScanPage> createState() => _ScanPageState();
}

class _ScanPageState extends State<ScanPage> {
  ScanMode _mode = ScanMode.qr;
  MobileScannerController? _scanner;
  CameraController? _camera;
  int _ticket = 0;
  bool _handling = false;
  bool _busy = false;
  bool _torch = false;
  String? _error;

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

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      backgroundColor: Colors.black,
      body: SafeArea(
        child: Column(
          children: [
            Expanded(
              child: Stack(
                fit: StackFit.expand,
                children: [
                  _preview(),
                  _ScanOverlay(
                    mode: _mode,
                    torchOn: _torch,
                    onGallery: _mode == ScanMode.badge ? _pickGallery : null,
                    onTorch: _mode == ScanMode.badge && _camera != null
                        ? _toggleTorch
                        : null,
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
            Container(
              color: AppConstants.bg,
              padding: const EdgeInsets.fromLTRB(16, 12, 16, 12),
              child: Column(
                children: [
                  _ModeToggle(mode: _mode, onChanged: _setMode),
                  if (_mode != ScanMode.qr) ...[
                    const SizedBox(height: 12),
                    _Shutter(busy: _busy, onPressed: _capture),
                  ],
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }

  Widget _preview() {
    final scanner = _scanner;
    if (_mode == ScanMode.qr && scanner != null) {
      return MobileScanner(controller: scanner, onDetect: _onDetect);
    }
    final camera = _camera;
    if (camera != null && camera.value.isInitialized) {
      return CameraPreview(camera);
    }
    return const ColoredBox(color: Colors.black);
  }

  void _setMode(ScanMode mode) {
    if (_mode == mode || _busy) return;
    setState(() {
      _mode = mode;
      _torch = false;
      _error = null;
    });
    _openCamera();
  }

  Future<void> _openCamera() async {
    final ticket = ++_ticket;
    final previousScanner = _scanner;
    final previousCamera = _camera;
    _scanner = null;
    _camera = null;
    await previousScanner?.dispose();
    await previousCamera?.dispose();
    if (!mounted || ticket != _ticket) return;
    setState(() => _error = null);

    final permission = await Permission.camera.request();
    if (!mounted || ticket != _ticket) return;
    if (!permission.isGranted) {
      setState(() => _error = 'Allow camera access to scan.');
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
        setState(() => _scanner = scanner);
        return;
      }

      final cameras = await availableCameras();
      if (!mounted || ticket != _ticket) return;
      if (cameras.isEmpty) {
        setState(() => _error = 'No camera found on this device.');
        return;
      }
      final back = cameras.cast<CameraDescription?>().firstWhere(
        (camera) => camera?.lensDirection == CameraLensDirection.back,
        orElse: () => cameras.first,
      );
      if (back == null) {
        setState(() => _error = 'No camera found on this device.');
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
      setState(() => _camera = controller);
    } catch (_) {
      if (!mounted || ticket != _ticket) return;
      setState(() => _error = 'Could not open the camera.');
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
      await showModalBottomSheet<void>(
        context: context,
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

  Future<void> _capture() async {
    final camera = _camera;
    if (_busy || camera == null || !camera.value.isInitialized) return;
    setState(() => _busy = true);
    try {
      final shot = await camera.takePicture();
      await ContactStore.instance.create(
        source: _mode == ScanMode.card ? 'business_card' : 'event_badge',
        photoPath: shot.path,
      );
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: AppConstants.card,
          content: Text('Saved to Contacts. Add the name there.'),
        ),
      );
    } catch (_) {
      if (!mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(
        const SnackBar(
          backgroundColor: AppConstants.card,
          content: Text('Could not save the photo.'),
        ),
      );
    } finally {
      if (mounted) setState(() => _busy = false);
    }
  }

  Future<void> _pickGallery() async {
    final picked = await ImagePicker().pickImage(source: ImageSource.gallery);
    if (picked == null) return;
    await ContactStore.instance.create(
      source: 'event_badge',
      photoPath: picked.path,
    );
    if (!mounted) return;
    ScaffoldMessenger.of(context).showSnackBar(
      const SnackBar(
        backgroundColor: AppConstants.card,
        content: Text('Badge photo saved to Contacts.'),
      ),
    );
  }

  Future<void> _toggleTorch() async {
    final camera = _camera;
    if (camera == null || !camera.value.isInitialized) return;
    final next = !_torch;
    try {
      await camera.setFlashMode(next ? FlashMode.torch : FlashMode.off);
      if (mounted) setState(() => _torch = next);
    } catch (_) {}
  }
}

class _ModeToggle extends StatelessWidget {
  const _ModeToggle({required this.mode, required this.onChanged});

  final ScanMode mode;
  final ValueChanged<ScanMode> onChanged;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        _chip('QR Code', ScanMode.qr),
        const SizedBox(width: 8),
        _chip('Business Card', ScanMode.card),
        const SizedBox(width: 8),
        _chip('Event Badge', ScanMode.badge),
      ],
    );
  }

  Widget _chip(String label, ScanMode value) {
    final selected = mode == value;
    return Expanded(
      child: Material(
        color: selected ? Colors.white : AppConstants.btnSecondary,
        borderRadius: BorderRadius.circular(12),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: () => onChanged(value),
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
            child: Text(
              label,
              textAlign: TextAlign.center,
              style: TextStyle(
                color: selected ? Colors.black : Colors.white,
                fontSize: 12,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _Shutter extends StatelessWidget {
  const _Shutter({required this.busy, required this.onPressed});

  final bool busy;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Center(
      child: Material(
        color: Colors.white,
        shape: const CircleBorder(),
        child: InkWell(
          customBorder: const CircleBorder(),
          onTap: busy ? null : onPressed,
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

class _ScanOverlay extends StatelessWidget {
  const _ScanOverlay({
    required this.mode,
    required this.torchOn,
    this.onGallery,
    this.onTorch,
  });

  final ScanMode mode;
  final bool torchOn;
  final VoidCallback? onGallery;
  final VoidCallback? onTorch;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final size = Size(constraints.maxWidth, constraints.maxHeight);
        final hole = _holeFor(size, mode);
        return Stack(
          children: [
            CustomPaint(
              size: size,
              painter: _FramePainter(hole: hole),
            ),
            if (mode == ScanMode.badge && onGallery != null)
              Positioned(
                left: 12,
                top: hole.center.dy - 24,
                child: _SideButton(
                  icon: lucide.gallery_thumbnails,
                  onPressed: onGallery!,
                ),
              ),
            if (mode == ScanMode.badge && onTorch != null)
              Positioned(
                right: 12,
                top: hole.center.dy - 24,
                child: _SideButton(
                  icon: torchOn ? lucide.zap : lucide.zap_off,
                  onPressed: onTorch!,
                ),
              ),
          ],
        );
      },
    );
  }

  Rect _holeFor(Size size, ScanMode mode) {
    final center = size.center(Offset.zero);
    switch (mode) {
      case ScanMode.qr:
        final side = math.min(size.width * 0.72, size.height * 0.62);
        return Rect.fromCenter(center: center, width: side, height: side);
      case ScanMode.card:
        var width = math.min(size.width * 0.78, size.height);
        var height = width / 2;
        if (height > size.height * 0.42) {
          height = size.height * 0.42;
          width = height * 2;
        }
        return Rect.fromCenter(center: center, width: width, height: height);
      case ScanMode.badge:
        final side = math.min(size.width - 128, size.height * 0.62);
        final safe = side.clamp(120.0, size.shortestSide);
        return Rect.fromCenter(center: center, width: safe, height: safe);
    }
  }
}

class _SideButton extends StatelessWidget {
  const _SideButton({required this.icon, required this.onPressed});

  final lucide.LucideAnimatedIconData icon;
  final VoidCallback onPressed;

  @override
  Widget build(BuildContext context) {
    return Material(
      color: const Color(0xCC1A1A1A),
      shape: const CircleBorder(),
      child: InkWell(
        customBorder: const CircleBorder(),
        onTap: onPressed,
        child: SizedBox(
          width: 48,
          height: 48,
          child: TapIcon(icon, color: Colors.white),
        ),
      ),
    );
  }
}

class _FramePainter extends CustomPainter {
  const _FramePainter({required this.hole});

  final Rect hole;

  @override
  void paint(Canvas canvas, Size size) {
    final full = Path()..addRect(Offset.zero & size);
    final opening = Path()
      ..addRRect(RRect.fromRectAndRadius(hole, const Radius.circular(18)));
    final dim = Path.combine(PathOperation.difference, full, opening);
    canvas.drawPath(dim, Paint()..color = const Color(0x99000000));

    final corner = Paint()
      ..color = Colors.white
      ..style = PaintingStyle.stroke
      ..strokeWidth = 3
      ..strokeCap = StrokeCap.round;
    const length = 22.0;
    final r = hole;
    final path = Path()
      ..moveTo(r.left, r.top + length)
      ..lineTo(r.left, r.top)
      ..lineTo(r.left + length, r.top)
      ..moveTo(r.right - length, r.top)
      ..lineTo(r.right, r.top)
      ..lineTo(r.right, r.top + length)
      ..moveTo(r.left, r.bottom - length)
      ..lineTo(r.left, r.bottom)
      ..lineTo(r.left + length, r.bottom)
      ..moveTo(r.right - length, r.bottom)
      ..lineTo(r.right, r.bottom)
      ..lineTo(r.right, r.bottom - length);
    canvas.drawPath(path, corner);
  }

  @override
  bool shouldRepaint(covariant _FramePainter oldDelegate) {
    return oldDelegate.hole != hole;
  }
}

class _QrResultSheet extends StatelessWidget {
  const _QrResultSheet({required this.raw});

  final String raw;

  @override
  Widget build(BuildContext context) {
    final payload = parseQrPayload(raw);
    final summary = payload.isVcard
        ? [
            if (payload.name.isNotEmpty) payload.name,
            if (payload.title.isNotEmpty) payload.title,
            if (payload.company.isNotEmpty) payload.company,
            if (payload.phone.isNotEmpty) payload.phone,
            if (payload.email.isNotEmpty) payload.email,
          ].join('\n')
        : payload.raw;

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
          if (payload.isUrl && payload.uri != null)
            FilledButton(
              style: FilledButton.styleFrom(
                backgroundColor: AppConstants.btnSecondary,
                foregroundColor: Colors.white,
                shape: const StadiumBorder(),
              ),
              onPressed: () async {
                await launchUrl(
                  payload.uri!,
                  mode: LaunchMode.externalApplication,
                );
              },
              child: const Text('Open'),
            ),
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
            child: const Text('Save to Contacts'),
          ),
        ],
      ),
    );
  }
}
