import 'dart:convert';
import 'dart:io';

import 'package:excel/excel.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/services.dart' show rootBundle;
import 'package:path_provider/path_provider.dart';
import 'package:pdf/pdf.dart';
import 'package:pdf/widgets.dart' as pw;
import 'package:share_plus/share_plus.dart';

import '../data/models.dart';
import '../state/app_state.dart';
import '../util/format.dart';

/// Excel and PDF exports of the current space, plus backup files.
class Exporter {
  final AppState s;
  Exporter(this.s);

  String _kindLabel(Txn t) {
    final d = s.debt(t.debtId);
    if (d != null) {
      final owed = d.direction == DebtDirection.owedToMe;
      return t.kind == d.paymentKind ? (owed ? 'تحصيل دين' : 'سداد دين') : (owed ? 'إقراض' : 'اقتراض');
    }
    return switch (t.kind) {
      TxnKind.income => 'دخل',
      TxnKind.expense => 'مصروف',
      TxnKind.transfer => 'تحويل',
      TxnKind.debtIn => 'دين داخل',
      TxnKind.debtOut => 'دين خارج',
    };
  }

  String _describe(Txn t) {
    final d = s.debt(t.debtId);
    if (d != null) return d.person;
    if (t.kind == TxnKind.transfer) return 'إلى ${s.account(t.toAccountId)?.name ?? ''}';
    return s.category(t.categoryId)?.name ?? 'غير مصنف';
  }

  int _signed(Txn t) => switch (t.kind) {
    TxnKind.income || TxnKind.debtIn => t.amount,
    TxnKind.expense || TxnKind.debtOut => -t.amount,
    TxnKind.transfer => 0,
  };

  List<Txn> _txns(DateTime? month) =>
      (month == null ? s.txns : s.txnsInMonth(month)).toList()..sort((a, b) => a.date.compareTo(b.date));

  /// Builds the .xlsx bytes (also used by tests).
  List<int> buildExcel({DateTime? month}) {
    final x = Excel.createExcel();
    final defaultSheet = x.getDefaultSheet()!;

    void sheet(String name, List<String> header, List<List<CellValue?>> rows) {
      final sh = x[name];
      sh.isRTL = true;
      sh.appendRow([for (final h in header) TextCellValue(h)]);
      for (final r in rows) {
        sh.appendRow(r);
      }
    }

    double sar(int h) => h / 100;

    sheet(
      'العمليات',
      ['التاريخ', 'النوع', 'البيان', 'الحساب', 'المبلغ', 'ملاحظة'],
      [
        for (final t in _txns(month))
          [
            TextCellValue(dayString(t.date)),
            TextCellValue(_kindLabel(t)),
            TextCellValue(_describe(t)),
            TextCellValue(s.account(t.accountId)?.name ?? ''),
            DoubleCellValue(sar(t.kind == TxnKind.transfer ? t.amount : _signed(t))),
            TextCellValue(t.note),
          ],
      ],
    );
    sheet(
      'الحسابات',
      ['الحساب', 'النوع', 'الرصيد'],
      [
        for (final a in s.accounts)
          [TextCellValue(a.name), TextCellValue(accountTypeLabels[a.type]!), DoubleCellValue(sar(s.balanceOf(a.id)))],
      ],
    );
    final list = month == null ? s.txns : s.txnsInMonth(month);
    sheet(
      'حسب التصنيف',
      ['التصنيف', 'المصروف'],
      [
        for (final e in s.byCategory(list, TxnKind.expense)) [TextCellValue(e.key.name), DoubleCellValue(sar(e.value))],
      ],
    );
    sheet(
      'الديون',
      ['الشخص', 'النوع', 'المبلغ', 'المسدد', 'المتبقي', 'الموعد القادم'],
      [
        for (final d in s.debts)
          [
            TextCellValue(d.person),
            TextCellValue(d.direction == DebtDirection.owedToMe ? 'لي' : 'عليّ'),
            DoubleCellValue(sar(d.amount)),
            DoubleCellValue(sar(s.paidOf(d))),
            DoubleCellValue(sar(s.remainingOf(d))),
            TextCellValue(s.nextDue(d) == null ? '' : dayString(s.nextDue(d)!.$1)),
          ],
      ],
    );
    x.delete(defaultSheet);
    x.setDefaultSheet('العمليات');
    return x.save()!;
  }

  Future<pw.Document> buildPdf(DateTime month) async {
    final regular = pw.Font.ttf(await rootBundle.load('assets/fonts/Amiri-Regular.ttf'));
    final bold = pw.Font.ttf(await rootBundle.load('assets/fonts/Amiri-Bold.ttf'));
    final doc = pw.Document(
      theme: pw.ThemeData.withFont(base: regular, bold: bold),
    );
    final list = s.txnsInMonth(month);
    final income = s.sumOf(list, TxnKind.income);
    final expense = s.sumOf(list, TxnKind.expense);
    final cats = s.byCategory(list, TxnKind.expense);
    final txns = _txns(month);

    pw.Widget cell(String text, {bool header = false}) => pw.Padding(
      padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      child: pw.Text(text, style: pw.TextStyle(fontWeight: header ? pw.FontWeight.bold : null, fontSize: 10)),
    );

    pw.Widget table(List<String> header, List<List<String>> rows) => pw.Table(
      border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.5),
      children: [
        pw.TableRow(
          decoration: const pw.BoxDecoration(color: PdfColors.teal50),
          children: [for (final h in header) cell(h, header: true)],
        ),
        for (final r in rows) pw.TableRow(children: [for (final c in r) cell(c)]),
      ],
    );

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        textDirection: pw.TextDirection.rtl,
        margin: const pw.EdgeInsets.all(32),
        header: (_) => pw.Text(
          'تقرير ${s.currentSpace.name} · ${formatMonth(month)}',
          style: pw.TextStyle(fontSize: 18, fontWeight: pw.FontWeight.bold),
        ),
        build: (_) => [
          pw.SizedBox(height: 12),
          table(
            ['الدخل', 'المصروف', 'الصافي', 'الرصيد الكلي الآن'],
            [
              [formatMoney(income), formatMoney(expense), formatMoney(income - expense), formatMoney(s.totalBalance)],
            ],
          ),
          pw.SizedBox(height: 16),
          pw.Text('المصروفات حسب التصنيف', style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
          pw.SizedBox(height: 6),
          if (cats.isEmpty)
            pw.Text('لا توجد مصروفات')
          else
            table(
              ['التصنيف', 'المبلغ', 'النسبة'],
              [
                for (final e in cats)
                  [e.key.name, formatMoney(e.value), '${(e.value * 100 / expense).toStringAsFixed(0)}٪'],
              ],
            ),
          pw.SizedBox(height: 16),
          pw.Text('العمليات', style: pw.TextStyle(fontWeight: pw.FontWeight.bold)),
          pw.SizedBox(height: 6),
          table(
            ['التاريخ', 'النوع', 'البيان', 'الحساب', 'المبلغ'],
            [
              for (final t in txns)
                [
                  dayString(t.date),
                  _kindLabel(t),
                  _describe(t),
                  s.account(t.accountId)?.name ?? '',
                  formatMoney(t.amount),
                ],
            ],
          ),
        ],
      ),
    );
    return doc;
  }

  Future<File> _write(String name, List<int> bytes) async {
    final dir = await getTemporaryDirectory();
    final f = File('${dir.path}/$name');
    await f.writeAsBytes(bytes, flush: true);
    return f;
  }

  Future<void> _share(File f, String text) => SharePlus.instance.share(ShareParams(files: [XFile(f.path)], text: text));

  Future<void> shareExcel({DateTime? month}) async {
    final suffix = month == null ? 'الكل' : '${month.year}-${month.month.toString().padLeft(2, '0')}';
    final f = await _write('مالي-$suffix.xlsx', buildExcel(month: month));
    await _share(f, 'بيانات مالي ($suffix)');
  }

  Future<void> sharePdf(DateTime month) async {
    final doc = await buildPdf(month);
    final f = await _write('تقرير-${month.year}-${month.month.toString().padLeft(2, '0')}.pdf', await doc.save());
    await _share(f, 'تقرير ${formatMonth(month)}');
  }

  Future<void> shareBackup() async {
    final dump = await s.db.dumpAll();
    final json = jsonEncode({'app': 'my_finance', 'version': 1, 'created': nowIso(), 'data': dump});
    final f = await _write('mali-backup-${dayString(DateTime.now())}.json', utf8.encode(json));
    await _share(f, 'نسخة احتياطية من تطبيق مالي');
  }

  /// Returns a message for the user.
  Future<String> restoreBackup() async {
    final files = await FilePicker.pickFiles(type: FileType.any);
    if (files.isEmpty) return 'لم يتم اختيار ملف';
    try {
      final decoded = jsonDecode(utf8.decode(await files.first.readAsBytes())) as Map<String, dynamic>;
      if (decoded['app'] != 'my_finance') return 'هذا الملف ليس نسخة احتياطية من تطبيق مالي';
      final n = await s.db.restoreDump(decoded['data'] as Map<String, dynamic>);
      await s.load();
      return n == 0 ? 'كل البيانات موجودة مسبقاً' : 'تمت الاستعادة: $n سجل';
    } catch (e) {
      return 'تعذّرت قراءة الملف';
    }
  }
}
