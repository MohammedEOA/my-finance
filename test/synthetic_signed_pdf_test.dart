import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:my_finance/services/statement_pdf.dart';

import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

/// Statements made like the four banks' samples, read back from the PDF.
void main() {
  late pw.Font ar;
  setUpAll(() {
    ar = pw.Font.ttf(ByteData.sublistView(File('assets/fonts/Amiri-Regular.ttf').readAsBytesSync()));
  });

  Future<Uint8List> pdf(List<String> header, List<List<String>> rows, {List<String> top = const []}) async {
    final doc = pw.Document();
    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4.landscape,
        textDirection: pw.TextDirection.rtl,
        theme: pw.ThemeData.withFont(base: ar),
        build: (_) => [
          for (final t in top) pw.Text(t),
          pw.SizedBox(height: 12),
          pw.TableHelper.fromTextArray(headers: header, data: rows, cellAlignment: pw.Alignment.center),
          pw.SizedBox(height: 12),
          pw.Text('Total 9,999.99 printed on 24/11/2026'),
        ],
      ),
    );
    return doc.save();
  }

  for (final signedWhole in [false, true]) {
    test('one Amount column: signed ${signedWhole ? "whole" : "decimal"} SAR', () async {
      final b = await pdf(['Date', 'Description', 'Amount', 'Balance'], [
        ['19/11/2026', 'POS reference 987654', signedWhole ? '-50' : '-50.00', '950.00'],
        ['20/11/2026', 'Refund reference 654321', signedWhole ? '+75' : '+75.00', '1,025.00'],
      ]);
      expect(readStatementPdf(b).map((r) => [r.day, r.amount, r.balance]).toList(), [
        ['2026-11-19', -5000, 95000],
        ['2026-11-20', 7500, 102500],
      ]);
    });
  }
}
