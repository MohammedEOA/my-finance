import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:my_finance/services/statement_pdf.dart';
import 'package:my_finance/util/bank_statement.dart';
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

  test('amounts: point for decimals, commas for thousands, signs', () {
    expect(parseStmtAmount('4.000'), 400);
    expect(parseStmtAmount('-1.00'), -100);
    expect(parseStmtAmount('1.00-'), -100);
    expect(parseStmtAmount('1,234.56'), 123456);
    expect(parseStmtAmount('٢٥٠٫٠٠'), 25000);
    expect(parseStmtAmount('0.08'), 8);
    expect(parseStmtAmount('-'), isNull);
    expect(parseStmtAmount('123456'), isNull, reason: 'a reference number');
    expect(parseStmtDate('13-03-1448'), isNull, reason: 'hijri');
    expect(parseStmtDate('2026-08-27'), DateTime(2026, 8, 27));
    expect(parseStmtDate('05/10/2026'), DateTime(2026, 10, 5));
    expect(parseStmtDate('11:29:43 26/08/27'), isNull);
  });

  test('bank 1: debit with a minus, credit, balance, newest first', () async {
    final b = await pdf(
      ['الرصيد Balance', 'إيداع (دائن) Credit', 'سحب (مدين) Debit', 'تفاصيل العملية Description', 'Transaction Date'],
      [
        ['549.16', '', '-1.00', 'معاملة شراء عبر الإنترنت', '22/11/2026'],
        ['550.16', '1.00', '', 'معاملة إعادة الشراء', '22/11/2026'],
        ['549.16', '', '-35.50', 'شراء 1234 5678', '21/11/2026'],
      ],
      top: ['كشف حساب من 01/11/2026 إلى 22/11/2026', 'الرصيد الافتتاحي 584.66'],
    );
    final read = readStatementPdf(b);
    expect(read.skipped, 0, reason: 'no footer or summary line counted');
    final rows = read.rows;
    expect(rows.map((r) => r.toString()), [
      '2026-11-22 -1.0 (549.16)',
      '2026-11-22 1.0 (550.16)',
      '2026-11-21 -35.5 (549.16)',
    ]);
  });

  test('bank 2: many description lines, date with time, debit column without a sign', () async {
    final b = await pdf(
      ['Balance الرصيد', 'Debit المدين', 'Credit الدائن', 'Description الوصف', 'Type', 'Date تاريخ'],
      [
        [
          '127.41',
          '34.67',
          '',
          'Branch\nCharges: 0.00\nVAT CHRG: 0.00\nPAYMENT TYPE: 02\nCITY',
          'شراء',
          '05/10/2026\n18:28',
        ],
        ['162.08', '', '1,000.00', 'Transfer 998877', 'حوالة', '04/10/2026\n09:10'],
      ],
    );
    final read = readStatementPdf(b);
    expect(read.skipped, 0, reason: 'no footer or summary line counted');
    final rows = read.rows;
    expect(rows.map((r) => r.toString()), ['2026-10-05 -34.67 (127.41)', '2026-10-04 1000.0 (162.08)']);
  });

  test('bank 3: dashes in empty cells, VAT on its own row, oldest first', () async {
    final b = await pdf(
      ['Balance الرصيد', 'Credit دائن', 'Debit مدين', 'Transaction details', 'Date التاريخ'],
      [
        ['252.41', '250.00', '-', 'حوالة داخلية', '2026-10-28'],
        ['252.33', '-', '0.08', 'ضريبة القيمة المضافة', '2026-10-28'],
        ['251.83', '-', '0.50', 'رسوم', '2026-10-28'],
      ],
    );
    final read = readStatementPdf(b);
    expect(read.skipped, 0, reason: 'no footer or summary line counted');
    final rows = read.rows;
    expect(rows.map((r) => r.amount), [25000, -8, -50]);
  });

  test('bank 4: hijri and gregorian dates, three decimals', () async {
    final b = await pdf(
      ['Balance الرصيد', 'Credit دائن', 'Debit مدين', 'TransactionDetail', 'Gregorian ميلادي', 'Hijri هجري'],
      [
        ['0.36', '', '4.000', 'FROM MADA PAY\n11:29:43 26/08/27 CARD NO', '2026-08-27', '13-03-1448'],
        ['4.36', '2.500', '', 'TO 12345', '2026-08-26', '12-03-1448'],
      ],
    );
    final read = readStatementPdf(b);
    expect(read.skipped, 0, reason: 'no footer or summary line counted');
    final rows = read.rows;
    expect(rows.map((r) => r.toString()), ['2026-08-27 -4.0 (0.36)', '2026-08-26 2.5 (4.36)']);
  });
}
