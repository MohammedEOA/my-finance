// The camera that reads product barcodes. The light edition
// (tool/make_lite.sh) swaps this file for lite/lib/plugins/barcode_camera.dart.
import 'package:flutter/material.dart' hide Text, InputDecoration;

import '../i18n/widgets.dart';
import 'package:mobile_scanner/mobile_scanner.dart';

/// The camera, set up for product barcodes only (fewer wrong reads);
/// [onRead] gets every code seen, unchecked.
class BarcodeCamera extends StatefulWidget {
  final void Function(String code) onRead;
  const BarcodeCamera({super.key, required this.onRead});

  @override
  State<BarcodeCamera> createState() => _BarcodeCameraState();
}

class _BarcodeCameraState extends State<BarcodeCamera> {
  final _controller = MobileScannerController(
    formats: const [
      BarcodeFormat.ean13,
      BarcodeFormat.ean8,
      BarcodeFormat.upcA,
      BarcodeFormat.upcE,
      BarcodeFormat.code128,
    ],
  );

  @override
  void dispose() {
    _controller.dispose();
    super.dispose();
  }

  @override
  Widget build(BuildContext context) => MobileScanner(
    controller: _controller,
    onDetect: (capture) {
      final raw = capture.barcodes.map((b) => b.rawValue).whereType<String>().firstOrNull;
      if (raw != null) widget.onRead(raw);
    },
    errorBuilder: (context, error) => const Center(
      child: Padding(
        padding: EdgeInsets.all(24),
        child: Text(
          'تعذّر فتح الكاميرا. تأكد من السماح للتطبيق باستخدامها.',
          textAlign: TextAlign.center,
          style: TextStyle(color: Colors.white),
        ),
      ),
    ),
  );
}
