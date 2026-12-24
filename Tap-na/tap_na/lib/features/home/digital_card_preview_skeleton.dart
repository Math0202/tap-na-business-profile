import 'package:flutter/material.dart';

import '../../core/app_constants.dart';

class DigitalCardPreviewSkeleton extends StatefulWidget {
  const DigitalCardPreviewSkeleton({super.key});

  @override
  State<DigitalCardPreviewSkeleton> createState() =>
      _DigitalCardPreviewSkeletonState();
}

class _DigitalCardPreviewSkeletonState extends State<DigitalCardPreviewSkeleton>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse;

  @override
  void initState() {
    super.initState();
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _pulse,
      builder: (context, _) {
        final t = 0.42 + (_pulse.value * 0.38);
        return ListView(
          key: const Key('digital-card-preview-skeleton'),
          padding: const EdgeInsets.fromLTRB(0, 0, 0, 32),
          children: [
            SizedBox(
              height: 200,
              width: double.infinity,
              child: Stack(
                clipBehavior: Clip.none,
                children: [
                  Positioned.fill(
                    child: _Bone(
                      opacity: t,
                      radius: 0,
                    ),
                  ),
                  Positioned(
                    left: 24,
                    bottom: -8,
                    child: _Bone(
                      opacity: t,
                      width: 136,
                      height: 136,
                      radius: 68,
                    ),
                  ),
                  Positioned(
                    left: 176,
                    right: 24,
                    bottom: 16,
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        _Bone(opacity: t, width: 168, height: 22, radius: 8),
                        const SizedBox(height: 8),
                        _Bone(opacity: t, width: 120, height: 14, radius: 6),
                        const SizedBox(height: 6),
                        _Bone(opacity: t, width: 88, height: 14, radius: 6),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            const SizedBox(height: 28),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Container(
                padding: const EdgeInsets.all(16),
                decoration: BoxDecoration(
                  color: AppConstants.cardColor(context),
                  borderRadius: BorderRadius.circular(16),
                  border: Border.all(color: AppConstants.borderColor(context)),
                ),
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    _Bone(opacity: t, width: 64, height: 10, radius: 4),
                    const SizedBox(height: 12),
                    _Bone(opacity: t, height: 12, radius: 6),
                    const SizedBox(height: 8),
                    _Bone(opacity: t, width: 220, height: 12, radius: 6),
                  ],
                ),
              ),
            ),
            const SizedBox(height: 16),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Row(
                children: [
                  _Bone(opacity: t, width: 44, height: 44, radius: 22),
                  const SizedBox(width: 10),
                  _Bone(opacity: t, width: 44, height: 44, radius: 22),
                  const SizedBox(width: 10),
                  _Bone(opacity: t, width: 44, height: 44, radius: 22),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: Row(
                children: [
                  Expanded(child: _Bone(opacity: t, height: 72, radius: 16)),
                  const SizedBox(width: 8),
                  Expanded(child: _Bone(opacity: t, height: 72, radius: 16)),
                  const SizedBox(width: 8),
                  Expanded(child: _Bone(opacity: t, height: 72, radius: 16)),
                ],
              ),
            ),
            const SizedBox(height: 16),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: _Bone(opacity: t, height: 80, radius: 16),
            ),
            const SizedBox(height: 12),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: _Bone(opacity: t, height: 80, radius: 16),
            ),
            const SizedBox(height: 16),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 24),
              child: _Bone(opacity: t, height: 56, radius: 28),
            ),
          ],
        );
      },
    );
  }
}

class DigitalCardImagePlaceholder extends StatefulWidget {
  const DigitalCardImagePlaceholder({
    super.key,
    this.circle = false,
  });

  final bool circle;

  @override
  State<DigitalCardImagePlaceholder> createState() =>
      _DigitalCardImagePlaceholderState();
}

class _DigitalCardImagePlaceholderState extends State<DigitalCardImagePlaceholder>
    with SingleTickerProviderStateMixin {
  late final AnimationController _pulse;

  @override
  void initState() {
    super.initState();
    _pulse = AnimationController(
      vsync: this,
      duration: const Duration(milliseconds: 1100),
    )..repeat(reverse: true);
  }

  @override
  void dispose() {
    _pulse.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) {
    return AnimatedBuilder(
      animation: _pulse,
      builder: (context, _) {
        return _Bone(
          opacity: 0.42 + (_pulse.value * 0.38),
          radius: widget.circle ? 68 : 0,
        );
      },
    );
  }
}

class _Bone extends StatelessWidget {
  const _Bone({
    required this.opacity,
    this.width,
    this.height,
    this.radius = 8,
  });

  final double opacity;
  final double? width;
  final double? height;
  final double radius;

  @override
  Widget build(BuildContext context) {
    final base = AppConstants.isDark(context)
        ? const Color(0xFF3F3F46)
        : const Color(0xFFD4D4D8);
    return Opacity(
      opacity: opacity,
      child: Container(
        width: width,
        height: height,
        decoration: BoxDecoration(
          color: base,
          borderRadius: BorderRadius.circular(radius),
        ),
      ),
    );
  }
}
