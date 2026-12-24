import 'dart:io';

import 'package:flutter/material.dart';
import '../../core/app_constants.dart';
import 'pin_widget.dart';

class WidgetOnboarding extends StatelessWidget {
  const WidgetOnboarding({super.key, this.onDone});

  final Future<void> Function()? onDone;

  @override
  Widget build(BuildContext context) {
    final isAndroid = Platform.isAndroid;

    return Material(
      color: const Color(0xF2000000),
      child: SafeArea(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(
            children: [
              const Text(
                'Add your Tap Na widget',
                style: TextStyle(
                  color: Colors.white,
                  fontSize: 28,
                  fontWeight: FontWeight.w700,
                ),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 10),
              const Text(
                'Your home screen shows a QR code others can scan. Choose the 2x2 QR or the 4x2 card.',
                style: TextStyle(color: Colors.white70, fontSize: 15),
                textAlign: TextAlign.center,
              ),
              const SizedBox(height: 24),
              const Expanded(
                child: SingleChildScrollView(
                  child: Wrap(
                    spacing: 12,
                    runSpacing: 12,
                    alignment: WrapAlignment.center,
                    children: [
                      _PreviewCard(
                        title: 'Tap Na QR',
                        child: _QrSkeleton(size: 96),
                      ),
                      _PreviewCard(
                        title: 'Tap Na Card',
                        child: _LandscapeSkeleton(),
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 16),
              if (isAndroid) ...[
                ElevatedButton(
                  onPressed: () =>
                      pinHomeWidget(context, AppConstants.widgetQrName),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppConstants.mint,
                    foregroundColor: Colors.black,
                    padding: const EdgeInsets.all(16),
                  ),
                  child: const Text('Pin 2x2 QR'),
                ),
                const SizedBox(height: 8),
                ElevatedButton(
                  onPressed: () =>
                      pinHomeWidget(context, AppConstants.widgetCardName),
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppConstants.mint,
                    foregroundColor: Colors.black,
                    padding: const EdgeInsets.all(16),
                  ),
                  child: const Text('Pin 4x2 card'),
                ),
              ] else
                const Text(
                  'On iPhone, long-press the Home Screen, tap Edit, then Add Widget and choose Tap Na QR or Tap Na Card.',
                  style: TextStyle(color: Colors.white70, fontSize: 15),
                  textAlign: TextAlign.center,
                ),
              TextButton(
                onPressed: () async => onDone?.call(),
                child: const Text(
                  'Continue',
                  style: TextStyle(color: AppConstants.mint, fontSize: 16),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

class _PreviewCard extends StatelessWidget {
  const _PreviewCard({required this.title, required this.child});

  final String title;
  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Column(
      children: [
        child,
        const SizedBox(height: 8),
        Text(title, style: const TextStyle(color: Colors.white70, fontSize: 12)),
      ],
    );
  }
}

class _Shell extends StatelessWidget {
  const _Shell({required this.child, this.width, this.height});

  final Widget child;
  final double? width;
  final double? height;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: height,
      padding: const EdgeInsets.all(8),
      decoration: BoxDecoration(
        color: const Color(0xFF121212),
        borderRadius: BorderRadius.circular(18),
        border: Border.all(color: const Color(0xFF3A3A3A)),
      ),
      child: child,
    );
  }
}

class _QrSkeleton extends StatelessWidget {
  const _QrSkeleton({this.size = 72});

  final double size;

  @override
  Widget build(BuildContext context) {
    return _Shell(
      width: size + 16,
      height: size + 16,
      child: Container(
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(12),
        ),
        child: const Icon(Icons.qr_code_2, color: Colors.black, size: 48),
      ),
    );
  }
}

class _LandscapeSkeleton extends StatelessWidget {
  const _LandscapeSkeleton();

  @override
  Widget build(BuildContext context) {
    return _Shell(
      width: 220,
      height: 110,
      child: Container(
        padding: const EdgeInsets.all(10),
        decoration: BoxDecoration(
          color: const Color(0xFF2A2A2A),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            const Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Expanded(
                    child: Row(
                      children: [
                        SizedBox(width: 42, height: 42, child: _PhotoDot()),
                        SizedBox(width: 8),
                        Expanded(
                          child: Column(
                            mainAxisAlignment: MainAxisAlignment.center,
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              _Bar(width: 64),
                              SizedBox(height: 4),
                              _Bar(width: 48, color: Color(0xFF52525B)),
                            ],
                          ),
                        ),
                      ],
                    ),
                  ),
                  _ActionRowSkeleton(),
                ],
              ),
            ),
            const SizedBox(width: 10),
            AspectRatio(
              aspectRatio: 1,
              child: Container(
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Stack(
                  alignment: Alignment.center,
                  children: [
                    Icon(Icons.qr_code_2, color: Colors.black),
                    Icon(Icons.wifi, color: Colors.black, size: 16),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _ActionRowSkeleton extends StatelessWidget {
  const _ActionRowSkeleton();

  @override
  Widget build(BuildContext context) {
    return FittedBox(
      fit: BoxFit.scaleDown,
      child: Row(
        mainAxisSize: MainAxisSize.min,
        children: [
          Image.asset(
            'public/scan_qr_icon.png',
            width: 14,
            height: 14,
            errorBuilder: (_, __, ___) =>
                const Icon(Icons.qr_code_scanner, color: Colors.white, size: 12),
          ),
          const SizedBox(width: 3),
          Image.asset(
            'public/backward_arrow_icon.png',
            width: 14,
            height: 14,
            errorBuilder: (_, __, ___) =>
                const Icon(Icons.chevron_left, color: Colors.white, size: 12),
          ),
          const SizedBox(width: 3),
          Image.asset(
            'public/forward_arrow_icon.png',
            width: 14,
            height: 14,
            errorBuilder: (_, __, ___) =>
                const Icon(Icons.chevron_right, color: Colors.white, size: 12),
          ),
        ],
      ),
    );
  }
}

class _PhotoDot extends StatelessWidget {
  const _PhotoDot();

  @override
  Widget build(BuildContext context) {
    return const Center(
      child: AspectRatio(
        aspectRatio: 1,
        child: DecoratedBox(
          decoration: BoxDecoration(
            color: Color(0xFF3F3F46),
            shape: BoxShape.circle,
          ),
        ),
      ),
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar({required this.width, this.color = Colors.white70});

  final double width;
  final Color color;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: width,
      height: 6,
      decoration: BoxDecoration(
        color: color,
        borderRadius: BorderRadius.circular(4),
      ),
    );
  }
}
