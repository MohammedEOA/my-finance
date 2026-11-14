import 'dart:io';

import 'package:excel/excel.dart';
import 'package:file_picker/file_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:share_plus/share_plus.dart';

import '../data/models.dart' show dayString;
import '../data/purchases.dart';
import '../state/app_state.dart';
import '../util/format.dart';

/// Shopping products (with their brands) and the wishlist as an Excel file
/// that can be edited by hand and imported back. Rows are matched by the
/// «المعرّف» column; a row without one is matched by name, otherwise added.
/// The order of the rows becomes the order in the app. Rows deleted from the
/// file are not deleted from the app.
class PurchasesExcel {
  final AppState s;
  PurchasesExcel(this.s);

  static const shopSheet = 'التسوق';
  static const brandSheet = 'الماركات';
  static const wishSheet = 'المقتنيات';

  static const shopCols = ['المعرّف', 'القسم', 'القسم الفرعي', 'الصنف', 'الوحدة', 'الكمية المعتادة', 'ملاحظة'];
  static const brandCols = [
    'المعرّف',
    'معرّف الصنف',
    'الصنف',
    'الماركة',
    'الحجم',
    'المتجر',
    'السعر',
    'التقييم (0-5)',
    'الباركود',
    'مفضلة',
    'تعليق',
  ];
  static const wishCols = ['المعرّف', 'التصنيف', 'الغرض', 'السعر', 'التفاصيل', 'تم الشراء'];

  CellValue _t(String v) => TextCellValue(v);
  CellValue? _money(int? h) => h == null ? null : DoubleCellValue(h / 100);

  List<int> build({required bool shop, required bool wish}) {
    final x = Excel.createExcel();
    final first = x.getDefaultSheet()!;
    void sheet(String name, List<String> header, List<List<CellValue?>> rows) {
      final sh = x[name];
      sh.isRTL = true;
      sh.appendRow([for (final h in header) TextCellValue(h)]);
      for (final r in rows) {
        sh.appendRow(r);
      }
      for (var c = 0; c < header.length; c++) {
        sh.setColumnWidth(c, c == 0 ? 12 : 20);
      }
    }

    if (shop) {
      sheet(shopSheet, shopCols, [
        for (final i in s.shopItems)
          [_t(i.id), _t(i.section), _t(i.subsection), _t(i.name), _t(i.qty), IntCellValue(i.stdQty), _t(i.note)],
      ]);
      final names = {for (final i in s.shopItems) i.id: i.name};
      sheet(brandSheet, brandCols, [
        for (final i in s.shopItems)
          for (final b in s.brandsOf(i.id))
            [
              _t(b.id),
              _t(b.itemId),
              _t(names[b.itemId] ?? ''),
              _t(b.brand),
              _t(b.size),
              _t(b.store),
              _money(b.price),
              IntCellValue(b.rating),
              _t(b.barcode),
              _t(b.preferred ? 'نعم' : ''),
              _t(b.comment),
            ],
      ]);
    }
    if (wish) {
      sheet(wishSheet, wishCols, [
        for (final w in s.wishlist)
          [_t(w.id), _t(w.category), _t(w.name), _money(w.price), _t(w.detail), _t(w.bought ? 'نعم' : '')],
      ]);
    }
    x.delete(first);
    return x.encode()!;
  }

  Future<void> share({required bool shop, required bool wish}) async {
    final dir = await getTemporaryDirectory();
    final what = shop && wish ? 'المشتريات' : (shop ? 'التسوق' : 'المقتنيات');
    final f = File('${dir.path}/$what-${dayString(DateTime.now())}.xlsx');
    await f.writeAsBytes(build(shop: shop, wish: wish));
    await SharePlus.instance.share(ShareParams(files: [XFile(f.path)], text: 'قائمة $what من تطبيق مالي'));
  }

  Future<String> pickAndImport() async {
    final files = await FilePicker.pickFiles(type: FileType.any);
    if (files.isEmpty) return 'لم يتم اختيار ملف';
    try {
      return await importBytes(await files.first.readAsBytes());
    } catch (e) {
      return 'تعذّر قراءة الملف: تأكد أنه ملف Excel (.xlsx)';
    }
  }

  // ---------------- import ----------------

  static String _cell(List<Data?> row, int? col) {
    if (col == null || col >= row.length) return '';
    final v = row[col]?.value;
    if (v == null) return '';
    if (v is DoubleCellValue) {
      final d = v.value;
      return d == d.roundToDouble() ? d.toInt().toString() : d.toString();
    }
    return v.toString().trim();
  }

  /// Rows of a sheet as maps keyed by the header names.
  static List<Map<String, String>> _rows(Excel x, String name) {
    final sh = x.tables[name];
    if (sh == null || sh.rows.isEmpty) return const [];
    final header = <String, int>{};
    for (var c = 0; c < sh.rows.first.length; c++) {
      final h = _cell(sh.rows.first, c);
      if (h.isNotEmpty) header[h] = c;
    }
    return [
      for (final r in sh.rows.skip(1)) {for (final e in header.entries) e.key: _cell(r, e.value)},
    ];
  }

  static int? _price(String v) => v.trim().isEmpty ? null : parseMoney(v);
  static bool _yes(String v) => const ['نعم', 'yes', 'y', '1', 'true', '✓'].contains(v.trim().toLowerCase());

  Future<String> importBytes(List<int> bytes) async {
    final x = Excel.decodeBytes(bytes);
    final parts = <String>[];

    final shopRows = _rows(x, shopSheet).where((r) => (r['الصنف'] ?? '').isNotEmpty).toList();
    if (shopRows.isNotEmpty) {
      final byId = {for (final i in s.shopItems) i.id: i};
      final byName = {for (final i in s.shopItems) foldAr(i.name): i};
      final sections = <String>[];
      final subs = <String, List<String>>{};
      final out = <ShopItem>[];
      var added = 0, changed = 0;
      for (var k = 0; k < shopRows.length; k++) {
        final r = shopRows[k];
        final name = r['الصنف']!;
        final section = r['القسم'] ?? '';
        final sub = r['القسم الفرعي'] ?? '';
        if (!sections.contains(section)) sections.add(section);
        final secSubs = subs.putIfAbsent(section, () => []);
        if (!secSubs.contains(sub)) secSubs.add(sub);
        final old = byId[r['المعرّف'] ?? ''] ?? byName[foldAr(name)];
        final std = int.tryParse(r['الكمية المعتادة'] ?? '') ?? old?.stdQty ?? 1;
        final item = (old ?? ShopItem(id: newId(), name: name)).copyWith(
          name: name,
          section: section,
          subsection: sub,
          qty: r['الوحدة'] ?? '',
          stdQty: std < 1 ? 1 : std,
          note: r['ملاحظة'] ?? '',
          sectionPos: sections.indexOf(section),
          subPos: secSubs.indexOf(sub),
          pos: k,
        );
        if (old == null) {
          added++;
        } else if (old.name != item.name ||
            old.section != item.section ||
            old.subsection != item.subsection ||
            old.qty != item.qty ||
            old.stdQty != item.stdQty ||
            old.note != item.note) {
          changed++;
        }
        out.add(item);
        byName[foldAr(name)] = item;
        byId[item.id] = item;
      }
      await s.importShopItems(out);
      parts.add('التسوق: $added جديد، $changed معدّل');

      final brandRows = _rows(x, brandSheet).where((r) => (r['الماركة'] ?? '').isNotEmpty).toList();
      if (brandRows.isNotEmpty) {
        final itemByName = {for (final i in s.shopItems) foldAr(i.name): i};
        final brands = <ShopBrand>[];
        var bAdded = 0, skipped = 0;
        for (final r in brandRows) {
          final item = s.shopItem(r['معرّف الصنف'] ?? '') ?? itemByName[foldAr(r['الصنف'] ?? '')];
          if (item == null) {
            skipped++;
            continue;
          }
          final old =
              s.shopBrands.where((b) => b.id == r['المعرّف']).firstOrNull ??
              s
                  .brandsOf(item.id)
                  .where((b) => foldAr(b.brand) == foldAr(r['الماركة']!) && b.size == (r['الحجم'] ?? ''))
                  .firstOrNull;
          if (old == null) bAdded++;
          brands.add(
            ShopBrand(
              id: old?.id ?? newId(),
              itemId: item.id,
              brand: r['الماركة']!,
              size: r['الحجم'] ?? '',
              store: r['المتجر'] ?? '',
              price: _price(r['السعر'] ?? ''),
              prevPrice: old?.prevPrice,
              priceDate: old?.priceDate,
              rating: (int.tryParse(r['التقييم (0-5)'] ?? '') ?? 0).clamp(0, 5),
              comment: r['تعليق'] ?? '',
              barcode: r['الباركود'] ?? '',
              preferred: _yes(r['مفضلة'] ?? ''),
            ),
          );
        }
        await s.importBrands(brands);
        parts.add('الماركات: $bAdded جديدة${skipped > 0 ? '، $skipped بلا صنف معروف' : ''}');
      }
    }

    final wishRows = _rows(x, wishSheet).where((r) => (r['الغرض'] ?? '').isNotEmpty).toList();
    if (wishRows.isNotEmpty) {
      final byId = {for (final w in s.wishlist) w.id: w};
      final byName = {for (final w in s.wishlist) foldAr(w.name): w};
      final cats = <String>[];
      final out = <WishItem>[];
      var added = 0;
      for (var k = 0; k < wishRows.length; k++) {
        final r = wishRows[k];
        final cat = r['التصنيف'] ?? '';
        if (!cats.contains(cat)) cats.add(cat);
        final old = byId[r['المعرّف'] ?? ''] ?? byName[foldAr(r['الغرض']!)];
        if (old == null) added++;
        final bought = _yes(r['تم الشراء'] ?? '');
        out.add(
          WishItem(
            id: old?.id ?? newId(),
            category: cat,
            name: r['الغرض']!,
            detail: r['التفاصيل'] ?? '',
            price: _price(r['السعر'] ?? ''),
            bought: bought,
            boughtDate: bought ? (old?.boughtDate ?? DateTime.now()) : null,
            requestedBy: old?.requestedBy ?? '',
            pos: k,
            catPos: cats.indexOf(cat),
          ),
        );
      }
      await s.importWishes(out);
      parts.add('المقتنيات: $added جديد، ${out.length - added} محدَّث');
    }

    if (parts.isEmpty) return 'لم أجد أوراق «التسوق» أو «المقتنيات» في الملف';
    return 'تم الاستيراد. ${parts.join(' · ')}';
  }
}
