import 'package:flutter/material.dart';

/// The light edition has no barcode reader (its buttons are hidden).
class BarcodeCamera extends StatelessWidget {
  final void Function(String code) onRead;
  const BarcodeCamera({super.key, required this.onRead});

  @override
  Widget build(BuildContext context) => const Center(
    child: Text('قارئ الباركود غير موجود في هذه النسخة', style: TextStyle(color: Colors.white)),
  );
}
