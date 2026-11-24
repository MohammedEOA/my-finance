import '../data/purchases.dart';

/// A pack size read from what was typed («500 غ», «1.5 لتر», «6×330 مل»,
/// «30 حبة»), in kilograms, liters or pieces.
class PackSize {
  final double amount;

  /// `كغ`, `لتر` or `حبة`.
  final String unit;
  const PackSize(this.amount, this.unit);

  @override
  String toString() => '${double.parse(amount.toStringAsFixed(4))} $unit';
}

const _units = <String, (String, double)>{
  'كيلوجرام': ('كغ', 1),
  'كيلوغرام': ('كغ', 1),
  'كيلو': ('كغ', 1),
  'كجم': ('كغ', 1),
  'كغ': ('كغ', 1),
  'كلغ': ('كغ', 1),
  'kg': ('كغ', 1),
  'جرام': ('كغ', .001),
  'غرام': ('كغ', .001),
  'جم': ('كغ', .001),
  'غم': ('كغ', .001),
  'غ': ('كغ', .001),
  'ج': ('كغ', .001),
  'g': ('كغ', .001),
  'gm': ('كغ', .001),
  'مليلتر': ('لتر', .001),
  'ملي': ('لتر', .001),
  'مل': ('لتر', .001),
  'ml': ('لتر', .001),
  'لترات': ('لتر', 1),
  'لتر': ('لتر', 1),
  'ل': ('لتر', 1),
  'l': ('لتر', 1),
  'حبات': ('حبة', 1),
  'حبه': ('حبة', 1),
  'حبة': ('حبة', 1),
  'قطع': ('حبة', 1),
  'قطعة': ('حبة', 1),
  'قطعه': ('حبة', 1),
  'رول': ('حبة', 1),
  'لفة': ('حبة', 1),
  'pcs': ('حبة', 1),
  'pc': ('حبة', 1),
};

String _latin(String s) {
  const ar = '٠١٢٣٤٥٦٧٨٩', fa = '۰۱۲۳۴۵۶۷۸۹';
  final b = StringBuffer();
  for (final c in s.split('')) {
    final i = ar.indexOf(c), j = fa.indexOf(c);
    b.write(i >= 0 ? '$i' : (j >= 0 ? '$j' : (c == '٫' ? '.' : c)));
  }
  return b.toString();
}

/// Null when no number with a known unit is in [text].
PackSize? parsePackSize(String text) {
  var t = _latin(text.toLowerCase()).replaceAll(',', '.');
  // «كيلو» or «لتر» with no number: one.
  final words = RegExp(r'(\d+(?:\.\d+)?)?\s*([a-zء-ي]+)');
  // «6×330 مل», «6 حبات × 330 مل»: packs of one size.
  var times = 1.0;
  final mult = RegExp(r'(\d+)\s*(?:حبات|حبة|علب|علبة|قطع)?\s*[x×*]\s*(?=\d)').firstMatch(t);
  if (mult != null) {
    times = double.parse(mult.group(1)!);
    t = t.replaceRange(mult.start, mult.end, '');
  }
  PackSize? found;
  for (final m in words.allMatches(t)) {
    final unit = _units[m.group(2)];
    if (unit == null) continue;
    final n = m.group(1) == null ? 1.0 : double.parse(m.group(1)!);
    if (n <= 0) continue;
    // A weight or volume wins over a count («12 حبة 1 كغ» is 1 كغ).
    if (found != null && unit.$1 == 'حبة') continue;
    found = PackSize(n * unit.$2 * times, unit.$1);
    if (unit.$1 != 'حبة') break;
  }
  return found;
}

/// «للكيلو», «للتر», «للحبة».
String unitLabel(String unit) => switch (unit) {
  'كغ' => 'للكيلو',
  'لتر' => 'للتر',
  _ => 'للحبة',
};

/// The price for one kilogram, liter or piece (halalas, rounded).
int? unitPriceOf(int? price, String size) {
  final p = parsePackSize(size);
  if (price == null || p == null) return null;
  return (price / p.amount).round();
}

/// The brands of a product side by side by the price of one unit.
class UnitCompare {
  /// The unit most priced brands share (`كغ`, `لتر`, `حبة`).
  final String unit;

  /// Price per unit for each brand that has one in [unit], cheapest first.
  final List<(ShopBrand, int)> ranked;

  /// Priced brands whose size is missing or not understood.
  final List<ShopBrand> noSize;

  /// Priced brands with a size in another unit (cannot be compared).
  final List<ShopBrand> otherUnit;
  const UnitCompare(this.unit, this.ranked, this.noSize, this.otherUnit);

  /// How much cheaper the cheapest is than the dearest, in percent.
  int get saving => ranked.length < 2 || ranked.last.$2 == 0
      ? 0
      : ((ranked.last.$2 - ranked.first.$2) * 100 / ranked.last.$2).round();
}

/// Null when fewer than two brands have a price.
UnitCompare? compareUnits(List<ShopBrand> brands) {
  final priced = brands.where((b) => b.price != null).toList();
  if (priced.length < 2) return null;
  final sizes = {for (final b in priced) b.id: parsePackSize(b.size)};
  final count = <String, int>{};
  for (final p in sizes.values.nonNulls) {
    count[p.unit] = (count[p.unit] ?? 0) + 1;
  }
  final unit = count.entries.fold<MapEntry<String, int>?>(null, (a, e) => a == null || e.value > a.value ? e : a)?.key;
  final ranked = <(ShopBrand, int)>[
    for (final b in priced)
      if (sizes[b.id] case final p? when p.unit == unit) (b, (b.price! / p.amount).round()),
  ]..sort((a, b) => a.$2.compareTo(b.$2));
  return UnitCompare(
    unit ?? '',
    ranked,
    [
      for (final b in priced)
        if (sizes[b.id] == null) b,
    ],
    [
      for (final b in priced)
        if (sizes[b.id] case final p? when p.unit != unit) b,
    ],
  );
}
