import 'package:excel/excel.dart';
import 'package:file_picker/file_picker.dart';

import '../util/format.dart';

/// Reads a specs workbook («مواصفات المقتنيات»): the sheet «المواصفات» has
/// one row a criterion of a product, with the candidate looked at for it and
/// its score; «أسئلة قبل الشراء» (optional) has questions by product. Columns
/// are found by their header names, so their order does not matter.
/// Returns `{"products": [...]}` as [AppState.importSpecs] takes it.
class SpecsExcel {
  static const sheet = 'المواصفات';
  static const questionsSheet = 'أسئلة قبل الشراء';

  /// Picks a file and reads it; null with [error] set when it cannot.
  static Future<(Map<String, dynamic>?, String?)> pick() async {
    final files = await FilePicker.pickFiles(type: FileType.any);
    if (files.isEmpty) return (null, null);
    try {
      return (read(await files.first.readAsBytes()), null);
    } on FormatException catch (e) {
      return (null, e.message);
    } catch (_) {
      return (null, 'تعذّر قراءة الملف: تأكد أنه ملف Excel (.xlsx)');
    }
  }

  static String _cell(List<Data?> row, int? col) {
    if (col == null || col >= row.length) return '';
    final v = row[col]?.value;
    if (v == null) return '';
    if (v is DoubleCellValue) {
      final d = v.value;
      return d == d.roundToDouble() ? d.toInt().toString() : d.toString();
    }
    if (v is DateCellValue) return '${v.year}-${_pad(v.month)}-${_pad(v.day)}';
    if (v is DateTimeCellValue) return '${v.year}-${_pad(v.month)}-${_pad(v.day)}';
    if (v is FormulaCellValue) return '';
    return v.toString().trim();
  }

  static String _pad(int n) => n.toString().padLeft(2, '0');

  static List<Map<String, String>> _rows(Excel x, String name) {
    final sh = x.tables[name];
    if (sh == null || sh.rows.isEmpty) return const [];
    final header = <String, int>{};
    for (var c = 0; c < sh.rows.first.length; c++) {
      final h = _cell(sh.rows.first, c);
      if (h.isNotEmpty) header.putIfAbsent(h, () => c);
    }
    return [
      for (final r in sh.rows.skip(1)) {for (final e in header.entries) e.key: _cell(r, e.value)},
    ];
  }

  static const _weights = {'مرتفعة': 3, 'متوسطة': 2, 'منخفضة': 1};

  /// Question groups of the sheet that name another product than theirs.
  static const _questionFor = {
    'لابتوب': ['لابتوب'],
    'جوال': ['الجوال', 'جوال'],
    'سيارة': ['السيارة', 'سيارة'],
    'مكيف': ['المكيف', 'مكيف'],
    'غسالة/ثلاجة': ['غسالة الملابس', 'الثلاجة'],
    'ثلاجة': ['الثلاجة'],
    'سخان': ['سخان حمام'],
    'نظارات': ['نظارة طبية'],
    'ألعاب طفل': ['ألعاب طفل بعمر السنة'],
    'ملابس الموقع': ['الملابس'],
  };
  static const _questionCategory = {
    'أجهزة منزلية': 'الأجهزة والأدوات المنزلية',
    'أثاث': 'الأثاث والديكور',
    'أثاث/منسوجات': 'الأثاث والديكور',
  };

  static Map<String, dynamic> read(List<int> bytes) {
    final x = Excel.decodeBytes(bytes);
    final rows = _rows(x, sheet);
    if (rows.isEmpty || !rows.first.containsKey('المنتج') || !rows.first.containsKey('البند')) {
      throw const FormatException('لم أجد ورقة «المواصفات» بعمودي «المنتج» و«البند»');
    }
    final products = <String, Map<String, dynamic>>{};
    var n = 0;
    for (final r in rows) {
      final name = r['المنتج'] ?? '';
      final title = r['البند'] ?? '';
      if (name.isEmpty || title.isEmpty) continue;
      final p = products.putIfAbsent(
        name,
        () => {
          'id': 'sp${products.length + 1}',
          'category': r['الفئة'] ?? '',
          'name': name,
          'criteria': <Map<String, dynamic>>[],
          'candidates': <Map<String, dynamic>>[],
          'questions': <Map<String, dynamic>>[],
        },
      );
      final cid = 'c${++n}';
      (p['criteria'] as List).add({
        'id': cid,
        'title': title,
        'preferred': r['المواصفات المفضلة'] ?? '',
        'weight': _weights[r['درجة الأهمية']] ?? 2,
        'essential': (r['نوع الشرط'] ?? '') == 'شرط أساسي',
        'benefit': r['الفائدة المرجوة'] ?? '',
        'against': r['المواصفات المضادة مع مساوئها'] ?? '',
        'min': r['الحد الأدنى المقبول'] ?? '',
        'risks': r['المخاطر الرئيسية'] ?? '',
        'verify': r['طريقة التحقق'] ?? '',
        'sites': r['مواقع مفيدة بالخصوص'] ?? '',
      });
      final cand = r['اسم المنتج المرشح'] ?? '';
      if (cand.isEmpty) continue;
      final list = p['candidates'] as List<Map<String, dynamic>>;
      var k = list.where((c) => c['name'] == cand).firstOrNull;
      final summary = r['مواصفات وميزات مختصرة'] ?? '';
      if (k == null) {
        final priceText = r['السعر التقريبي'] ?? '';
        final number = r['أقل سعر رقمي (ر.س)'] ?? '';
        k = {
          'id': 'k${list.length + 1}',
          'name': cand,
          'summary': summary,
          'priceText': priceText,
          'price': parseMoney(number.isNotEmpty ? number : _firstNumber(priceText)),
          'source': r['المصدر (المتجر/الجهة)'] ?? '',
          'trust': (r['درجة الثقة بالمصدر'] ?? '').isEmpty ? '' : r['درجة الثقة بالمصدر']!.substring(0, 1),
          'scores': <String, String>{},
          'notes': <String, String>{},
          'updated': r['آخر تحديث'] ?? '',
        };
        list.add(k);
      }
      final score = (r['تقييم المطابقة (1–10)'] ?? r['تقييم المطابقة'] ?? '').trim();
      if (score.isNotEmpty) (k['scores'] as Map)[cid] = score;
      final note = [
        if (summary.isNotEmpty && summary != k['summary']) summary,
        ?_nonEmpty(r['ملاحظات التحقق']),
      ].join('\n');
      if (note.isNotEmpty) (k['notes'] as Map)[cid] = note;
    }
    for (final r in _rows(x, questionsSheet)) {
      final group = r['الفئة'] ?? '';
      final q = r['أسئلة يجب الإجابة عنها قبل الدفع'] ?? '';
      if (group.isEmpty || q.isEmpty) continue;
      final question = {'q': q, 'why': r['سبب السؤال'] ?? ''};
      final names = _questionFor[group] ?? [group];
      final cat = _questionCategory[group];
      for (final p in products.values) {
        if (names.contains(p['name']) || (cat != null && p['category'] == cat)) {
          (p['questions'] as List).add(question);
        }
      }
    }
    if (products.isEmpty) throw const FormatException('ورقة «المواصفات» فارغة');
    return {'products': products.values.toList()};
  }

  static String? _nonEmpty(String? s) => s == null || s.isEmpty ? null : s;

  static String _firstNumber(String s) => RegExp(r'[\d,]+(\.\d+)?').firstMatch(s)?.group(0) ?? '';
}
