import 'package:flutter/material.dart';
import 'package:qr/qr.dart';

/// QR code drawn with square modules that have rounded corners
/// (including finder-pattern frames and centers).
class RoundedSquareQr extends StatelessWidget {
  const RoundedSquareQr({
    super.key,
    required this.data,
    this.size,
    this.color = Colors.black,
    this.backgroundColor = Colors.transparent,
    this.cornerRadiusFactor = 0.32,
    this.padding = 0,
    this.errorCorrectLevel = QrErrorCorrectLevel.M,
  });

  final String data;
  final double? size;
  final Color color;
  final Color backgroundColor;

  /// Corner radius as a fraction of each module size (0-0.5).
  final double cornerRadiusFactor;
  final double padding;
  final int errorCorrectLevel;

  @override
  Widget build(BuildContext context) {
    return LayoutBuilder(
      builder: (context, constraints) {
        final side = size ??
            constraints.biggest.shortestSide.clamp(48.0, double.infinity);
        return CustomPaint(
          size: Size.square(side),
          painter: _RoundedSquareQrPainter(
            data: data,
            color: color,
            backgroundColor: backgroundColor,
            cornerRadiusFactor: cornerRadiusFactor.clamp(0.05, 0.49),
            padding: padding,
            errorCorrectLevel: errorCorrectLevel,
          ),
        );
      },
    );
  }
}

class _RoundedSquareQrPainter extends CustomPainter {
  _RoundedSquareQrPainter({
    required this.data,
    required this.color,
    required this.backgroundColor,
    required this.cornerRadiusFactor,
    required this.padding,
    required this.errorCorrectLevel,
  });

  final String data;
  final Color color;
  final Color backgroundColor;
  final double cornerRadiusFactor;
  final double padding;
  final int errorCorrectLevel;

  @override
  void paint(Canvas canvas, Size size) {
    if (data.trim().isEmpty) return;

    final qr = QrCode.fromData(
      data: data,
      errorCorrectLevel: errorCorrectLevel,
    );
    final image = QrImage(qr);
    final count = image.moduleCount;
    if (count <= 0) return;

    final paintSize = size.shortestSide;
    final content = paintSize - (padding * 2);
    final module = content / count;
    final radius = module * cornerRadiusFactor;
    final paint = Paint()
      ..color = color
      ..style = PaintingStyle.fill
      ..isAntiAlias = true;

    if (backgroundColor.a > 0) {
      canvas.drawRect(
        Offset.zero & size,
        Paint()..color = backgroundColor,
      );
    }

    for (var y = 0; y < count; y++) {
      for (var x = 0; x < count; x++) {
        if (!image.isDark(y, x)) continue;
        final rect = Rect.fromLTWH(
          padding + x * module,
          padding + y * module,
          module,
          module,
        );
        canvas.drawRRect(
          RRect.fromRectAndRadius(rect, Radius.circular(radius)),
          paint,
        );
      }
    }
  }

  @override
  bool shouldRepaint(covariant _RoundedSquareQrPainter oldDelegate) {
    return oldDelegate.data != data ||
        oldDelegate.color != color ||
        oldDelegate.backgroundColor != backgroundColor ||
        oldDelegate.cornerRadiusFactor != cornerRadiusFactor ||
        oldDelegate.padding != padding ||
        oldDelegate.errorCorrectLevel != errorCorrectLevel;
  }
}
