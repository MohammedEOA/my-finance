import 'dart:async';
import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../data/db.dart';
import '../util/format.dart';
import 'price_guide.dart';
import 'price_kinds.dart';

export 'price_kinds.dart' show kindLabel, titleWords;

/// Looking up the cheapest price of a product on store websites, with no paid
/// service: the phone opens each store's search page, reads the prices off it
/// ([priceExtractJs]), and keeps what it found on this phone only.

/// A store search page. [url] holds `{q}` where the search words go.
class PriceSource {
  final String id;
  final String name;
  final String url;

  /// grocery, devices, pharmacy, care (beauty shops) or all: which products it
  /// is searched for, see [PriceWant.searchedAt].
  final String kind;
  final bool on;

  /// It lists many shops (Google Shopping, Pricena): each result names its seller.
  final bool many;

  const PriceSource(this.id, this.name, this.url, {this.kind = 'all', this.on = true, this.many = false});

  String urlFor(String q) => url.replaceAll('{q}', Uri.encodeQueryComponent(q));

  bool forKind(String k) => kind == 'all' || kind == k;

  PriceSource copyWith({String? name, String? url, String? kind, bool? on}) =>
      PriceSource(id, name ?? this.name, url ?? this.url, kind: kind ?? this.kind, on: on ?? this.on, many: many);

  Map<String, Object?> toJson() => {'id': id, 'name': name, 'url': url, 'kind': kind, 'on': on, 'many': many};

  factory PriceSource.fromJson(Map<String, dynamic> m) => PriceSource(
    m['id'] as String,
    m['name'] as String,
    m['url'] as String,
    kind: (m['kind'] as String?) ?? 'all',
    on: m['on'] != false,
    many: m['many'] == true,
  );

  /// Stores whose search pages were tried and read right (2026-12-30): their
  /// links are not learnt anew.
  static const known = {'amazon', 'panda', 'tamimi', 'danube', 'nahdi', 'goldenscent'};

  /// Links of earlier versions that no longer work; Nana closed its web shop.
  static const _old = {
    'https://shop.tamimimarkets.com/ar/search?query={q}': 'tamimi',
    'https://panda.sa/ar/search?q={q}': 'panda',
    'https://www.panda.sa/ar/search?q={q}': 'panda',
  };
  static List<PriceSource> renewed(List<PriceSource> list) => [
    for (final s in list)
      if (!(s.id == 'nana' && s.url.contains('nana.sa')))
        _old[s.url] == s.id ? s.copyWith(url: defaults.firstWhere((d) => d.id == s.id).url) : s,
    // Pharmacies and beauty shops came later than the list he has saved.
    if (!list.any((s) => _health.contains(s.kind))) ...defaults.where((d) => _health.contains(d.kind)),
  ];
  static const _health = {'pharmacy', 'care'};

  static const defaults = [
    PriceSource('google', 'قوقل للتسوق', 'https://www.google.com/search?tbm=shop&gl=sa&hl=ar&q={q}', many: true),
    PriceSource('pricena', 'برايسنا', 'https://sa.pricena.com/ar/search?s={q}', many: true),
    PriceSource('amazon', 'أمازون', 'https://www.amazon.sa/s?k={q}&language=ar_AE'),
    PriceSource('noon', 'نون', 'https://www.noon.com/saudi-ar/search/?q={q}'),
    PriceSource('carrefour', 'كارفور', 'https://www.carrefourksa.com/mafsau/ar/search?keyword={q}'),
    PriceSource('tamimi', 'التميمي', 'https://www.tamimimarkets.com/search?q={q}', kind: 'grocery'),
    PriceSource('danube', 'الدانوب', 'https://danube.sa/ar/search?query={q}', kind: 'grocery'),
    PriceSource('panda', 'بنده', 'https://panda.sa/ar/plp?search_key={q}', kind: 'grocery'),
    PriceSource('lulu', 'لولو', 'https://gcc.luluhypermarket.com/ar-sa/search/?q={q}'),
    PriceSource('jarir', 'جرير', 'https://www.jarir.com/sa-ar/catalogsearch/result?search={q}', kind: 'devices'),
    PriceSource('extra', 'إكسترا', 'https://www.extra.com/ar-sa/search/?text={q}', kind: 'devices'),
    PriceSource('nahdi', 'النهدي', 'https://www.nahdionline.com/ar-sa/search?query={q}', kind: 'pharmacy'),
    PriceSource('dawaa', 'الدواء', 'https://www.al-dawaa.com/ar/search?text={q}', kind: 'pharmacy'),
    PriceSource('whites', 'وايتس', 'https://www.whites.sa/ar-sa/search?q={q}', kind: 'pharmacy'),
    PriceSource('goldenscent', 'قولدن سنت', 'https://www.goldenscent.com/ar/search?q={q}', kind: 'care'),
    PriceSource('niceone', 'نايس ون', 'https://niceonesa.com/ar/search?q={q}', kind: 'care'),
  ];
}

/// A product as one search page showed it.
class PriceOffer {
  final String sourceId;
  final String store; // the source's name, or the seller on a page of many shops
  final String title;
  final int price; // halalas
  final String url;
  final String image;
  const PriceOffer(this.sourceId, this.store, this.title, this.price, this.url, {this.image = ''});

  Map<String, Object?> toJson() => {
    'i': sourceId,
    's': store,
    't': title,
    'p': price,
    'u': url,
    if (image.isNotEmpty) 'g': image,
  };

  factory PriceOffer.fromJson(Map<String, dynamic> m) =>
      PriceOffer('${m['i']}', '${m['s']}', '${m['t']}', m['p'] as int, '${m['u'] ?? ''}', image: '${m['g'] ?? ''}');
}

/// How well an offer fits the product looked for.
enum PriceMatch {
  /// Same brand and same size (or no size given).
  exact,

  /// Same brand, another or unknown size.
  brand,

  /// Same product name, another or unknown brand.
  other,

  /// Something else made with it or named after it: «بسبوسة قشطة» for «قشطة».
  kind,
}

/// What the product looked for is.
class PriceWant {
  final String key; // see PriceMemory
  final String name;
  final String brand;
  final String size;

  /// grocery or devices: which sources are searched.
  final String kind;

  /// Search words typed by hand, instead of the name, brand and size.
  final String? words;

  /// Prices found may be kept on their own: the brand asked for is still the product's.
  final bool keep;

  /// The size written on the brand itself, whatever sizes were picked.
  final String ownSize;

  /// Kinds picked for this product, see [kindsOf]: «f:canned», «v:red».
  final List<String> types;

  /// Words that rule a result out.
  final List<String> not;

  /// The brand set on the list, whatever is compared now ([brand] may be several, «أ|ب»).
  final String ownBrand;

  /// [brand] was picked on the price page, all brands included.
  final bool brandPicked;

  /// Where it is on the shopping list, which tells dry beans from canned.
  final String place;

  /// What he means by this product, when his guide file says it.
  final PriceGuide? guide;
  const PriceWant(
    this.key,
    this.name, {
    this.brand = '',
    this.size = '',
    this.kind = 'grocery',
    this.words,
    this.keep = true,
    this.ownSize = '',
    this.types = const [],
    this.not = const [],
    this.ownBrand = '',
    this.brandPicked = false,
    this.place = '',
    this.guide,
  });

  static final _pharmacy = RegExp(r'^(?:ال)?(?:صيدلي|ادويه|دواء|علاج)');
  static final _care = RegExp(r'^(?:ال)?(?:عنايه (?:بالجسم|بالبشره|بالشعر|شخصيه|الشخصيه)|تجميل|مكياج|عطور)');

  /// Medicines are looked for in pharmacies, not at the grocer's; what cares for
  /// the body in beauty shops and pharmacies too.
  bool searchedAt(PriceSource s) {
    if (kind != 'grocery') return s.forKind(kind);
    final at = foldAr(place).trim();
    if (_pharmacy.hasMatch(at)) {
      return s.kind == 'pharmacy' || s.kind == 'all' && !const {'carrefour', 'lulu'}.contains(s.id);
    }
    return s.forKind('grocery') || PriceSource._health.contains(s.kind) && _care.hasMatch(at);
  }

  /// With what his guide file says of it.
  PriceWant guided(PriceGuide? g) => copyWith(guide: g);

  PriceWant copyWith({
    String? name,
    String? brand,
    String? size,
    String? words,
    bool? keep,
    PriceFilter? filter,
    PriceGuide? guide,
  }) {
    final f = filter;
    return PriceWant(
      key,
      name ?? this.name,
      brand: f == null ? brand ?? this.brand : f.brands?.join('|') ?? ownBrand,
      size: size ?? this.size,
      kind: kind,
      words: words ?? this.words,
      keep: keep ?? this.keep,
      ownSize: ownSize,
      types: f?.types ?? types,
      not: f?.not ?? not,
      ownBrand: ownBrand,
      brandPicked: f == null ? brandPicked : f.brands != null,
      place: place,
      // Other words were typed: the guide speaks of the product, not of them.
      guide: words == null ? guide ?? this.guide : null,
    );
  }

  /// The same without the words ruled out, so taking one back needs no new search.
  PriceWant get open =>
      not.isEmpty ? this : copyWith(filter: PriceFilter(types, brandPicked ? brands : null, const []));

  List<String> get brands => brandsOfText(brand);

  /// Whether [title] has a word ruled out.
  bool excludes(String title) {
    if (not.isEmpty) return false;
    final t = titleWords(title).map(_stem).toSet();
    return not.any((w) => t.contains(_stem(foldAr(w))));
  }

  ProductSense get sense => ProductSense(name, place, form: guide?.form ?? '');

  /// Whether [title] is of a kind wanted: the product itself, in the forms and
  /// variants picked, or else in the form it is usually bought in.
  bool rightKind(String title) {
    if (kind != 'grocery') return true;
    final z = sizeOf(title);
    if (guide case final g?) {
      // A kind picked by hand is not ruled out by the guide.
      final but = [for (final t in types) kindWords(t)];
      return !g.rulesOut(title, but: but) && fitsPicked(sense, types, title, grams: z?.unit == 'g' ? z!.amount : null);
    }
    return !sense.isOther(title) && fitsPicked(sense, types, title, grams: z?.unit == 'g' ? z!.amount : null);
  }

  /// The search words for a site that gathers many shops: the form is said too,
  /// so that it does not answer with cans when dry beans are wanted.
  String get wideQuery {
    if (words != null || kind != 'grocery' || guide != null) return query;
    final forms = types.where((t) => t.startsWith('f:')).toList();
    final f = forms.isEmpty ? (sense.legume ? sense.form?.id : null) : (forms.length == 1 ? forms.first : null);
    final plain = query.replaceAll(RegExp(r'\([^)]*\)?'), ' ').replaceAll(RegExp(r'\s+'), ' ').trim();
    return f == null || plain.contains(kindLabel(f)) ? plain : '$plain ${kindLabel(f)}';
  }

  PriceWant withSize(String v) => copyWith(size: v);

  /// The sizes wanted: one, or several that suit him («1 كجم|2 كجم»).
  List<PackSize> get sizes => sizesOf(size);

  /// The size worn, when one is written: «مقاس 4», or «4» alone where the size goes.
  String? get fit {
    for (final x in [size, ownSize, words ?? '']) {
      if (fitOf(x) ?? (x == words ? null : fitOf(_bareFit.hasMatch(latinDigits(x)) ? 'size $x' : '')) case final f?) {
        return f;
      }
    }
    return null;
  }

  static final _bareFit = RegExp(r'^\s*\+?\d\+?\s*$');

  /// The same product looked for with the words [typed]: each word must be in a
  /// result («كامل الدسم» leaves low-fat out), and a size typed is the size wanted.
  PriceWant typed(String typed) {
    if (typed.trim() == query) return this;
    final z = sizeOf(typed);
    final branded = brand.trim().isNotEmpty && _hasBrand(typed, brand);
    final own = {for (final b in brands) ..._words(b)};
    final alias = {for (final b in brands) ?_aliasOf(b)};
    final rest = _words(typed).where(
      (w) =>
          !(branded && (own.contains(w) || alias.contains(w))) &&
          !_sizeWord.hasMatch(w) &&
          !(fitOf(typed) != null && w == 'مقاس'),
    );
    return copyWith(
      name: rest.join(' '),
      brand: branded || brandPicked ? brand : '',
      size: z?.label ?? size,
      words: typed.trim(),
      keep: branded || brandPicked || brand.trim().isEmpty,
    );
  }

  /// The words for a shop whose products are written in English.
  String get latinQuery {
    if (words != null || guide == null || guide!.en.isEmpty) return query;
    final b = brand.contains('|') || brand.trim().isEmpty
        ? ''
        : guide!.brandWord(brand, latin: true) ?? _aliasOf(brand) ?? brand;
    return [guide!.en, b, if (fit case final f?) 'size $f'].where((x) => x.isNotEmpty).join(' ');
  }

  String get query =>
      words ??
      [
        guide?.ar.isNotEmpty == true ? guide!.ar : name.replaceAll(RegExp(r'\s*\([^)]*\)?'), ''),
        if (!brand.contains('|')) guide?.brandWord(brand) ?? brand,
        if (!size.contains('|') && !_bareFit.hasMatch(latinDigits(size))) size,
        if (fit case final f? when fitOf(size) == null) 'مقاس $f',
      ].where((x) => x.trim().isNotEmpty).join(' ');
}

// ---------------------------------------------------------------- parsing

final _cur = r'(?:SAR|SR|ر\.?\s?س\.?|ريال|﷼|\u20C1)';
final _num = r'(\d{1,3}(?:,\d{3})+(?:\.\d{1,2})?|\d+(?:\.\d{1,2})?)';
final _priceA = RegExp('$_cur\\s*$_num', caseSensitive: false);
final _priceB = RegExp('$_num\\s*$_cur', caseSensitive: false);
final _priceBare = RegExp(
  r'^\s*'
  '$_num'
  r'\s*$',
);

/// Halalas of the first price in [text] ("SAR 12.50", "١٢٫٥٠ ر.س", "1,299 ريال").
/// A plain number counts only when [bare] (a price field with no currency).
int? parsePrice(String text, {bool bare = false}) {
  final t = latinDigits(text);
  final m = _priceA.firstMatch(t) ?? _priceB.firstMatch(t) ?? (bare ? _priceBare.firstMatch(t) : null);
  if (m == null) return null;
  final v = double.tryParse(m.group(1)!.replaceAll(',', ''));
  if (v == null || v <= 0 || v > 1000000) return null;
  return (v * 100).round();
}

/// A pack size: what one piece holds (millilitres, grams or pieces) and how
/// many pieces are sold together. «6 × 170 جم» is not the same product as «1 كجم».
class PackSize {
  final double amount;
  final String unit; // ml, g, pc
  final int count;
  const PackSize(this.amount, this.unit, [this.count = 1]);

  bool same(PackSize o) => unit == o.unit && count == o.count && (amount - o.amount).abs() <= max(0.5, amount * 0.02);

  double get total => amount * count;

  /// «170 جم», «1.5 لتر», «6 × 170 جم»; [sizeOf] reads it back.
  String get label {
    final big = unit != 'pc' && amount >= 1000;
    final n = big ? amount / 1000 : amount;
    final shown = n == n.roundToDouble() ? '${n.round()}' : '${double.parse(n.toStringAsFixed(3))}';
    final u = switch (unit) {
      'ml' => big ? 'لتر' : 'مل',
      'g' => big ? 'كجم' : 'جم',
      _ => 'حبة',
    };
    return count > 1 ? '$count × $shown $u' : '$shown $u';
  }

  @override
  String toString() => label;
}

const _end = r'(?![a-z\u0621-\u064A])';
const _start = r'(?<![a-z\u0621-\u064A])';
const _gram = r'(?:جرامات|جرام|غرامات|غرام|جم|غم|ج|غ|grams?|gms?|gm|gr|g)';
const _kilo = r'(?:كيلو\s?جرام|كجرام|كغرام|كيلو\s?غرام|كيلو|كجم|كغم|كغ|كج|ك|kgs?|kilo)';
const _milli = r'(?:ملي\s?لتر|مللي|ملل|ملي|مل|ml)';
const _litre = r'(?:لترات|لتر|ل|litres?|liters?|ltr|lt|l)';
const _piece =
    r'(?:حبات|حبه|حبا|قطعه|قطع|عبوات|عبوه|علبه|علب|اكياس|كيس|رولات|رول|لفات|لفه|مناديل|منديل|كبسولات|كبسوله|ح|pcs?|pieces?|packs?|rolls?|sachets?|capsules?|tissues?)';
final _amountRe = RegExp('(\\d+(?:\\.\\d+)?)\\s*(?:($_milli)|($_litre)|($_kilo)|($_gram))$_end', caseSensitive: false);
final _oneKiloRe = RegExp('$_start(?:كيلو|كجم|kg)$_end', caseSensitive: false);
final _oneLitreRe = RegExp('$_start(?:لتر)$_end', caseSensitive: false);
final _pieceRe = RegExp('(\\d+)\\s*$_piece$_end', caseSensitive: false);
final _countBefore = RegExp(r'(\d+)\s*[x×*]\s*$', caseSensitive: false);
final _countAfter = RegExp(r'^\s*[x×*]\s*(\d+)', caseSensitive: false);
final _packOf = RegExp(
  '$_start(?:عبوه|عبوات|باك|طقم|شده|شد|كرتون|pack|set|box)\\s*(?:متعدده)?\\s*(?:من|of)?\\s*(\\d+)',
  caseSensitive: false,
);

/// The size written in [text]: «1.5 لتر», «6*170جرام», «150 جم، عبوة من 6», «كجم».
PackSize? sizeOf(String text) {
  if (_sizeCache.containsKey(text)) return _sizeCache[text];
  if (_sizeCache.length > 4000) _sizeCache.clear();
  return _sizeCache[text] = _readSize(text);
}

final _sizeCache = <String, PackSize?>{};

PackSize? _readSize(String text) {
  final t = foldAr(latinDigits(text));
  final m = _amountRe.firstMatch(t);
  if (m == null) {
    if (_oneKiloRe.hasMatch(t)) return const PackSize(1000, 'g');
    if (_oneLitreRe.hasMatch(t)) return const PackSize(1000, 'ml');
    final p = _pieceRe.firstMatch(t);
    if (p == null) return null;
    // «10 × 150 منديل» is 1500.
    final n = int.tryParse(_countBefore.firstMatch(t.substring(0, p.start))?.group(1) ?? '') ?? 1;
    return PackSize(double.parse(p.group(1)!), 'pc', n < 1 || n > 200 ? 1 : n);
  }
  var v = double.parse(m.group(1)!);
  if (m.group(3) != null || m.group(4) != null) v *= 1000;
  final unit = m.group(2) != null || m.group(3) != null ? 'ml' : 'g';
  final before = t.substring(0, m.start), after = t.substring(m.end);
  int? n(RegExp r, String from) => int.tryParse(r.firstMatch(from)?.group(1) ?? '');
  final count =
      n(_countBefore, before) ??
      n(_countAfter, after) ??
      n(_pieceRe, after) ??
      n(_pieceRe, before) ??
      _packCount(before, after);
  return PackSize(v, unit, count == null || count < 1 || count > 200 ? 1 : count);
}

/// «عبوة من 6» after the size, or before it unless the number is the size itself («عبوة 150 جم»).
int? _packCount(String before, String after) =>
    int.tryParse(_packOf.firstMatch(after)?.group(1) ?? '') ?? int.tryParse(_packOf.firstMatch(before)?.group(1) ?? '');

/// Sizes kept as one text, their labels parted by «|».
final _fitRe = RegExp(
  r'(?:مقاس|قياس|المرحله|\bsize|\bstage)[^\d+|]{0,14}(\+?)(\d)(\+?)(?!\d|\.\d|\s*[-–]\s*\d)',
  caseSensitive: false,
);

/// The size worn that [text] names, as nappies have: «مقاس ٤ كبير» is 4, «Size 4+» is 4+.
String? fitOf(String text) {
  final m = _fitRe.firstMatch(foldAr(latinDigits(text)));
  return m == null ? null : '${m[2]}${m[1]!.isEmpty && m[3]!.isEmpty ? '' : '+'}';
}

List<PackSize> sizesOf(String text) => [for (final p in text.split('|')) ?sizeOf(p)];

String sizesText(Iterable<PackSize> sizes) => sizes.map((z) => z.label).join('|');

/// Halalas for one kilo, one litre or one piece of what [title] names, to
/// compare packs of different sizes; null when it names no size.
int? unitPrice(int price, String title) {
  final z = sizeOf(title);
  if (z == null || z.total <= 0) return null;
  return (price / z.total * (z.unit == 'pc' ? 1 : 1000)).round();
}

/// «للكيلو», «للتر» or «للحبة».
String unitWord(String title) => switch (sizeOf(title)?.unit) {
  'g' => 'للكيلو',
  'ml' => 'للتر',
  _ => 'للحبة',
};

/// The sizes among [titles], the most common first.
List<PackSize> sizesIn(Iterable<String> titles) {
  final found = <PackSize, int>{};
  for (final t in titles) {
    final z = sizeOf(t);
    if (z == null) continue;
    final same = found.keys.where(z.same).firstOrNull ?? z;
    found[same] = (found[same] ?? 0) + 1;
  }
  final list = found.keys.toList()
    ..sort((a, b) => found[a] != found[b] ? found[b]!.compareTo(found[a]!) : a.total.compareTo(b.total));
  return list;
}

/// Brand names stores write in English for what is written in Arabic.
const _brandAliases = {
  'كيري': 'kiri',
  'لورباك': 'lurpak',
  'انكور': 'anchor',
  'بريزيدنت': 'president',
  'نيدو': 'nido',
  'رينبو': 'rainbow',
  'العلالي': 'al alali',
  'السعودية': 'saudia',
  'هالي': 'haley',
  'حدائق كاليفورنيا': 'california garden',
  'المهباج': 'almehbaj',
  'المراعي': 'almarai',
  'نادك': 'nadec',
  'الصافي': 'safi',
  'ندى': 'nada',
  'لونا': 'luna',
  'بوك': 'puck',
  'كرافت': 'kraft',
  'نستله': 'nestle',
  'ابو كاس': 'abu kass',
  'الوطنية': 'alwataniya',
  'فاين': 'fine',
  'تايد': 'tide',
  'بيرسيل': 'persil',
  'كلوركس': 'clorox',
  'هاينز': 'heinz',
  'قودي': 'goody',
  'السنبلة': 'sunbulah',
  'الفوزان': 'alfozan',
  'عافية': 'afia',
  'اريال': 'ariel',
  'داوني': 'downy',
  'فيري': 'fairy',
  'ديتول': 'dettol',
  'كولجيت': 'colgate',
  'بانتين': 'pantene',
  'دوف': 'dove',
  'لوزين': 'luzain',
  'نوفا': 'nova',
  'بيريه': 'berain',
  'اكوافينا': 'aquafina',
  'سامسونج': 'samsung',
  'ابل': 'apple',
  'شاومي': 'xiaomi',
  'هواوي': 'huawei',
  'لينوفو': 'lenovo',
  'سوني': 'sony',
  'فيليبس': 'philips',
  'باناسونيك': 'panasonic',
};

final _sizeWord = RegExp('^(?:$_gram|$_kilo|$_milli|$_litre|$_piece|x)\$', caseSensitive: false);

List<String> _words(String s) =>
    foldAr(s).split(RegExp(r'[\s\-_/،,.()]+')).where((w) => w.length >= 2 && !RegExp(r'^\d').hasMatch(w)).toList();

String? _aliasOf(String brand) => _foldedAliases[foldAr(brand)];
final _foldedAliases = {for (final e in _brandAliases.entries) foldAr(e.key): e.value};

List<String> brandsOfText(String brand) => brand.split('|').map((b) => b.trim()).where((b) => b.isNotEmpty).toList();

/// Whether [title] names any of the brands in [brand].
bool _hasBrand(String title, String brand, {PriceGuide? guide}) {
  final t = foldAr(title);
  final all = brandsOfText(brand);
  if (all.isEmpty) return true;
  return all.any((b) {
    final words = _words(b);
    if (words.isEmpty || words.every(t.contains)) return true;
    if (guide?.hasBrand(title, b) ?? false) return true;
    final alias = _aliasOf(b);
    return alias != null && t.contains(alias);
  });
}

String _stem(String w) => w.length > 3 && w.startsWith('ال') ? w.substring(2) : w;

/// Brands written on the person's own lists, known besides [_brandAliases].
Set<String> knownBrands = {};

/// Brands named in [titles], the most frequent first.
List<String> brandsIn(Iterable<String> titles, {Iterable<String> also = const [], PriceWant? want}) {
  final names = <String, String>{}; // folded → as written
  for (final b in [...also, ...knownBrands, ...wordsAs('b'), ..._brandAliases.keys]) {
    if (foldAr(b.trim()).length > 2) names.putIfAbsent(foldAr(b.trim()), () => b.trim());
  }
  String line(String x) => ' ${titleWords(x).map(_stem).join(' ')} ';
  final found = <String, int>{};
  for (final t in titles.map(line)) {
    for (final n in names.values) {
      final alias = _aliasOf(n);
      if (line(n).trim().isNotEmpty && t.contains(line(n)) || alias != null && t.contains(line(alias))) {
        found[n] = (found[n] ?? 0) + 1;
      }
    }
  }
  // Makers not known: words before the product's name in two titles or more.
  if (want != null && want.kind == 'grocery') {
    final guesses = <String, int>{};
    for (final t in titles) {
      final known = {
        for (final n in found.keys)
          for (final w in titleWords(n)) _stem(w),
      };
      final g = want.sense.brandGuess(
        t,
        (w) => _plainWord.hasMatch(w) || _sizeWord.hasMatch(w) || known.contains(_stem(w)),
      );
      if (g != null) guesses[g] = (guesses[g] ?? 0) + 1;
    }
    for (final e in guesses.entries) {
      if (e.value < 2) continue;
      found[e.key.split(' ').map((w) => asWritten(w, titles)).join(' ')] = e.value;
    }
  }
  found.removeWhere((b, _) => {'k', 'x'}.contains(wordRoles[foldAr(b)]) && !also.contains(b));
  return found.keys.toList()..sort((a, b) => found[b]!.compareTo(found[a]!));
}

final _plainWord = RegExp(
  '^(?:عرض|عروض|خصم|جديد|طازج|طازجه|عضوي|عضويه|طبيعي|طبيعيه|عبوه|كرتون|باك|طقم|مجموعه|منتج|منتجات|شراء|من|مع|في|او|شركه|اصلي|اصليه|حجم|وزن)\$',
);

/// Kinds to choose between among [titles], see [kindsIn].
List<String> kindsOf(PriceWant want, Iterable<String> titles) => want.kind != 'grocery'
    ? const []
    : kindsIn(want.sense, {
        for (final t in titles)
          if (want.sense.hasSome(t) && !want.sense.isOther(t)) t: sizeOf(t)?.unit == 'g' ? sizeOf(t)!.amount : null,
      });

/// Words repeated in [titles] that are not known to be anything: he may say
/// one is a brand or a kind.
List<String> unknownWords(PriceWant want, Iterable<String> titles, Iterable<String> known) {
  final has = {
    for (final x in known)
      for (final w in titleWords(x)) rootOf(w),
  };
  final seen = <String, int>{};
  for (final t in titles) {
    for (final w in wordsToExclude(want, t).toSet()) {
      if (!has.contains(rootOf(foldAr(w)))) seen[foldAr(w)] = (seen[foldAr(w)] ?? 0) + 1;
    }
  }
  final often = seen.keys.where((w) => seen[w]! >= 2).toList()..sort((a, b) => seen[b]!.compareTo(seen[a]!));
  return [for (final w in often.take(15)) asWritten(w, titles)];
}

/// Words of [title] that can rule it out: not the product's name, its brands or sizes.
List<String> wordsToExclude(PriceWant want, String title) {
  final own = {
    for (final x in [want.name, ...want.brands])
      for (final w in titleWords(x)) _stem(w),
  };
  return {
    for (final w in titleWords(title))
      if (w.length > 2 && !own.contains(_stem(w)) && !_plainWord.hasMatch(w) && !_sizeWord.hasMatch(w))
        asWritten(w, [title]),
  }.toList();
}

/// [word], folded for comparing, the way one of [titles] writes it («بسبوسه» → «بسبوسة»).
String asWritten(String word, Iterable<String> titles) {
  for (final t in titles) {
    if (!foldAr(t).contains(word)) continue;
    for (final raw in t.split(RegExp(r'[^A-Za-z0-9\u0621-\u0652]+'))) {
      if (raw.isNotEmpty && (foldAr(raw) == word || _stem(foldAr(raw)) == word)) return raw;
    }
  }
  return word;
}

/// Sellers abroad: their food prices are no use for a shopping list.
bool sellsFromAbroad(String store) =>
    RegExp(r'^(ebay|اي باي|aliexpress|علي اكسبر[يس]س?|ubuy|يوباي|desertcart|ديزرت ?كارت)').hasMatch(foldAr(store));

/// How [title] fits [want], or null when it is about something else. Every word
/// of the product's name must be there for a full match, so «حليب كامل الدسم»
/// does not take a low-fat one.
PriceMatch? matchOf(PriceWant want, String title) {
  if (want.excludes(title)) return null;
  final bool some, all;
  if (want.kind == 'grocery') {
    all = want.guide?.means(title) ?? want.sense.hasAll(title);
    some = all || want.guide == null && want.sense.hasSome(title);
  } else {
    final t = foldAr(title);
    bool has(String w) => t.contains(w.length > 3 && w.startsWith('ال') ? w.substring(2) : w);
    final name = _words(want.name);
    some = name.isEmpty || name.any(has);
    all = name.every(has);
  }
  final hasBrand = want.brand.trim().isNotEmpty;
  final branded = hasBrand && _hasBrand(title, want.brand, guide: want.guide);
  if (!some && !branded) return null;
  if (!want.rightKind(title)) return PriceMatch.kind;
  if (hasBrand && !branded) return PriceMatch.other;
  if (!all) return branded ? PriceMatch.brand : PriceMatch.other;
  if (want.fit case final f? when fitOf(title) != f) return hasBrand ? PriceMatch.brand : PriceMatch.other;
  final ws = want.sizes;
  if (ws.isEmpty) return PriceMatch.exact;
  final os = sizeOf(title);
  if (os != null && ws.any(os.same)) return PriceMatch.exact;
  return hasBrand ? PriceMatch.brand : (os == null ? PriceMatch.brand : PriceMatch.other);
}

String cleanTitle(String t) => t
    // «إعلان ممول», «الإعلان المدعوم», «Sponsored Ad» before a name.
    .replaceFirst(
      RegExp(
        r'^\s*(?:(?:ال)?إ?ا?علان[\s\u064B-\u0652]*(?:ال)?(?:مُ?مو[\u064B-\u0652]*ل|مدعوم)|sponsored(?:\s+ad)?)\s*[-–—:|،]?\s*',
        caseSensitive: false,
      ),
      '',
    )
    .replaceAll(RegExp(r'[.،\s]*سعر مخف[\u064B-\u0652]*ض.*$'), '')
    .replaceAll(RegExp(r'[.\s]+$'), '')
    .trim();

/// The page to open for a product: its own link, or, when the site gave none
/// (Google Shopping often does not), a search for it at its store.
String productPage(String url, String store, String title, {PriceSource Function(PriceSource)? linked}) {
  if (leadsToProduct(url)) return url;
  // Stores whose search link is known to work.
  const sure = {'amazon', 'noon', 'carrefour', 'lulu', 'panda', 'tamimi', 'danube', 'nahdi', 'goldenscent'};
  for (final s in PriceSource.defaults) {
    if (s.name == store && sure.contains(s.id)) return (linked?.call(s) ?? s).urlFor(title);
  }
  final site = RegExp(r'^[a-z0-9-]+(\.[a-z0-9-]+)+$', caseSensitive: false).hasMatch(store.trim());
  final words = site ? 'site:${store.trim()} $title' : '$title $store';
  return 'https://www.google.com/search?hl=ar&gl=sa&q=${Uri.encodeQueryComponent(words)}';
}

/// Whether a link opens the product at the store itself: not a page of a site
/// that only gathers prices, and none of Google's own pages.
bool leadsToProduct(String url) {
  final u = Uri.tryParse(url);
  if (u == null || u.host.isEmpty) return false;
  if (RegExp(r'(^|\.)pricena\.').hasMatch(u.host)) return false;
  // A Google ad goes straight to the store's page.
  if (RegExp(r'(^|\.)google\.').hasMatch(u.host)) return u.path.startsWith('/aclk');
  return u.pathSegments.any((p) => p.isNotEmpty);
}

/// Whether a site is the store called [store]: «www.noon.com» is «نون».
bool siteOf(String host, String store) {
  host = host.toLowerCase().replaceFirst(RegExp(r'^(www|m|shop|store|gcc|sa)\.'), '');
  if (host.isEmpty) return false;
  final name = store.trim().toLowerCase();
  if (host == name || host.endsWith('.$name') || storeName(host) == store) return true;
  final first = RegExp(r'[a-z0-9]{4,}').firstMatch(name)?.group(0);
  return first != null && host.replaceAll('-', '').startsWith(first);
}

/// The page of the very product called [title] among [found], or null when
/// none is surely it: the same words, and never another size.
String? samePage(Iterable<PriceOffer> found, String title, int price) {
  // Only the units: «لتر» in both titles says nothing.
  Set<String> wordsOf(String t) => {
    for (final w in titleWords(t))
      if (sizeOf('1 $w') == null) rootOf(w),
  };
  final words = wordsOf(title);
  final size = sizeOf(title);
  String? best;
  var top = 0.0;
  for (final o in found) {
    if (!leadsToProduct(o.url)) continue;
    final other = wordsOf(o.title);
    if (words.isEmpty || other.isEmpty) continue;
    final z = sizeOf(o.title);
    if (size != null && z != null && (z.unit != size.unit || (z.total - size.total).abs() > size.total * 0.02)) {
      continue;
    }
    if (titlesClash(title, o.title)) continue;
    final both = words.intersection(other).length;
    if (both < min(2, words.length)) continue;
    // Words only one of them has count against it.
    var score = 2 * both / (words.length + other.length);
    if (score < 0.55) continue;
    if (o.price == price) score += 0.2;
    if (score > top) {
      top = score;
      best = o.url;
    }
  }
  return best;
}

/// Reads the results of an ordinary Google search: outside links and their titles.
const webLinksJs = r'''
(function(){
  var out=[];
  document.querySelectorAll('a[href]').forEach(function(a){
    var h=a.href,m=/^https?:\/\/([a-z0-9-]+\.)*google\.[a-z.]+\/url\?.*?[?&](?:q|url)=(https?[^&]+)/i.exec(h);
    if(m){try{h=decodeURIComponent(m[2]);}catch(x){}}
    if(!/^https?:/.test(h)||/^https?:\/\/([a-z0-9-]+\.)*(google|gstatic|youtube)\./i.test(h))return;
    var t=a.querySelector('h3,[role=heading]');t=((t||a).innerText||'').replace(/\s+/g,' ').trim();
    if(t.length>5)out.push({t:t.slice(0,220),p:'1 SAR',u:h,src:'web',s:''});
  });
  return JSON.stringify(out.slice(0,60));
})()
''';

/// One name for a store however a site writes it («noon.com - Online Shopping» → نون).
String storeName(String seller) {
  seller = seller.trim().replaceFirst(RegExp(r'^من\s+'), '');
  final t = foldAr(seller);
  for (final e in _storeNames.entries) {
    if (e.value.hasMatch(t)) return e.key;
  }
  return seller.trim();
}

final _storeNames = {
  'نون': RegExp(r'^(noon\b|نون($|\s))'),
  'أمازون': RegExp(r'^(amazon|امازون)'),
  'كارفور': RegExp(r'^(carrefour|كارفور)'),
  'بنده': RegExp(r'^(panda\b|بنده($|\s))'),
  'الدانوب': RegExp(r'^(danube\b|الدانوب)'),
  'العثيم': RegExp(r'^(othaim|al othaim|اسواق العثيم|العثيم)'),
  'لولو': RegExp(r'^(lulu|لولو)'),
  'التميمي': RegExp(r'^(tamimi|التميمي|اسواق التميمي)'),
  'نعناع': RegExp(r'^(nana($|\.|\s)|نعناع)'),
  'جرير': RegExp(r'^(jarir|جرير|مكتبه جرير)'),
  'إكسترا': RegExp(r'^(extra($|\.|\s)|اكسترا)'),
  'النهدي': RegExp(r'^(nahdi|al nahdi|النهدي|صيدليه النهدي|صيدليات النهدي)'),
  'الدواء': RegExp(r'^(al[- ]?dawaa|صيدليات الدواء|الدواء($|\s))'),
  'وايتس': RegExp(r'^(whites\b|وايتس)'),
  'قولدن سنت': RegExp(r'^(golden ?scent|قولدن سنت|جولدن سنت)'),
  'نايس ون': RegExp(r'^(nice ?one|نايس ون)'),
};

/// Offers read by [priceExtractJs] from a page of [source].
List<PriceOffer> offersFromJs(PriceSource source, Object? result) {
  Object? data = result;
  // Android hands the JSON back as a quoted string.
  for (var i = 0; i < 2 && data is String; i++) {
    try {
      data = jsonDecode(data);
    } catch (_) {
      return const [];
    }
  }
  if (data is! List) return const [];
  final out = <PriceOffer>[];
  final seen = <String>{};
  for (final r in data.whereType<Map>()) {
    final title = cleanTitle(r['t'] as String? ?? '');
    final price = parsePrice(r['p'] as String? ?? '', bare: r['src'] == 'ld');
    if (title.isEmpty || price == null) continue;
    var store = source.name;
    if (source.many) {
      final seller = (r['s'] as String? ?? '').trim();
      if (seller.isNotEmpty) store = storeName(seller);
    }
    // A product's first price on the page is its price; later ones are old prices or per kilo.
    if (!seen.add('$store|${foldAr(title)}')) continue;
    out.add(PriceOffer(source.id, store, title, price, r['u'] as String? ?? ''));
  }
  // Read twice, once with its seller: the one without goes.
  if (source.many) {
    final sold = {
      for (final o in out)
        if (o.store != source.name) '${foldAr(o.title)}|${o.price}',
    };
    out.removeWhere((o) => o.store == source.name && sold.contains('${foldAr(o.title)}|${o.price}'));
  }
  return out;
}

/// Reads products and prices off any store page: schema.org data first, then
/// every short text with a price, its product card, title and link.
/// Struck-through prices and instalment offers are left out.
const priceExtractJs = r'''
(function(){
  var out=[], seen={};
  var cur='(?:SAR|SR|ر\\.?\\s?س\\.?|ريال|﷼|\u20C1)';
  var num='[0-9٠-٩][0-9٠-٩.,٫٬]*';
  var priceRe=new RegExp('(?:'+cur+'\\s*'+num+'|'+num+'\\s*'+cur+')','i');
  var skipRe=/(شهري|بالشهر|\/\s*شهر|دفعات|أقساط|اقساط|tabby|tamara|تابي|تمارا|per month|\/\s*mo|لكل\s|\/\s*(كجم|كغ|kg|100)|\bany\s*\d+\s*for|\d\s*for\s*\d|(أي|اي)\s*[0-9٠-٩]+\s*(ب|حب|قطع)|\bsave\b|وفّ?ر\s|[0-9٠-٩]\s*بسعر)/i;
  // Lines of a card that are never the product's name.
  var junkRe=/^(tamimi markets|تم شراء|شراء\s*\d|توصيل|التوصيل|احصل علي|يشحن|الشحن|شحن مجان|خيارات|يتوفر|متوفر|تبق|بقي|كوبون|وفّ?ر|خصم|إعلان|برعاية|ممول|أضف|اضف|الأكثر|اختيار|\d+\+? (bought|تقييم)|bought|free (delivery|shipping)|get it|delivery|ships|add to|sponsored|only \d|save |any \d|limited|best seller|overall pick)|على طلبك|في الشهر الماضي|نجوم|out of 5|past month/i;
  function add(t,p,u,src,s,given){
    t=(t||'').replace(/\s+/g,' ').trim().slice(0,220);
    if(t.length<3)return;
    var k=t+'|'+p; if(seen[k])return; seen[k]=1;
    out.push({t:t,p:String(p),u:u||(given?'':location.href),src:src,s:s||''});
  }
  // The product's own page: never Google's help or account pages, which sit in its cards.
  function link(card,a){
    var all=[a].concat([].slice.call(card.querySelectorAll('a[href]'))),spare='';
    for(var k=0;k<all.length&&k<20;k++){
      var h=all[k].href||'',m;
      if(!/^https?:/.test(h))continue;
      if(!/^https?:\/\/([a-z0-9-]+\.)*google\.[a-z.]+(\/|$)/i.test(h))return h;
      m=/[?&](?:q|url|adurl)=(https?(?::|%3A)[^&]+)/i.exec(h);
      if(m){try{return decodeURIComponent(m[1]);}catch(x){}}
      if(!spare&&/\/(aclk|shopping\/product)/.test(h))spare=h;
    }
    if(spare||!/(^|\.)google\./.test(location.hostname))return spare;
    var r=/https?:\/\/[^\s"'<>\\]+/g,x,html=card.outerHTML;
    while((x=r.exec(html))){
      var v=x[0].replace(/&amp;/g,'&');
      if(!/\/\/[^\/]*(google|gstatic|googleapis|w3\.org|schema\.org|ggpht|youtube)/i.test(v)&&!/\.(png|jpe?g|webp|gif|svg|css|js)([?#]|$)/i.test(v)&&v.split('/').length>3)return v;
    }
    return '';
  }
  function walk(o){
    if(!o||typeof o!=='object')return;
    if(Array.isArray(o)){o.forEach(walk);return;}
    var t=o['@type'];
    var isP=t==='Product'||(Array.isArray(t)&&t.indexOf('Product')>=0);
    if(isP&&o.offers){
      var of=Array.isArray(o.offers)?o.offers[0]:o.offers;
      var p=of&&(of.price||of.lowPrice);
      if(p)add(o.name,p,o.url||of.url,'ld');
    }
    for(var k in o){if(o[k]&&typeof o[k]==='object')walk(o[k]);}
  }
  try{document.querySelectorAll('script[type="application/ld+json"]').forEach(function(s){try{walk(JSON.parse(s.textContent));}catch(e){}});}catch(e){}
  // Danube shows nothing until a branch is chosen; its own search is asked for the names and prices.
  if(/(^|\.)danube\.sa$/.test(location.hostname)){
    if(!window.__maliDanube){
      window.__maliDanube=[];
      var src2=[].slice.call(document.scripts).map(function(x){return x.text||'';}).join('\n');
      var app=/appId:\s*'([^']+)'/.exec(src2),key=/apiKey:\s*'([^']+)'/.exec(src2),words=/[?&](?:query|q)=([^&]*)/.exec(location.search);
      if(app&&key&&words){
        fetch('https://'+app[1].toLowerCase()+'-dsn.algolia.net/1/indexes/spree_products/query?x-algolia-application-id='+app[1]+'&x-algolia-api-key='+key[1],
          {method:'POST',body:JSON.stringify({query:decodeURIComponent(words[1].replace(/\+/g,' ')),hitsPerPage:60,filters:'tenant_id = 1',attributesToRetrieve:['full_name_ar','full_name_en','price','url_ar','in_stock'],attributesToHighlight:[]})})
          .then(function(r){return r.json();}).then(function(d){window.__maliDanube=d.hits||[];}).catch(function(){});
      }
    }
    window.__maliDanube.forEach(function(h){
      if(h.price>0&&h.in_stock!==false&&h.url_ar)add(h.full_name_ar||h.full_name_en,h.price+' SAR',location.origin+'/ar'+h.url_ar.replace(/^\/ar(?=\/)/,''),'dom','',true);
    });
    return JSON.stringify(out);
  }
  // Amazon marks each result with its product number: name, price and page are read exactly.
  if(/(^|\.)amazon\./.test(location.hostname)){
    document.querySelectorAll('[data-component-type="s-search-result"][data-asin]').forEach(function(c){
      var id=c.getAttribute('data-asin'),t='',p='';
      c.querySelectorAll('h2').forEach(function(h){var x=(h.getAttribute('aria-label')||h.innerText||'').replace(/^(إعلان مُ?مو[َّ]*ل|sponsored ad)\s*[-–:]\s*/i,'').trim();if(x.length>t.length&&!junkRe.test(x))t=x;});
      if(!t){var im=c.querySelector('img.s-image[alt]');t=im?im.alt:'';}
      var pr=[].slice.call(c.querySelectorAll('.a-price')).filter(function(x){return x.getAttribute('data-a-strike')!=='true'&&!x.closest('[data-a-strike=true]');})[0];
      if(pr){var o=pr.querySelector('.a-offscreen');p=((o&&o.textContent)||pr.innerText||'').trim();}
      if(id&&t&&p)add(t,p,location.origin+'/dp/'+id,'dom','',true);
    });
    if(out.length)return JSON.stringify(out.slice(0,120));
  }
  var panda=/(^|\.)panda\.sa$/.test(location.hostname);
  var els=document.querySelectorAll('body *'), n=0;
  // «12» beside a picture of the riyal sign (Panda, noon…): the page says it is a price only in its markup.
  var bareRe=/^[0-9٠-٩]{1,3}(?:[,٬]?[0-9٠-٩]{3})*(?:[.٫][0-9٠-٩]{1,2})?$/;
  function flat(e){return (e.innerText||'').replace(/\s+/g,'');}
  function hint(e){
    var h=[e.className&&e.className.baseVal===undefined?e.className:'',e.id,e.getAttribute('data-qa'),e.getAttribute('data-testid'),e.getAttribute('itemprop'),e.getAttribute('alt'),e.getAttribute('src'),e.getAttribute('aria-label')].join(' ');
    return /price|sar\b|riyal|currency|ريال|سعر/i.test(h);
  }
  function old(e){
    for(var k=0;k<4&&e;k++,e=e.parentElement){
      var c=getComputedStyle(e);
      if((c.textDecorationLine||'').indexOf('line-through')>=0)return true;
      if(/(^|[^a-zA-Z])(old|was|before|strike)|Old|Was[A-Z]|Before|Strike/.test(String(e.className||'')+' '+(e.getAttribute('data-qa')||'')))return true;
    }
    return false;
  }
  function pictured(el){
    var e=el,k;
    // The currency is written beside it after all: that text is read on its own.
    for(k=0,e=el.parentElement;k<3&&e;k++,e=e.parentElement){
      var near=(e.innerText||'').trim();
      if(near.length>30)break;
      if(priceRe.test(near))return null;
    }
    e=el;
    for(k=0;k<3&&e.parentElement&&bareRe.test(flat(e.parentElement));k++)e=e.parentElement;
    if(taken.indexOf(e)>=0)return null;
    var up=e,ok=false;
    for(k=0;k<3&&up&&!ok;k++,up=up.parentElement){
      if(hint(up)){ok=true;break;}
      if(flat(up).length>flat(e).length+12)break;
      var q=up.querySelectorAll('img,svg,i,span');
      for(var z=0;z<q.length&&z<12;z++)if(hint(q[z])){ok=true;break;}
    }
    if(!ok||old(e))return null;
    taken.push(e);
    return e;
  }
  var taken=[];
  for(var i=0;i<els.length&&n<400;i++){
    var el=els[i];
    if(el.children.length>4)continue;
    var tx=(el.innerText||'').trim();
    if(tx&&tx.length<12&&bareRe.test(tx.replace(/\s+/g,''))){
      var pic=el.offsetParent===null?null:pictured(el);
      if(!pic)continue;
      // Panda's discount badge and quantity counter are numbers too.
      if(panda&&(el.closest('.absolute')||(el.parentElement&&el.parentElement.querySelector('button'))))continue;
      el=pic; tx=flat(pic)+' SAR';
    }else if(!tx||tx.length>48||!priceRe.test(tx)||skipRe.test(tx))continue;
    if(el.closest('del,s,strike'))continue;
    var st=getComputedStyle(el);
    if((st.textDecorationLine||st.textDecoration||'').indexOf('line-through')>=0)continue;
    if(el.offsetParent===null&&st.position!=='fixed')continue;
    var inner=false;
    for(var c=0;c<el.children.length;c++){if(priceRe.test(el.children[c].innerText||'')){inner=true;break;}}
    if(inner)continue;
    n++;
    var card=el,a=el.closest('a[href]');
    for(var j=0;j<9&&card.parentElement;j++){
      card=card.parentElement;
      var txt=card.innerText||'';
      if(!a)a=card.querySelector('a[href]');
      if(a&&txt.replace(priceRe,'').trim().length>18)break;
    }
    if(!a)continue;
    var lines=(card.innerText||'').split('\n').map(function(x){return x.trim();}).filter(function(x){return x.length>2&&!priceRe.test(x)&&!junkRe.test(x)&&!bareRe.test(x.replace(/\s+/g,''));});
    var title=lines.slice().sort(function(x,y){return y.length-x.length;})[0]||'';
    var img=card.querySelector('img[alt]');
    if(img&&img.alt&&img.alt.length>title.length&&!junkRe.test(img.alt))title=img.alt;
    var to=link(card,a);
    if(to&&to.split(/[?#]/)[0]===location.href.split(/[?#]/)[0])continue; // a filter of the same page
    // Panda: the name comes first, then its department, which may be longer.
    if(panda)title=lines.filter(function(x){return !/%/.test(x)&&!/^[(]?\s*[0-9٠-٩.]+\s*\S+\s*[)]?$/.test(x);})[0]||title;
    // Tamimi writes the brand on its own line and cuts long names; its link has them whole.
    if(/tamimimarkets/.test(location.hostname)){
      var at=lines.indexOf(title),slug=/\/products?\/([^\/?#]+)/.exec(to);
      var brand=at>0?lines[at-1]:'';
      if(/(…|\.\.\.)/.test(title)&&slug)title=decodeURIComponent(slug[1]).replace(/-\d+$/,'').replace(/-/g,' ');
      if(brand&&brand.length<=24&&!/[0-9%]/.test(brand)&&title.toLowerCase().indexOf(brand.toLowerCase())<0)title=brand+' '+title;
    }
    var seller='';
    for(var q=0;q<lines.length;q++){var l=lines[q];if(l!==title&&l.length<=32&&!/[0-9٠-٩]/.test(l)&&!/(والمزيد|سعر مخف|توصيل|شحن|مجان|and more|delivery|free|تقييم|reviews?)/i.test(l)){seller=l;}}
    add(title,tx,to,'dom',seller,true);
  }
  return JSON.stringify(out.slice(0,120));
})()
''';

/// Types the search words in the page's own search box, for a store whose
/// results link is not known. Returns 1 when typed, 2 when it opened a search
/// button (try again), 0 when there is no box.
String typeSearchJs(String words) =>
    '''
(function(w){
  function seen(e){var r=e.getBoundingClientRect();return r.width>40&&r.height>8;}
  var all=[].slice.call(document.querySelectorAll('input'));
  var box=all.filter(function(e){
    var t=(e.type||'text').toLowerCase();
    if(t!=='text'&&t!=='search')return false;
    return t==='search'||/search|بحث|ابحث|تبحث/i.test([e.placeholder,e.name,e.id,e.className,e.getAttribute('aria-label')].join(' '));
  });
  var e=box.filter(seen)[0];
  if(!e){
    var b=[].slice.call(document.querySelectorAll('button,a,[role=button],div[class*=search i]')).filter(function(x){
      return seen(x)||x.getBoundingClientRect().width>12;
    }).filter(function(x){return /search|بحث/i.test([x.className&&x.className.baseVal===undefined?x.className:'',x.id,x.getAttribute('aria-label'),x.getAttribute('href'),(x.innerText||'').slice(0,40)].join(' '));})[0];
    if(b){b.click();return 2;}
    return 0;
  }
  e.focus();
  var set=Object.getOwnPropertyDescriptor(HTMLInputElement.prototype,'value').set;
  set.call(e,w);
  e.dispatchEvent(new Event('input',{bubbles:true}));
  e.dispatchEvent(new Event('change',{bubbles:true}));
  setTimeout(function(){
    ['keydown','keypress','keyup'].forEach(function(k){
      e.dispatchEvent(new KeyboardEvent(k,{key:'Enter',code:'Enter',keyCode:13,which:13,bubbles:true,cancelable:true}));
    });
    var f=e.form,at=location.href;
    if(f)setTimeout(function(){if(location.href===at){try{f.requestSubmit();}catch(x){}}},700);
  },500);
  return 1;
})(${jsonEncode(words)})
''';

/// Scrolls a page down so it loads the products below the first screen.
const scrollDownJs = 'window.scrollTo(0, document.body.scrollHeight * 0.6); 1';

// ---------------------------------------------------------------- memory

/// A price seen for a product at a store. [sure] when picked by hand; otherwise
/// taken automatically as the cheapest exact match there.
class PriceRecord {
  final String store;
  final String title;
  final int price;
  final String url;
  final DateTime at;
  final bool sure;
  final String image;
  const PriceRecord(this.store, this.title, this.price, this.url, this.at, {this.sure = false, this.image = ''});

  Map<String, Object?> toJson() => {
    's': store,
    't': title,
    'p': price,
    'u': url,
    'a': at.toIso8601String(),
    if (sure) 'k': 1,
    if (image.isNotEmpty) 'g': image,
  };

  factory PriceRecord.fromJson(Map<String, dynamic> m) => PriceRecord(
    m['s'] as String,
    m['t'] as String? ?? '',
    m['p'] as int,
    m['u'] as String? ?? '',
    DateTime.parse(m['a'] as String),
    sure: m['k'] == 1,
    image: '${m['g'] ?? ''}',
  );
}

/// What the person narrowed a product to on the price page.
class PriceFilter {
  final List<String> types;

  /// null = the brand on the list; empty = every brand.
  final List<String>? brands;
  final List<String> not;
  const PriceFilter([this.types = const [], this.brands, this.not = const []]);

  bool get isEmpty => types.isEmpty && brands == null && not.isEmpty;

  Map<String, Object?> toJson() => {'t': types, 'b': ?brands, 'n': not};

  factory PriceFilter.fromJson(Map<String, dynamic> m) {
    List<String> l(Object? x) => [for (final v in x as List? ?? const []) '$v'];
    // Kinds kept by 0.9.64 were words of titles; only known ones count now.
    return PriceFilter(
      l(m['t']).where((t) => t.startsWith('f:') || t.startsWith('v:')).toList(),
      m['b'] == null ? null : l(m['b']),
      l(m['n']),
    );
  }
}

/// Prices found, kept on this phone only (meta `price_memory`, not synced, so
/// the family does not see them). Keyed by product: `s:<item id>|<brand id>`
/// for the shopping list, `w:<wish id>` for the wishlist.
class PriceMemory extends ChangeNotifier {
  PriceMemory._();
  static final instance = PriceMemory._();

  static const _key = 'price_memory';
  static const _srcKey = 'price_sources';
  static const _sizeKey = 'price_sizes';
  static const _linkKey = 'price_links';
  static const _filterKey = 'price_filters';
  static const _blockKey = 'price_blocked';
  static const _roleKey = 'price_words';
  static const _guideKey = 'price_guide';
  static const _foundKey = 'price_found';

  /// What he means by each product, from his own file (this phone only).
  Map<String, PriceGuide> _guides = {};
  int get guideCount => _guides.length;
  PriceGuide? guideFor(String name) => _guides[PriceGuide.keyOf(name)];

  /// Takes a guide file in: its products replace those of the same name.
  Future<int> importGuide(String text) async {
    final read = PriceGuide.read(text);
    _guides = {..._guides, ...read};
    notifyListeners();
    await _db?.setMeta(_guideKey, PriceGuide.write(_guides.values));
    return read.length;
  }

  Future<void> removeGuide() async {
    _guides = {};
    notifyListeners();
    await _db?.setMeta(_guideKey, null);
  }

  /// All that was found for a product the last time, and when.
  Future<(DateTime, List<PriceOffer>)?> found(String key) async {
    try {
      final m = jsonDecode(await _db?.getMeta('$_foundKey|$key') ?? '') as Map<String, dynamic>;
      final list = [for (final o in m['o'] as List) PriceOffer.fromJson(o as Map<String, dynamic>)];
      return list.isEmpty ? null : (DateTime.parse('${m['a']}'), list);
    } catch (_) {
      return null;
    }
  }

  /// Keeps what a search found, those that fit first; an empty search leaves the last one.
  Future<void> setFound(PriceWant want, List<PriceOffer> offers) async {
    if (offers.isEmpty || _db == null) return;
    final fit = <PriceOffer>[], near = <PriceOffer>[];
    for (final o in offers) {
      (matchOf(want, o.title) == PriceMatch.exact ? fit : near).add(o);
    }
    await _db!.setMeta(
      '$_foundKey|${want.key}',
      jsonEncode({
        'a': DateTime.now().toIso8601String(),
        'o': [
          for (final o in [...fit, ...near].take(80)) o.toJson(),
        ],
      }),
    );
  }

  bool _held = false, _dirty = false;

  /// While a whole list is searched, prices are written now and then, not at each one.
  void hold() => _held = true;

  void release() {
    _held = false;
    flush();
  }

  void flush() {
    if (!_dirty) return;
    final held = _held;
    _held = false;
    unawaited(_save());
    _held = held;
    _dirty = false;
  }

  /// How long a price counts as today's: an older one is still shown, with its date.
  static const fresh = Duration(days: 21);

  AppDatabase? _db;
  Map<String, List<PriceRecord>> _all = {};
  List<PriceSource> _sources = PriceSource.defaults;
  bool _loaded = false;

  /// Sizes picked here for products whose brand has none (this phone only).
  Map<String, String> _sizes = {};

  /// Search links learnt from a store's own search box: source id → link with {q}.
  Map<String, String> _links = {};

  /// Kinds, brands and words picked for a product (this phone only).
  Map<String, PriceFilter> _filters = {};

  /// Stores he does not want to see again, for any product (this phone only).
  List<String> _blocked = [];
  List<String> get blocked => _blocked;

  bool isBlocked(String store) => _blocked.any((b) => foldAr(b) == foldAr(store));

  Future<void> setBlocked(String store, bool on) async {
    _blocked = [
      for (final b in _blocked)
        if (foldAr(b) != foldAr(store)) b,
      if (on) store,
    ];
    notifyListeners();
    await _db?.setMeta(_blockKey, jsonEncode(_blocked));
  }

  /// Says what [word] is: «b» a brand, «k» a kind, «x» neither, null = as the app understands it.
  Future<void> setRole(String word, String? role) async {
    final w = foldAr(word.trim());
    if (w.isEmpty) return;
    wordRoles = {...wordRoles}..remove(w);
    if (role != null) wordRoles[w] = role;
    // What was picked as something it is not is picked no more.
    for (final e in _filters.entries.toList()) {
      final f = e.value;
      final types = [
        for (final t in f.types)
          if (role == 'k' || role == null && !t.startsWith('w:') || foldAr(kindLabel(t)) != w) t,
      ];
      var brands = f.brands;
      if (brands != null && {'k', 'x'}.contains(role) && brands.any((b) => foldAr(b) == w)) {
        brands = [
          for (final b in brands)
            if (foldAr(b) != w) b,
        ];
      }
      final next = PriceFilter(types, brands, f.not);
      next.isEmpty ? _filters.remove(e.key) : _filters[e.key] = next;
    }
    notifyListeners();
    await _db?.setMeta(_roleKey, jsonEncode(wordRoles));
    await _db?.setMeta(_filterKey, jsonEncode({for (final e in _filters.entries) e.key: e.value.toJson()}));
  }

  static String shopKey(String itemId, String? brandId) => 's:$itemId|${brandId ?? ''}';
  static String wishKey(String id) => 'w:$id';

  Future<void> load(AppDatabase db) async {
    if (_loaded && identical(db, _db)) return;
    _db = db;
    _all = decode(await db.getMeta(_key));
    _sources = decodeSources(await db.getMeta(_srcKey));
    try {
      _guides = PriceGuide.read(await db.getMeta(_guideKey) ?? '');
    } catch (_) {
      _guides = {};
    }
    final sizes = await db.getMeta(_sizeKey);
    _sizes = _strings(sizes);
    _links = _strings(await db.getMeta(_linkKey));
    wordRoles = _strings(await db.getMeta(_roleKey));
    try {
      _blocked = [for (final b in jsonDecode(await db.getMeta(_blockKey) ?? '[]') as List) '$b'];
    } catch (_) {
      _blocked = [];
    }
    try {
      _filters = {
        for (final e in (jsonDecode(await db.getMeta(_filterKey) ?? '{}') as Map<String, dynamic>).entries)
          e.key: PriceFilter.fromJson(e.value as Map<String, dynamic>),
      };
    } catch (_) {
      _filters = {};
    }
    // Before sizes were told apart (0.9.61), prices of any size were kept: only
    // those picked by hand stay.
    if (sizes == null && _all.isNotEmpty) {
      _all = {
        for (final e in _all.entries)
          if (e.value.any((r) => r.sure)) e.key: e.value.where((r) => r.sure).toList(),
      };
      await _save();
      await db.setMeta(_sizeKey, '{}');
    }
    _loaded = true;
    notifyListeners();
  }

  static Map<String, String> _strings(String? raw) {
    try {
      return {for (final e in (jsonDecode(raw ?? '{}') as Map).entries) '${e.key}': '${e.value}'};
    } catch (_) {
      return {};
    }
  }

  PriceFilter filterFor(String key) => _filters[key] ?? const PriceFilter();

  Future<void> setFilter(String key, PriceFilter f) async {
    f.isEmpty ? _filters.remove(key) : _filters[key] = f;
    notifyListeners();
    await _db?.setMeta(_filterKey, jsonEncode({for (final e in _filters.entries) e.key: e.value.toJson()}));
  }

  /// Drops prices kept on their own that are not what [want] is now: another
  /// kind or brand, a word ruled out, a seller abroad. Those picked by hand stay.
  Future<void> prune(PriceWant want) async {
    final list = history(want.key);
    final left = [
      for (final r in list)
        if (r.sure ||
            !want.excludes(r.title) &&
                want.rightKind(r.title) &&
                _hasBrand(r.title, want.brand, guide: want.guide) &&
                (want.fit == null || fitOf(r.title) == want.fit) &&
                (want.guide == null ||
                    want.guide!.means(r.title) && (want.sizes.isNotEmpty || want.guide!.sensible(r.title, r.price))) &&
                !(want.kind == 'grocery' && sellsFromAbroad(storeName(r.store))))
          r,
    ];
    if (left.length == list.length) return;
    left.isEmpty ? _all.remove(want.key) : _all[want.key] = left;
    await _save();
  }

  String sizeFor(String key) => _sizes[key] ?? '';

  /// The best is the most for the money (the default), or simply the lowest
  /// price. With one size picked they are the same.
  bool valueMode(String key) => sizesOf(sizeFor(key)).length != 1 && _sizes['#price|$key'] == null;

  Future<void> setValueMode(String key, bool on) async {
    on ? _sizes.remove('#price|$key') : _sizes['#price|$key'] = '1';
    notifyListeners();
    await _db?.setMeta(_sizeKey, jsonEncode(_sizes));
  }

  /// Brands he added by hand for a product: offered even when no result has them.
  List<String> addedBrands(String key) =>
      (_sizes['#brand|$key'] ?? '').split('|').where((b) => b.isNotEmpty && wordRoles[foldAr(b)] == 'b').toList();

  Future<void> addBrand(String key, String brand) async {
    final all = {...addedBrands(key), brand.replaceAll('|', ' ').trim()};
    _sizes['#brand|$key'] = all.join('|');
    await _db?.setMeta(_sizeKey, jsonEncode(_sizes));
    await setRole(brand, 'b');
  }

  /// Compares only [sizes] of this product from now on. Without any, prices
  /// kept on their own go, and the best value is chosen anew.
  Future<void> setSizes(String key, List<PackSize> sizes) async {
    sizes.isEmpty ? _sizes.remove(key) : _sizes[key] = sizesText(sizes);
    if (sizes.isEmpty) {
      final left = history(key).where((r) => r.sure).toList();
      left.isEmpty ? _all.remove(key) : _all[key] = left;
    }
    await _db?.setMeta(_sizeKey, jsonEncode(_sizes));
    await _save();
  }

  /// What [price] for [title] counts as when packs are compared: the price
  /// itself, or in value mode the price of the same amount (the smallest size picked).
  int rank(String key, int price, String title) {
    if (!valueMode(key)) return price;
    final z = sizeOf(title);
    if (z == null) return price;
    final picked = sizesOf(sizeFor(key));
    final least = (picked.isNotEmpty ? picked : [for (final r in history(key)) ?sizeOf(r.title)])
        .where((x) => x.unit == z.unit && x.total > 0)
        .map((x) => x.total);
    return least.isEmpty ? price : (price / z.total * least.reduce(min)).round();
  }

  /// The search link of [s]: the one learnt from its site when there is one.
  PriceSource linked(PriceSource s) =>
      _links[s.id] == null || PriceSource.known.contains(s.id) ? s : s.copyWith(url: _links[s.id]);

  /// Keeps the product's page found for a saved price.
  Future<void> setPage(String key, String store, String title, String url) async {
    final l = _all[key];
    if (l == null) return;
    var changed = false;
    _all[key] = [
      for (final r in l)
        if (r.store == store && r.title == title && r.url != url)
          () {
            changed = true;
            return PriceRecord(r.store, r.title, r.price, url, r.at, sure: r.sure, image: r.image);
          }()
        else
          r,
    ];
    if (!changed) return;
    notifyListeners();
    await _save();
  }

  /// Remembers [address], the page a search for [words] ended on.
  Future<void> learnLink(PriceSource s, String address, String words) async {
    for (final w in {Uri.encodeQueryComponent(words), Uri.encodeComponent(words), words}) {
      if (!address.contains(w)) continue;
      _links[s.id] = address.replaceAll(w, '{q}');
      await _db?.setMeta(_linkKey, jsonEncode(_links));
      return;
    }
  }

  Future<void> forgetLink(String id) async {
    if (_links.remove(id) != null) await _db?.setMeta(_linkKey, jsonEncode(_links));
  }

  /// Test hook: memory with no database.
  @visibleForTesting
  void reset([Map<String, List<PriceRecord>>? all]) {
    _db = null;
    _all = all ?? {};
    _sources = PriceSource.defaults;
    _sizes = {};
    _links = {};
    _filters = {};
    _guides = {};
    _held = false;
    _dirty = false;
    _blocked = [];
    wordRoles = {};
    _loaded = true;
  }

  static Map<String, List<PriceRecord>> decode(String? raw) {
    if (raw == null || raw.isEmpty) return {};
    try {
      final m = jsonDecode(raw) as Map<String, dynamic>;
      return {
        for (final e in m.entries)
          e.key: [for (final r in e.value as List) PriceRecord.fromJson(r as Map<String, dynamic>)],
      };
    } catch (_) {
      return {};
    }
  }

  static List<PriceSource> decodeSources(String? raw) {
    if (raw == null || raw.isEmpty) return PriceSource.defaults;
    try {
      return PriceSource.renewed([
        for (final r in jsonDecode(raw) as List) PriceSource.fromJson(r as Map<String, dynamic>),
      ]);
    } catch (_) {
      return PriceSource.defaults;
    }
  }

  Future<void> _save() async {
    if (_held) {
      _dirty = true;
      return;
    }
    notifyListeners();
    await _db?.setMeta(
      _key,
      jsonEncode({for (final e in _all.entries) e.key: e.value.map((r) => r.toJson()).toList()}),
    );
  }

  List<PriceSource> get sources => _sources;

  Future<void> setSources(List<PriceSource> list) async {
    _sources = list;
    notifyListeners();
    await _db?.setMeta(_srcKey, jsonEncode(list.map((x) => x.toJson()).toList()));
  }

  Future<void> resetSources() async {
    _sources = PriceSource.defaults;
    notifyListeners();
    await _db?.setMeta(_srcKey, null);
  }

  List<PriceRecord> history(String key) => _all[key] ?? const [];

  bool isOld(PriceRecord r, {DateTime? now}) => r.at.isBefore((now ?? DateTime.now()).subtract(fresh));

  /// The latest price of each store, cheapest first; those older than [fresh] come last.
  List<PriceRecord> latestByStore(String key, {DateTime? now}) {
    final wanted = sizesOf(sizeFor(key));
    final latest = <String, PriceRecord>{}; // of each store and size
    for (final r in history(key)) {
      if (isBlocked(r.store)) continue;
      final z = sizeOf(r.title);
      if (wanted.isNotEmpty && z != null && !wanted.any(z.same)) continue;
      final id = wanted.isEmpty ? r.store : '${r.store}|${z?.label}';
      final old = latest[id];
      // A price picked by hand wins over one taken automatically the same day.
      if (old == null ||
          r.at.isAfter(old.at) && !(old.sure && !r.sure && r.at.difference(old.at).inHours < 24) ||
          r.sure && !old.sure && old.at.difference(r.at).inHours < 24) {
        latest[id] = r;
      }
    }
    int order(PriceRecord a, PriceRecord b) {
      final x = isOld(a, now: now), y = isOld(b, now: now);
      if (x != y) return x ? 1 : -1;
      return rank(key, a.price, a.title).compareTo(rank(key, b.price, b.title));
    }

    final byStore = <String, PriceRecord>{};
    for (final r in latest.values) {
      final old = byStore[r.store];
      if (old == null || order(r, old) < 0) byStore[r.store] = r;
    }
    return byStore.values.toList()..sort(order);
  }

  PriceRecord? best(String key, {DateTime? now}) => latestByStore(key, now: now).firstOrNull;

  /// The first of [prices] (best first) and every other store just as good.
  List<PriceRecord> ties(String key, List<PriceRecord> prices, {DateTime? now}) {
    if (prices.isEmpty) return const [];
    final top = prices.first;
    final value = rank(key, top.price, top.title);
    return [
      for (final r in prices)
        if (rank(key, r.price, r.title) == value && isOld(r, now: now) == isOld(top, now: now)) r,
    ];
  }

  /// The latest price kept for the same size of [title] at [store], before [before] if given.
  PriceRecord? lastAt(String key, String store, String title, {DateTime? before}) {
    final size = sizeOf(title)?.label;
    PriceRecord? last;
    for (final r in history(key)) {
      if (r.store != store || sizeOf(r.title)?.label != size) continue;
      if (before != null && !r.at.isBefore(before)) continue;
      if (last == null || r.at.isAfter(last.at)) last = r;
    }
    return last;
  }

  Future<void> add(String key, PriceRecord r) => addAll(key, [r]);

  Future<void> addAll(String key, Iterable<PriceRecord> records) async {
    final list = [...history(key)];
    for (final r in records) {
      // The same price at the same store the same day is one record.
      list.removeWhere(
        (x) =>
            x.store == r.store &&
            sizeOf(x.title)?.label == sizeOf(r.title)?.label &&
            x.price == r.price &&
            _day(x.at) == _day(r.at) &&
            (!x.sure || r.sure),
      );
      list.add(r);
    }
    list.sort((a, b) => a.at.compareTo(b.at));
    _all[key] = list.length > 80 ? list.sublist(list.length - 80) : list;
    await _save();
  }

  Future<void> forget(String key, PriceRecord r) async {
    final list = [...history(key)]..removeWhere((x) => x.store == r.store && x.at == r.at && x.price == r.price);
    if (list.isEmpty) {
      _all.remove(key);
    } else {
      _all[key] = list;
    }
    await _save();
  }

  /// The best offer of each store among exact matches, as records taken
  /// automatically (so a later look at stores has them): for each size picked,
  /// or when none is, the best value among packs of a household's size.
  static List<PriceRecord> autoRecords(PriceWant want, Iterable<PriceOffer> offers, DateTime at, {bool value = true}) {
    if (!want.keep) return const [];
    final open = want.sizes.isEmpty;
    final exact = offers.where((o) => matchOf(want, o.title) == PriceMatch.exact);
    num cost(PriceOffer o) => open && value ? unitCost(o) ?? o.price : o.price;
    final byStore = <String, PriceOffer>{};
    for (final o in open ? sensibleOffers(exact, guide: want.guide) : exact) {
      final id = open ? o.store : '${o.store}|${sizeOf(o.title)?.label}';
      final old = byStore[id];
      if (old == null || cost(o) < cost(old)) byStore[id] = o;
    }
    return [for (final o in byStore.values) PriceRecord(o.store, o.title, o.price, o.url, at, image: o.image)];
  }

  /// Keeps what a finished search found: in place of what was kept on its own
  /// in the last day, when there is something new.
  Future<int> keep(PriceWant want, Iterable<PriceOffer> offers) async {
    final now = DateTime.now();
    await prune(want);
    final recs = autoRecords(
      want,
      offers.where((o) => !isBlocked(o.store)),
      now,
      value: _sizes['#price|${want.key}'] == null,
    );
    if (recs.isEmpty) return 0;
    if (want.sizes.isEmpty) {
      _all[want.key] = history(want.key).where((r) => r.sure || now.difference(r.at).inHours >= 24).toList();
    }
    await addAll(want.key, recs);
    return recs.length;
  }
}

/// The price of one gram, millilitre or piece.
double? unitCost(PriceOffer o) {
  final z = sizeOf(o.title);
  return z == null || z.total <= 0 ? null : o.price / z.total;
}

double _median(List<double> l) => (l..sort())[l.length ~/ 2];

/// Offers fit to choose the best value from when no size is picked: measured
/// the same way as most, no giant packs, and no price too low to be true.
/// When none says its size, all but the prices far too low.
List<PriceOffer> sensibleOffers(Iterable<PriceOffer> all, {PriceGuide? guide}) {
  final offers = guide == null ? all : all.where((o) => guide.sensible(o.title, o.price));
  final sized = <String, List<PriceOffer>>{};
  for (final o in offers) {
    if (sizeOf(o.title) case final z? when z.total > 0) sized.putIfAbsent(z.unit, () => []).add(o);
  }
  List<PriceOffer> believable(List<PriceOffer> l, double Function(PriceOffer) cost) {
    if (l.length < 4) return l;
    final usual = _median([for (final o in l) cost(o)]);
    return l.where((o) => cost(o) >= usual * 0.3).toList();
  }

  if (sized.isEmpty) return believable(offers.toList(), (o) => o.price.toDouble());
  // Nappies «for 9–14 kg» are counted in pieces when the guide says so.
  final told = [
    for (final e in sized.entries)
      if (guide != null && guide.measures(e.key)) e.value,
  ];
  final most = (told.isEmpty ? sized.values : told).reduce((a, b) => b.length > a.length ? b : a);
  final usual = _median([for (final o in most) sizeOf(o.title)!.total]);
  final top = (told.isEmpty ? null : guide?.to) ?? max(usual * 2.5, min(1000.0, usual * 6));
  return believable(most.where((o) => sizeOf(o.title)!.total <= top).toList(), (o) => unitCost(o)!);
}

String _day(DateTime d) => '${d.year}-${d.month.toString().padLeft(2, '0')}-${d.day.toString().padLeft(2, '0')}';

// ---------------------------------------------------------------- basket

/// One line of the shopping list to price.
class BasketLine {
  final String key;
  final String label;
  final int qty;
  const BasketLine(this.key, this.label, this.qty);
}

/// Where to buy one line, and for how much (price × quantity).
class BasketPick {
  final BasketLine line;
  final PriceRecord record;

  /// What it counts as when stores are compared: for a product bought in any of
  /// several sizes, the price of the same amount.
  final int fair;
  const BasketPick(this.line, this.record, this.fair);
  int get total => record.price * line.qty;
}

/// The whole list priced at one store, or at two.
class BasketPlan {
  final List<String> stores;
  final List<BasketPick> picks;
  final List<BasketLine> missing;
  const BasketPlan(this.stores, this.picks, this.missing);
  int get total => picks.fold(0, (s, p) => s + p.total);
  int get fair => picks.fold(0, (s, p) => s + p.fair);

  /// The whole list: what is here, and what is missing from where [cheapest] has
  /// it, so stores that lack different things can be compared.
  int whole(BasketPlan cheapest) =>
      total + cheapest.picks.where((p) => missing.any((m) => m.key == p.line.key)).fold(0, (s, p) => s + p.total);
}

/// Ways to buy the list with the prices known.
class BasketResult {
  /// Each line from wherever it is cheapest.
  final BasketPlan cheapest;

  /// Every store with at least one price, most lines first, then cheapest.
  final List<BasketPlan> singles;

  /// The best two stores together (only when better than the best single).
  final BasketPlan? pair;
  const BasketResult(this.cheapest, this.singles, this.pair);
}

BasketResult priceBasket(
  List<BasketLine> lines,
  List<PriceRecord> Function(String key) prices, {
  int Function(String key, int price, String title)? rank,
  bool Function(PriceRecord r)? old,
}) {
  int cost(BasketLine l, PriceRecord r) => rank == null ? r.price : rank(l.key, r.price, r.title);
  final known = {for (final l in lines) l.key: prices(l.key)};
  final stores = {for (final v in known.values) ...v.map((r) => r.store)}.toList();

  // Where there is a newer price, one of long ago does not make a store look cheap.
  bool stale(BasketLine l, PriceRecord r) => old != null && old(r) && known[l.key]!.any((x) => !old(x));

  BasketPlan plan(List<String> at) {
    final picks = <BasketPick>[];
    final missing = <BasketLine>[];
    for (final l in lines) {
      PriceRecord? best;
      for (final r in known[l.key]!) {
        if (at.isNotEmpty && !at.contains(r.store) || stale(l, r)) continue;
        if (best == null || cost(l, r) < cost(l, best)) best = r;
      }
      best == null ? missing.add(l) : picks.add(BasketPick(l, best, cost(l, best) * l.qty));
    }
    return BasketPlan(at, picks, missing);
  }

  int better(BasketPlan a, BasketPlan b) =>
      a.missing.length != b.missing.length ? a.missing.length.compareTo(b.missing.length) : a.fair.compareTo(b.fair);

  final singles = [
    for (final s in stores) plan([s]),
  ]..sort(better);
  BasketPlan? pair;
  // The small sellers have one thing or two: two of them never make a list.
  final big = [for (final p in singles.take(10)) p.stores.first];
  for (var i = 0; i < big.length; i++) {
    for (var j = i + 1; j < big.length; j++) {
      final p = plan([big[i], big[j]]);
      if (pair == null || better(p, pair) < 0) pair = p;
    }
  }
  if (pair != null && singles.isNotEmpty && better(pair, singles.first) >= 0) pair = null;
  // A pair where one store gives nothing is a single store.
  if (pair != null && pair.stores.any((s) => !pair!.picks.any((p) => p.record.store == s))) pair = null;
  return BasketResult(plan(const []), singles, pair);
}
