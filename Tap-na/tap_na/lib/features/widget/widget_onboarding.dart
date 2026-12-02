import 'dart:io';

import 'package:flutter/material.dart';
import 'package:home_widget/home_widget.dart';

import '../../core/app_constants.dart';

class WidgetOnboarding extends StatelessWidget {
  const WidgetOnboarding({super.key, this.onDone});

  final Future<void> Function()? onDone;

  Future<void> _requestWidgetPin() async {
    if (!Platform.isAndroid) return;
    try {
      await HomeWidget.requestPinWidget(
        androidName: AppConstants.widgetCardName,
        qualifiedAndroidName:
            '${AppConstants.androidApplicationId}.${AppConstants.widgetCardName}',
      );
    } catch (_) {}
  }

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
                'Your home screen shows a QR code others can scan. Choose 2x2 or 4x2 in the widget picker.',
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
              if (isAndroid)
                ElevatedButton(
                  onPressed: _requestWidgetPin,
                  style: ElevatedButton.styleFrom(
                    backgroundColor: AppConstants.mint,
                    foregroundColor: Colors.black,
                    padding: const EdgeInsets.all(16),
                  ),
                  child: const Text('Pin Tap Na Card'),
                )
              else
                const Text(
                  'On iPhone, long-press the Home Screen, tap Edit, then Add Widget and choose Tap Na QR or Card.',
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
        padding: const EdgeInsets.all(8),
        decoration: BoxDecoration(
          color: const Color(0xFF2A2A2A),
          borderRadius: BorderRadius.circular(12),
        ),
        child: Row(
          children: [
            Expanded(
              flex: 5,
              child: Container(
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(12),
                ),
                child: const Icon(Icons.qr_code_2, color: Colors.black),
              ),
            ),
            const SizedBox(width: 8),
            const Expanded(
              flex: 5,
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      _PhotoDot(size: 22),
                      SizedBox(width: 6),
                      _LogoDot(size: 22),
                    ],
                  ),
                  SizedBox(height: 6),
                  _Bar(width: 64),
                  SizedBox(height: 4),
                  _Bar(width: 80, color: Color(0xFF52525B)),
                  Spacer(),
                  Row(
                    children: [
                      _Chip(label: '<'),
                      SizedBox(width: 4),
                      _Chip(label: '>'),
                      SizedBox(width: 6),
                      Icon(Icons.qr_code_scanner, color: Colors.white, size: 16),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _PhotoDot extends StatelessWidget {
  const _PhotoDot({this.size = 24});

  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: const Color(0xFF3F3F46),
        shape: BoxShape.circle,
        border: Border.all(color: Colors.white, width: 1.5),
      ),
    );
  }
}

class _LogoDot extends StatelessWidget {
  const _LogoDot({this.size = 24});

  final double size;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: size,
      height: size,
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(6),
      ),
    );
  }
}

class _Chip extends StatelessWidget {
  const _Chip({required this.label});

  final String label;

  @override
  Widget build(BuildContext context) {
    return Container(
      width: 20,
      height: 20,
      alignment: Alignment.center,
      decoration: BoxDecoration(
        color: const Color(0xFF3F3F46),
        borderRadius: BorderRadius.circular(5),
      ),
      child: Text(
        label,
        style: const TextStyle(
          color: Colors.white,
          fontSize: 11,
          fontWeight: FontWeight.w700,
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
