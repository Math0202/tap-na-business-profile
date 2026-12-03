import 'package:flutter/material.dart';
import 'package:flutter_lucide_animated/flutter_lucide_animated.dart';

class TapIcon extends StatelessWidget {
  const TapIcon(
    this.icon, {
    super.key,
    this.size = 24,
    this.color,
    this.loop = false,
    this.onTap,
  });

  final LucideAnimatedIconData icon;
  final double size;
  final Color? color;
  final bool loop;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final resolved = color ?? IconTheme.of(context).color ?? Colors.white;
    return LucideAnimatedIcon(
      icon: icon,
      size: size,
      color: resolved,
      trigger: loop ? AnimationTrigger.loop : AnimationTrigger.onTap,
      onTap: onTap,
    );
  }
}
