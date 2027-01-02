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
import '../mishwar/store.dart';
import '../state/app_state.dart';
import '../state/reports.dart';
import '../state/freelance.dart';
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
    final debtsIn = s.debtReceived(list);
    final debtsOut = s.debtRepaid(list) + s.debtLent(list);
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
            ['الدخل', 'ديون داخلة', 'المصروف', 'ديون خارجة', 'الصافي', 'الرصيد الكلي الآن'],
            [
              [
                formatMoney(income, mask: false),
                formatMoney(debtsIn, mask: false),
                formatMoney(expense, mask: false),
                formatMoney(debtsOut, mask: false),
                formatMoney(income + debtsIn - expense - debtsOut, mask: false),
                formatMoney(s.totalBalance, mask: false),
              ],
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
                  [e.key.name, formatMoney(e.value, mask: false), '${(e.value * 100 / expense).toStringAsFixed(0)}٪'],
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
                  formatMoney(t.amount, mask: false),
                ],
            ],
          ),
        ],
      ),
    );
    return doc;
  }

  /// A statement for the freelance first party: what was received for them
  /// and what was paid to them between [from] and [to], and what is left.
  Future<pw.Document> buildFreelanceStatement(DateTime from, DateTime to) async {
    final regular = pw.Font.ttf(await rootBundle.load('assets/fonts/Amiri-Regular.ttf'));
    final bold = pw.Font.ttf(await rootBundle.load('assets/fonts/Amiri-Bold.ttf'));
    final doc = pw.Document(
      theme: pw.ThemeData.withFont(base: regular, bold: bold),
    );
    final who = s.freelanceWeekly;
    final start = DateTime(from.year, from.month, from.day), end = DateTime(to.year, to.month, to.day + 1);
    bool inRange(DateTime d) => !d.isBefore(start) && d.isBefore(end);
    final debts = s.debts.where((d) => d.direction == DebtDirection.iOwe && d.person == who).toList();
    final rows = <(DateTime, String, int, int)>[]; // date, what, for them, paid to them
    var before = 0;
    for (final d in debts) {
      for (final t in s.txnsOfDebt(d.id)) {
        final add = t.kind == d.openingKind;
        if (t.date.isBefore(start)) {
          before += add ? t.amount : -t.amount;
        } else if (inRange(t.date)) {
          final what = add
              ? 'مستلم لكم${t.note.isEmpty ? '' : ' (${t.note})'}'
              : t.id.contains('-flr2-')
              ? 'مدفوع عنكم إلى ${t.note}'
              : t.id.contains('-flr-')
              ? 'تسوية مبلغ استلمتموه مباشرة'
              : 'سداد لكم';
          rows.add((t.date, what, add ? t.amount : 0, add ? 0 : t.amount));
        }
      }
    }
    rows.sort((a, b) => a.$1.compareTo(b.$1));
    final held = rows.fold(0, (a, r) => a + r.$3), paid = rows.fold(0, (a, r) => a + r.$4);
    final left = before + held - paid;
    String money(int v) => formatMoney(v, mask: false);

    pw.Widget cell(String text, {bool header = false}) => pw.Padding(
      padding: const pw.EdgeInsets.symmetric(horizontal: 6, vertical: 4),
      child: pw.Text(text, style: pw.TextStyle(fontWeight: header ? pw.FontWeight.bold : null, fontSize: 10)),
    );
    pw.Widget table(List<String> header, List<List<String>> body) => pw.Table(
      border: pw.TableBorder.all(color: PdfColors.grey400, width: 0.5),
      children: [
        pw.TableRow(
          decoration: const pw.BoxDecoration(color: PdfColors.teal50),
          children: [for (final h in header) cell(h, header: true)],
        ),
        for (final r in body) pw.TableRow(children: [for (final c in r) cell(c)]),
      ],
    );

    doc.addPage(
      pw.MultiPage(
        pageFormat: PdfPageFormat.a4,
        textDirection: pw.TextDirection.rtl,
        margin: const pw.EdgeInsets.all(32),
        header: (_) => pw.Text(
          'كشف حساب $who · ${formatShortDate(from)} إلى ${formatShortDate(to)}',
          style: pw.TextStyle(fontSize: 16, fontWeight: pw.FontWeight.bold),
        ),
        build: (_) => [
          pw.SizedBox(height: 12),
          table(
            ['رصيد سابق', 'مستلم لكم', 'مدفوع لكم', left >= 0 ? 'المتبقي لكم' : 'المتبقي لي عندكم'],
            [
              [before < 0 ? '${money(-before)} (لي)' : money(before), money(held), money(paid), money(left.abs())],
            ],
          ),
          pw.SizedBox(height: 16),
          if (rows.isEmpty)
            pw.Text('لا توجد حركات في هذه الفترة')
          else
            table(
              ['التاريخ', 'البيان', 'لكم', 'مدفوع'],
              [
                for (final r in rows)
                  [dayString(r.$1), r.$2, r.$3 == 0 ? '' : money(r.$3), r.$4 == 0 ? '' : money(r.$4)],
              ],
            ),
        ],
      ),
    );
    return doc;
  }

  Future<void> shareFreelanceStatement(DateTime from, DateTime to) async {
    final doc = await buildFreelanceStatement(from, to);
    final f = await _write('كشف-${dayString(from)}-${dayString(to)}.pdf', await doc.save());
    await _share(f, 'كشف حساب ${s.freelanceWeekly}');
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
      await MishwarStore.current?.load();
      return n == 0 ? 'كل البيانات موجودة مسبقاً' : 'تمت الاستعادة: $n سجل';
    } catch (e) {
      return 'تعذّرت قراءة الملف';
    }
  }
}
