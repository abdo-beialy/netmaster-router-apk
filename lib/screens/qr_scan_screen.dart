import 'package:flutter/material.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

import '../services/router_qr_parser.dart';

/// Camera screen for scanning the QR code printed on the back of the router.
class QrScanScreen extends StatefulWidget {
  final bool isArabic;

  const QrScanScreen({super.key, required this.isArabic});

  @override
  State<QrScanScreen> createState() => _QrScanScreenState();
}

class _QrScanScreenState extends State<QrScanScreen> {
  bool _handled = false;

  @override
  Widget build(BuildContext context) {
    return Scaffold(
      appBar: AppBar(
        title: Text(widget.isArabic ? 'مسح QR خلف الراوتر' : 'Scan Router QR Sticker'),
      ),
      body: Stack(
        children: [
          MobileScanner(
            onDetect: (capture) {
              if (_handled) return;
              for (final barcode in capture.barcodes) {
                final raw = barcode.rawValue;
                if (raw != null && raw.trim().isNotEmpty) {
                  _handled = true;
                  final parsed = RouterQrParser.parse(raw);
                  Navigator.of(context).pop(parsed);
                  break;
                }
              }
            },
          ),
          Align(
            alignment: Alignment.bottomCenter,
            child: Container(
              width: double.infinity,
              color: Colors.black.withValues(alpha: 0.72),
              padding: const EdgeInsets.symmetric(horizontal: 24, vertical: 20),
              child: Text(
                widget.isArabic
                    ? 'وجّه الكاميرا نحو رمز QR المطبوع على الملصق خلف الراوتر لقراءة نوعه وبياناته تلقائياً.'
                    : 'Point the camera at the QR code on the back sticker of your router to detect its model and settings.',
                textAlign: TextAlign.center,
                style: const TextStyle(color: Colors.white, fontSize: 15, height: 1.45),
              ),
            ),
          ),
        ],
      ),
    );
  }
}
