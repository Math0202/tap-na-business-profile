import 'package:flutter/material.dart';

class NoteWaveform extends StatelessWidget {
  const NoteWaveform({
    super.key,
    required this.levels,
    this.progress = 1,
    this.height = 28,
  });

  final List<double> levels;
  final double progress;
  final double height;

  @override
  Widget build(BuildContext context) {
    final bars = levels;
    if (bars.isEmpty) {
      final value = progress.clamp(0.0, 1.0);
      return SizedBox(
        height: height,
        child: Align(
          alignment: Alignment.center,
          child: ClipRRect(
            borderRadius: BorderRadius.circular(99),
            child: LinearProgressIndicator(
              value: value,
              minHeight: 4,
              backgroundColor: const Color(0x33000000),
              color: const Color(0xFF0A0A0A),
            ),
          ),
        ),
      );
    }
    return SizedBox(
      height: height,
      child: Row(
        crossAxisAlignment: CrossAxisAlignment.center,
        children: [
          for (var i = 0; i < bars.length; i++)
            Expanded(
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 0.8),
                child: Align(
                  alignment: Alignment.center,
                  child: AnimatedContainer(
                    duration: const Duration(milliseconds: 80),
                    height: height * (0.18 + (bars[i].clamp(0, 1) * 0.82)),
                    decoration: BoxDecoration(
                      color: i / bars.length <= progress
                          ? const Color(0xFF0A0A0A)
                          : const Color(0x66000000),
                      borderRadius: BorderRadius.circular(99),
                    ),
                  ),
                ),
              ),
            ),
        ],
      ),
    );
  }
}

class GlassRecorderBar extends StatelessWidget {
  const GlassRecorderBar({super.key, required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return DecoratedBox(
      decoration: BoxDecoration(
        borderRadius: BorderRadius.circular(999),
        boxShadow: const [
          BoxShadow(
            color: Color(0x40000000),
            blurRadius: 30,
            offset: Offset(0, 10),
          ),
        ],
      ),
      child: ClipRRect(
        borderRadius: BorderRadius.circular(999),
        child: DecoratedBox(
          decoration: BoxDecoration(
            borderRadius: BorderRadius.circular(999),
            gradient: const LinearGradient(
              begin: Alignment.topLeft,
              end: Alignment.bottomRight,
              colors: [Color(0x8CFFFFFF), Color(0x2EFFFFFF), Color(0x47FFFFFF)],
              stops: [0, 0.42, 1],
            ),
            border: Border.all(color: const Color(0x73FFFFFF)),
          ),
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 8),
            child: child,
          ),
        ),
      ),
    );
  }
}
