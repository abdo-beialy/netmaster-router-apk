import 'package:flutter/material.dart';

import '../models/router_models.dart';

/// Clean, minimalist hardware illustrations (TP-Link Tether style) so users can
/// recognize their physical router by sight instead of technical model codes.
class RouterHardwareIllustration extends StatelessWidget {
  final RouterType type;
  final double width;
  final double height;

  const RouterHardwareIllustration({
    super.key,
    required this.type,
    this.width = 76,
    this.height = 56,
  });

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      width: width,
      height: height,
      child: CustomPaint(painter: _RouterPainter(type)),
    );
  }
}

class _RouterPainter extends CustomPainter {
  final RouterType type;

  _RouterPainter(this.type);

  @override
  void paint(Canvas canvas, Size size) {
    switch (type) {
      case RouterType.huaweiEg8145v5Ftth:
        _drawCompactWhiteFiber(canvas, size);
        break;
      case RouterType.dzsZnidFtth:
        _drawLargeBlackStc(canvas, size);
        break;
      case RouterType.zteVdsl:
        _drawWhiteVdslUpright(canvas, size);
        break;
      case RouterType.huaweiVdsl:
        _drawSlimWhiteVdsl(canvas, size);
        break;
      case RouterType.huawei5gHilink:
      case RouterType.zte5gCpe:
        _drawTallWhite5gTower(canvas, size);
        break;
      case RouterType.tpLink:
        _drawBlackDualAntenna(canvas, size);
        break;
      case RouterType.genericLan:
        _drawGenericRouter(canvas, size);
        break;
    }
  }

  /// WE Fiber compact white Huawei EG8145V5 (small white body + 2 slim vertical white antennas)
  void _drawCompactWhiteFiber(Canvas canvas, Size s) {
    final fill = Paint()..color = const Color(0xFFFFFFFF);
    final stroke = Paint()
      ..color = const Color(0xFFCBD5E1)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6;
    final antPaint = Paint()
      ..color = const Color(0xFFE2E8F0)
      ..strokeWidth = 3.2
      ..strokeCap = StrokeCap.round;

    // Two slim vertical white antennas
    canvas.drawLine(Offset(s.width * 0.24, s.height * 0.52), Offset(s.width * 0.22, s.height * 0.12), antPaint);
    canvas.drawLine(Offset(s.width * 0.76, s.height * 0.52), Offset(s.width * 0.78, s.height * 0.12), antPaint);

    // Compact white body
    final body = RRect.fromRectAndRadius(
      Rect.fromLTWH(s.width * 0.14, s.height * 0.50, s.width * 0.72, s.height * 0.34),
      const Radius.circular(6),
    );
    canvas.drawRRect(body, fill);
    canvas.drawRRect(body, stroke);

    // Subtle green status LEDs
    final led = Paint()..color = const Color(0xFF16A34A);
    for (var i = 0; i < 4; i++) {
      canvas.drawCircle(Offset(s.width * (0.30 + i * 0.08), s.height * 0.67), 1.7, led);
    }
  }

  /// STC large black DZS ZNID FTTH (large matte-black horizontal chassis + vent lines + LEDs)
  void _drawLargeBlackStc(Canvas canvas, Size s) {
    final fill = Paint()..color = const Color(0xFF1E293B);
    final topShade = Paint()..color = const Color(0xFF334155);
    final led = Paint()..color = const Color(0xFF22C55E);

    // Wide sturdy black box
    final body = RRect.fromRectAndRadius(
      Rect.fromLTWH(s.width * 0.06, s.height * 0.36, s.width * 0.88, s.height * 0.46),
      const Radius.circular(6),
    );
    canvas.drawRRect(body, fill);

    // Top subtle vent strip
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(s.width * 0.12, s.height * 0.43, s.width * 0.76, s.height * 0.08),
        const Radius.circular(2),
      ),
      topShade,
    );

    // Row of tiny LEDs
    for (var i = 0; i < 5; i++) {
      canvas.drawCircle(Offset(s.width * (0.20 + i * 0.09), s.height * 0.66), 1.8, led);
    }
  }

  /// WE VDSL ZTE H168N / H188A (upright white modem with vertical front panel)
  void _drawWhiteVdslUpright(Canvas canvas, Size s) {
    final fill = Paint()..color = const Color(0xFFFFFFFF);
    final stroke = Paint()
      ..color = const Color(0xFFCBD5E1)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6;
    final accent = Paint()..color = const Color(0xFF16A34A);

    final body = RRect.fromRectAndRadius(
      Rect.fromLTWH(s.width * 0.24, s.height * 0.14, s.width * 0.52, s.height * 0.70),
      const Radius.circular(8),
    );
    canvas.drawRRect(body, fill);
    canvas.drawRRect(body, stroke);

    // Front vertical LEDs
    for (var i = 0; i < 4; i++) {
      canvas.drawCircle(Offset(s.width * 0.50, s.height * (0.30 + i * 0.12)), 1.7, accent);
    }
  }

  /// WE Huawei HG630 / DG8045 (sleek flat white router)
  void _drawSlimWhiteVdsl(Canvas canvas, Size s) {
    final fill = Paint()..color = const Color(0xFFFFFFFF);
    final stroke = Paint()
      ..color = const Color(0xFFCBD5E1)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6;
    final led = Paint()..color = const Color(0xFF2563EB);

    final body = RRect.fromRectAndRadius(
      Rect.fromLTWH(s.width * 0.12, s.height * 0.44, s.width * 0.76, s.height * 0.36),
      const Radius.circular(10),
    );
    canvas.drawRRect(body, fill);
    canvas.drawRRect(body, stroke);
    canvas.drawRRect(
      RRect.fromRectAndRadius(
        Rect.fromLTWH(s.width * 0.28, s.height * 0.60, s.width * 0.44, 3),
        const Radius.circular(2),
      ),
      led,
    );
  }

  /// Tall white 5G CPE tower (Huawei H122/H155 & ZTE MC801A)
  void _drawTallWhite5gTower(Canvas canvas, Size s) {
    final fill = Paint()..color = const Color(0xFFFFFFFF);
    final stroke = Paint()
      ..color = const Color(0xFFCBD5E1)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6;
    final ring = Paint()..color = const Color(0xFF2563EB);

    final body = RRect.fromRectAndRadius(
      Rect.fromLTWH(s.width * 0.31, s.height * 0.10, s.width * 0.38, s.height * 0.76),
      const Radius.circular(8),
    );
    canvas.drawRRect(body, fill);
    canvas.drawRRect(body, stroke);

    // 5G indicator dot
    canvas.drawCircle(Offset(s.width * 0.50, s.height * 0.32), 2.8, ring);
  }

  /// Black TP-Link dual-antenna router
  void _drawBlackDualAntenna(Canvas canvas, Size s) {
    final fill = Paint()..color = const Color(0xFF1F2937);
    final ant = Paint()
      ..color = const Color(0xFF374151)
      ..strokeWidth = 3.2
      ..strokeCap = StrokeCap.round;
    final led = Paint()..color = const Color(0xFF22C55E);

    canvas.drawLine(Offset(s.width * 0.22, s.height * 0.54), Offset(s.width * 0.14, s.height * 0.12), ant);
    canvas.drawLine(Offset(s.width * 0.78, s.height * 0.54), Offset(s.width * 0.86, s.height * 0.12), ant);

    final body = RRect.fromRectAndRadius(
      Rect.fromLTWH(s.width * 0.14, s.height * 0.50, s.width * 0.72, s.height * 0.32),
      const Radius.circular(6),
    );
    canvas.drawRRect(body, fill);
    for (var i = 0; i < 3; i++) {
      canvas.drawCircle(Offset(s.width * (0.34 + i * 0.12), s.height * 0.66), 1.8, led);
    }
  }

  /// Generic neutral router
  void _drawGenericRouter(Canvas canvas, Size s) {
    final fill = Paint()..color = const Color(0xFFF1F5F9);
    final stroke = Paint()
      ..color = const Color(0xFF94A3B8)
      ..style = PaintingStyle.stroke
      ..strokeWidth = 1.6;
    final body = RRect.fromRectAndRadius(
      Rect.fromLTWH(s.width * 0.16, s.height * 0.46, s.width * 0.68, s.height * 0.34),
      const Radius.circular(7),
    );
    canvas.drawRRect(body, fill);
    canvas.drawRRect(body, stroke);
    canvas.drawLine(Offset(s.width * 0.50, s.height * 0.46), Offset(s.width * 0.50, s.height * 0.16), stroke);
  }

  @override
  bool shouldRepaint(covariant _RouterPainter oldDelegate) => oldDelegate.type != type;
}

/// Minimalist step-2 illustration showing a phone connected over Wi-Fi to the router.
class WifiConnectIllustration extends StatelessWidget {
  final RouterType type;

  const WifiConnectIllustration({super.key, required this.type});

  @override
  Widget build(BuildContext context) {
    return Row(
      mainAxisAlignment: MainAxisAlignment.center,
      children: [
        Container(
          width: 54,
          height: 86,
          decoration: BoxDecoration(
            color: Colors.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: const Color(0xFFCBD5E1), width: 2),
          ),
          child: const Center(
            child: Icon(Icons.wifi_rounded, color: Color(0xFF2563EB), size: 26),
          ),
        ),
        const SizedBox(width: 20),
        Row(
          children: List.generate(
            3,
            (i) => Container(
              width: 8,
              height: 8,
              margin: const EdgeInsets.symmetric(horizontal: 4),
              decoration: BoxDecoration(
                color: const Color(0xFF2563EB).withValues(alpha: 0.35 + i * 0.25),
                shape: BoxShape.circle,
              ),
            ),
          ),
        ),
        const SizedBox(width: 20),
        RouterHardwareIllustration(type: type, width: 92, height: 68),
      ],
    );
  }
}
