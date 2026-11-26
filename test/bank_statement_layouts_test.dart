import 'dart:io';
import 'dart:typed_data';

import 'package:flutter_test/flutter_test.dart';
import 'package:my_finance/services/statement_pdf.dart';
import 'package:my_finance/util/arabic_forms.dart';
import 'package:my_finance/util/bank_statement.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;

/// Statement layouts of other banks (made up), read back from the PDF.
void main() {
  late pw.Font ar;
  setUpAll(() {
    ar = pw.Font.ttf(ByteData.sublistView(File('assets/fonts/Amiri-Regular.ttf').readAsBytesSync()));
  });
  Future<Uint8List> pdf(List<String> header, List<List<String>> rows) async {
    final doc = pw.Document();
    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4.landscape,
        textDirection: pw.TextDirection.rtl,
        theme: pw.ThemeData.withFont(base: ar),
        build: (_) => [pw.TableHelper.fromTextArray(headers: header, data: rows, cellAlignment: pw.Alignment.center)],
      ),
    );
    return doc.save();
  }

  final cases = <String, (List<String>, List<List<String>>)>{
    'arabic only header': (
      ['الرصيد', 'دائن', 'مدين', 'البيان', 'التاريخ'],
      [
        ['500.00', '', '50.00', 'شراء', '22/11/2026'],
        ['550.00', '100.00', '', 'حوالة', '21/11/2026'],
      ],
    ),
    'month names': (
      ['Balance', 'Credit', 'Debit', 'Description', 'Date'],
      [
        ['500.00', '', '50.00', 'POS', '22 Nov 2026'],
        ['550.00', '100.00', '', 'TRF', '21-Nov-2026'],
      ],
    ),
    'two digit year': (
      ['Balance', 'Credit', 'Debit', 'Description', 'Date'],
      [
        ['500.00', '', '50.00', 'POS', '22/11/26'],
        ['550.00', '100.00', '', 'TRF', '21/11/26'],
      ],
    ),
    'single amount column': (
      ['Balance الرصيد', 'Amount المبلغ', 'Description', 'Date'],
      [
        ['500.00', '-50.00', 'POS', '22/11/2026'],
        ['550.00', '100.00', 'TRF', '21/11/2026'],
      ],
    ),
    'arabic amount column': (
      ['الرصيد', 'المبلغ', 'الوصف', 'التاريخ'],
      [
        ['500.00', '-50.00', 'شراء', '2026/11/22'],
        ['550.00', '100.00', 'حوالة', '2026/11/21'],
      ],
    ),
    'SAR inside cell': (
      ['Balance', 'Credit', 'Debit', 'Description', 'Date'],
      [
        ['SAR 500.00', '', 'SAR 50.00', 'POS', '22/11/2026'],
        ['SAR 550.00', 'SAR 100.00', '', 'TRF', '21/11/2026'],
      ],
    ),
    'no decimals': (
      ['Balance', 'Credit', 'Debit', 'Description', 'Date'],
      [
        ['1,500', '', '50', 'POS', '22/11/2026'],
        ['1,550', '100', '', 'TRF', '21/11/2026'],
      ],
    ),
    'arabic digits': (
      ['الرصيد', 'دائن', 'مدين', 'البيان', 'التاريخ'],
      [
        ['٥٠٠٫٠٠', '', '٥٠٫٠٠', 'شراء', '٢٢/١١/٢٠٢٦'],
        ['٥٥٠٫٠٠', '١٠٠٫٠٠', '', 'حوالة', '٢١/١١/٢٠٢٦'],
      ],
    ),
    'withdrawal deposit': (
      ['Balance', 'Deposit', 'Withdrawal', 'Narration', 'Value Date', 'Posting Date'],
      [
        ['500.00', '', '50.00', 'POS', '22/11/2026', '22/11/2026'],
        ['550.00', '100.00', '', 'TRF', '21/11/2026', '21/11/2026'],
      ],
    ),
    'money in/out': (
      ['Balance', 'Money In', 'Money Out', 'Details', 'Date'],
      [
        ['500.00', '', '50.00', 'POS', '22/11/2026'],
        ['550.00', '100.00', '', 'TRF', '21/11/2026'],
      ],
    ),
    'arabic withdrawals': (
      ['الرصيد', 'الإيداعات', 'المسحوبات', 'التفاصيل', 'التاريخ'],
      [
        ['500.00', '', '50.00', 'شراء', '22/11/2026'],
        ['550.00', '100.00', '', 'حوالة', '21/11/2026'],
      ],
    ),
  };
  for (final e in cases.entries) {
    test(e.key, () async {
      final rows = readStatementPdf(await pdf(e.value.$1, e.value.$2)).rows;
      expect(rows.map((r) => r.amount).toList(), [-5000, 10000]);
    });
  }

  test('read in the background isolate', () async {
    final r = await readStatementPdfInBackground(
      await pdf(
        ['Balance', 'Credit', 'Debit', 'Description', 'Date'],
        [
          ['500.00', '', '50.00', 'POS', '22/11/2026'],
          ['550.00', '100.00', '', 'TRF', '21/11/2026'],
        ],
      ),
    );
    expect(r.rows.map((x) => x.amount), [-5000, 10000]);
  });

  test('one amount column: whole riyals with a sign', () async {
    final r = readStatementPdf(
      await pdf(
        ['الرصيد', 'المبلغ', 'الوصف', 'التاريخ'],
        [
          ['950', '-50', 'شراء', '22/11/2026'],
          ['1,000', '+75', 'حوالة', '21/11/2026'],
          ['925', '', 'رصيد افتتاحي', '20/11/2026'],
        ],
      ),
    );
    expect(r.rows.map((x) => x.toString()), ['2026-11-22 -50.0 (950.0)', '2026-11-21 75.0 (1000.0)']);
    expect(r.skipped, 0);
  });

  test('a balance is never taken for the operation', () async {
    final r = readStatementPdf(
      await pdf(
        ['Balance', 'Credit', 'Debit', 'Description', 'Date'],
        [
          ['500.00', '', '50.00', 'POS', '23/11/2026'],
          ['550.00', '', 'n/a', 'unknown', '22/11/2026'],
          ['550.00', '100.00', '', 'TRF', '21/11/2026'],
        ],
      ),
    );
    expect(r.rows.map((x) => x.amount), [-5000, 10000]);
    expect(r.skipped, 1);
  });

  test('unreadable lines at both ends of the table are counted too', () async {
    final r = readStatementPdf(
      await pdf(
        ['Balance', 'Credit', 'Debit', 'Description', 'Date'],
        [
          ['', '', 'n/a', 'POS', '23/11/2026'],
          ['550.00', '100.00', '', 'TRF', '22/11/2026'],
          ['', 'n/a', '', 'TRF', '21/11/2026'],
          ['450.00', '', '', 'Opening balance', '20/11/2026'],
        ],
      ),
    );
    expect(r.rows.map((x) => x.amount), [10000]);
    expect(r.skipped, 2);
  });

  test('a dated line in the table without a readable amount is counted', () async {
    final r = readStatementPdf(
      await pdf(
        ['Balance', 'Credit', 'Debit', 'Description', 'Date'],
        [
          ['500.00', '', '50.00', 'POS', '23/11/2026'],
          ['', '', '', 'pending', '22/11/2026'],
          ['550.00', '100.00', '', 'TRF', '21/11/2026'],
        ],
      ),
    );
    expect(r.rows.length, 2);
    expect(r.skipped, 1);
  });

  test('arabic presentation forms, month names, short years', () {
    expect(plainArabic('ﺍﻟﺮﺻﻴﺪ'), 'الرصيد');
    expect(parseStmtDate('22 Nov 2026'), DateTime(2026, 11, 22));
    expect(parseStmtDate('22-NOV-26'), DateTime(2026, 11, 22));
    expect(parseStmtDate('Nov 22, 2026'), DateTime(2026, 11, 22));
    expect(parseStmtDate('22 نوفمبر 2026'), DateTime(2026, 11, 22));
    expect(parseShortStmtDate('22/11/26'), DateTime(2026, 11, 22));
    expect(parseShortStmtDate('11:29:43 26/08/27'), isNull);
  });

  test('an unread statement says what was seen, without amounts', () {
    final shape = statementShape(const [StmtWord('ﻣﺪﻳﻦ', 0, 0, 10, 5), StmtWord('12.50', 20, 0, 30, 5)]);
    expect(shape, 'words 2, pages 1, dates 0, amounts 1, columns debit, arabic forms');
  });
}
