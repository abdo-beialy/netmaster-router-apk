import 'dart:math' as math;

import 'package:flutter/material.dart';

import '../theme/app_theme.dart';

/// Speedometer with a stretched scale, so slow and fast lines both move it.
class SpeedGauge extends StatelessWidget {
  final double mbps;
  final String caption;
  final bool active;

  const SpeedGauge({super.key, required this.mbps, required this.caption, this.active = true});

  static const marks = <double>[0, 5, 10, 50, 100, 250, 500, 750, 1000];

  /// Position on the dial, 0..1.
  static double position(double v) {
    if (v <= 0) return 0;
    for (var i = 1; i < marks.length; i++) {
      if (v <= marks[i]) return (i - 1 + (v - marks[i - 1]) / (marks[i] - marks[i - 1])) / (marks.length - 1);
    }
    return 1;
  }

  @override
  Widget build(BuildContext context) => TweenAnimationBuilder<double>(
        tween: Tween(end: mbps),
        duration: MediaQuery.disableAnimationsOf(context) ? Duration.zero : const Duration(milliseconds: 350),
        curve: Curves.easeOutCubic,
        builder: (context, v, _) => AspectRatio(
          // Tall enough for the number to sit below the needle's lowest point.
          aspectRatio: 0.96,
          child: CustomPaint(
            painter: _GaugePainter(position(v), context.c, active),
            child: Align(
              alignment: Alignment.bottomCenter,
              child: Column(mainAxisSize: MainAxisSize.min, children: [
                Text(v >= 100 ? v.toStringAsFixed(0) : v.toStringAsFixed(1),
                    style: context.text.displaySmall
                        ?.copyWith(fontSize: 46, height: 1, fontFeatures: const [FontFeature.tabularFigures()])),
                const SizedBox(height: 4),
                Text(caption, style: context.text.bodyMedium),
              ]),
            ),
          ),
        ),
      );
}

class _GaugePainter extends CustomPainter {
  final double t;
  final Palette c;
  final bool active;
  _GaugePainter(this.t, this.c, this.active);

  static const _start = math.pi * 0.75;
  static const _sweep = math.pi * 1.5;

  @override
  void paint(Canvas canvas, Size size) {
    final r = math.min(size.width / 2, size.height / 2) - 12;
    final center = Offset(size.width / 2, r + 14);
    final rect = Rect.fromCircle(center: center, radius: r);
    final track = Paint()
      ..style = PaintingStyle.stroke
      ..strokeWidth = 22
      ..strokeCap = StrokeCap.round
      ..color = Colors.black.withValues(alpha: 0.28);
    canvas.drawArc(rect, _start, _sweep, false, track);
    if (t > 0) canvas.drawArc(rect, _start, _sweep * t, false, track..color = active ? c.accent : c.ink3);

    for (var i = 0; i < SpeedGauge.marks.length; i++) {
      final p = i / (SpeedGauge.marks.length - 1);
      final a = _start + _sweep * p;
      final tp = TextPainter(
        text: TextSpan(
          text: '${SpeedGauge.marks[i].toInt()}',
          style: TextStyle(
              fontFamily: AppTheme.font, fontSize: 13, fontWeight: FontWeight.w600, color: p <= t && t > 0 ? c.ink : c.ink3),
        ),
        textDirection: TextDirection.ltr,
      )..layout();
      tp.paint(canvas, center + Offset(math.cos(a), math.sin(a)) * (r - 32) - Offset(tp.width / 2, tp.height / 2));
    }

    final a = _start + _sweep * t;
    final dir = Offset(math.cos(a), math.sin(a));
    final side = Offset(-dir.dy, dir.dx);
    final needle = Path()
      ..moveTo((center + side * 6).dx, (center + side * 6).dy)
      ..lineTo((center + dir * (r - 54) + side * 1.5).dx, (center + dir * (r - 54) + side * 1.5).dy)
      ..lineTo((center + dir * (r - 54) - side * 1.5).dx, (center + dir * (r - 54) - side * 1.5).dy)
      ..lineTo((center - side * 6).dx, (center - side * 6).dy)
      ..close();
    canvas.drawPath(needle, Paint()..color = active ? c.ink : c.ink3);
    canvas.drawCircle(center, 9, Paint()..color = active ? c.ink : c.ink3);
    canvas.drawCircle(center, 4, Paint()..color = c.hero);
  }

  @override
  bool shouldRepaint(_GaugePainter o) => o.t != t || o.c != c || o.active != active;
}
