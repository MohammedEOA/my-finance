import 'dart:convert';
import 'dart:math';

import 'package:flutter/foundation.dart';

import '../data/db.dart';
import '../util/format.dart';

/// Looking up the cheapest price of a product on store websites, with no paid
/// service: the phone opens each store's search page, reads the prices off it
/// ([priceExtractJs]), and keeps what it found on this phone only.

/// A store search page. [url] holds `{q}` where the search words go.
class PriceSource {
  final String id;
  final String name;
  final String url;

  /// grocery, devices or all: which products it is searched for.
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

  static const defaults = [
    PriceSource('google', 'قوقل للتسوق', 'https://www.google.com/search?tbm=shop&gl=sa&hl=ar&q={q}', many: true),
    PriceSource('pricena', 'برايسنا', 'https://sa.pricena.com/ar/search?s={q}', many: true),
    PriceSource('amazon', 'أمازون', 'https://www.amazon.sa/s?k={q}&language=ar_AE'),
    PriceSource('noon', 'نون', 'https://www.noon.com/saudi-ar/search/?q={q}'),
    PriceSource('carrefour', 'كارفور', 'https://www.carrefourksa.com/mafsau/ar/search?keyword={q}'),
    PriceSource('nana', 'نعناع', 'https://www.nana.sa/ar/search?q={q}', kind: 'grocery'),
    PriceSource('tamimi', 'التميمي', 'https://shop.tamimimarkets.com/ar/search?query={q}', kind: 'grocery'),
    PriceSource('danube', 'الدانوب', 'https://www.danube.sa/ar/search?query={q}', kind: 'grocery'),
    PriceSource('panda', 'بنده', 'https://www.panda.sa/ar/search?q={q}', kind: 'grocery'),
    PriceSource('othaim', 'العثيم', 'https://www.othaimmarkets.com/ar/search?q={q}', kind: 'grocery'),
    PriceSource('lulu', 'لولو', 'https://gcc.luluhypermarket.com/ar-sa/search/?q={q}'),
    PriceSource('jarir', 'جرير', 'https://www.jarir.com/sa-ar/catalogsearch/result?search={q}', kind: 'devices'),
    PriceSource('extra', 'إكسترا', 'https://www.extra.com/ar-sa/search/?text={q}', kind: 'devices'),
  ];
}

/// A product as one search page showed it.
class PriceOffer {
  final String sourceId;
  final String store; // the source's name, or the seller on a page of many shops
  final String title;
  final int price; // halalas
  final String url;
  const PriceOffer(this.sourceId, this.store, this.title, this.price, this.url);
}

/// How well an offer fits the product looked for.
enum PriceMatch {
  /// Same brand and same size (or no size given).
  exact,

  /// Same brand, another or unknown size.
  brand,

  /// Same product name, another or unknown brand.
  other,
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
  const PriceWant(this.key, this.name, {this.brand = '', this.size = '', this.kind = 'grocery', this.words});

  String get query => words ?? [name, brand, size].where((x) => x.trim().isNotEmpty).join(' ');
}

// ---------------------------------------------------------------- parsing

const _digits = '٠١٢٣٤٥٦٧٨٩۰۱۲۳۴۵۶۷۸۹';

/// Western digits and dots for Arabic/Persian digits and separators.
String latinDigits(String s) {
  final b = StringBuffer();
  for (final c in s.runes) {
    final ch = String.fromCharCode(c);
    final i = _digits.indexOf(ch);
    b.write(i >= 0 ? '${i % 10}' : (ch == '٫' ? '.' : (ch == '٬' ? ',' : ch)));
  }
  return b.toString();
}

final _cur = r'(?:SAR|SR|ر\.?\s?س\.?|ريال|﷼)';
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

/// A pack size in one base unit: millilitres, grams or pieces, times packs.
class PackSize {
  final double amount;
  final String unit; // ml, g, pc
  const PackSize(this.amount, this.unit);

  bool same(PackSize o) => unit == o.unit && (amount - o.amount).abs() <= max(1, amount * 0.02);

  @override
  String toString() => '$amount$unit';
}

final _unitRe = RegExp(
  r'(\d+(?:\.\d+)?)\s*(مل|ملل|ملي\s?لتر|ml|لتر|ل\b|litre|liter|ltr|l\b|كجم|كغ|كيلو(?:غرام|جرام)?|kg|جم|جرام|غرام|غم|gm|g\b|حبة|حبات|قطعة|قطع|pcs?|pieces?|رول|لفة|لفات|اكياس|كيس|sachets?)',
  caseSensitive: false,
);
final _packRe = RegExp(r'(\d+)\s*[x×*]\s*(\d+(?:\.\d+)?)|(\d+(?:\.\d+)?)\s*[^\d\s]{1,10}\s*[x×*]\s*(\d+)\b');

/// The size written in [text], e.g. «1.5 لتر» → 1500 ml, «6 × 200 مل» → 1200 ml.
PackSize? sizeOf(String text) {
  final t = latinDigits(text).toLowerCase();
  final m = _unitRe.firstMatch(t);
  if (m == null) return null;
  var v = double.parse(m.group(1)!);
  final u = m.group(2)!.replaceAll(' ', '');
  String unit;
  if (RegExp(r'^(مل|ملل|مليلتر|ml)$').hasMatch(u)) {
    unit = 'ml';
  } else if (RegExp(r'^(لتر|ل|litre|liter|ltr|l)$').hasMatch(u)) {
    unit = 'ml';
    v *= 1000;
  } else if (RegExp(r'^(كجم|كغ|كيلو|كيلوغرام|كيلوجرام|kg)$').hasMatch(u)) {
    unit = 'g';
    v *= 1000;
  } else if (RegExp(r'^(جم|جرام|غرام|غم|gm|g)$').hasMatch(u)) {
    unit = 'g';
  } else {
    unit = 'pc';
  }
  // «12 × 330 مل» or «330 مل × 12»: the whole pack.
  final p = _packRe.firstMatch(t);
  if (p != null && unit != 'pc') {
    final count = p.group(1) != null ? double.parse(p.group(1)!) : double.parse(p.group(4)!);
    final each = p.group(2) != null ? double.parse(p.group(2)!) : double.parse(p.group(3)!);
    if ((each - double.parse(m.group(1)!)).abs() < 0.001 && count > 1 && count < 100) v *= count;
  }
  return PackSize(v, unit);
}

/// Brand names stores write in English for what is written in Arabic.
const _brandAliases = {
  'المراعي': 'almarai',
  'نادك': 'nadec',
  'الصافي': 'safi',
  'ندى': 'nada',
  'لونا': 'luna',
  'بوك': 'puck',
  'كرافت': 'kraft',
  'نستله': 'nestle',
  'ابو كاس': 'abu kass',
  'الوطنيه': 'alwataniya',
  'فاين': 'fine',
  'تايد': 'tide',
  'بيرسيل': 'persil',
  'كلوركس': 'clorox',
  'هاينز': 'heinz',
  'قودي': 'goody',
  'السنبله': 'sunbulah',
  'الفوزان': 'alfozan',
  'افضل': 'afia',
  'عافيه': 'afia',
  'اريال': 'ariel',
  'داوني': 'downy',
  'فيري': 'fairy',
  'ديتول': 'dettol',
  'كولجيت': 'colgate',
  'بانتين': 'pantene',
  'دوف': 'dove',
  'لوزين': 'luzain',
  'هنا': 'hana',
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

List<String> _words(String s) =>
    foldAr(s).split(RegExp(r'[\s\-_/،,.()]+')).where((w) => w.length >= 2 && !RegExp(r'^\d').hasMatch(w)).toList();

bool _hasBrand(String title, String brand) {
  final t = foldAr(title);
  final words = _words(brand);
  if (words.isEmpty) return true;
  if (words.every(t.contains)) return true;
  final alias = _brandAliases[foldAr(brand)];
  return alias != null && t.contains(alias);
}

/// How [title] fits [want], or null when it is about something else. Every word
/// of the product's name must be there for a full match, so «حليب كامل الدسم»
/// does not take a low-fat one.
PriceMatch? matchOf(PriceWant want, String title) {
  final t = foldAr(title);
  bool has(String w) => t.contains(w.length > 3 && w.startsWith('ال') ? w.substring(2) : w);
  final name = _words(want.name);
  final some = name.isEmpty || name.any(has);
  final all = name.every(has);
  final hasBrand = want.brand.trim().isNotEmpty;
  final branded = hasBrand && _hasBrand(title, want.brand);
  if (!some && !branded) return null;
  if (hasBrand && !branded) return PriceMatch.other;
  if (!all) return branded ? PriceMatch.brand : PriceMatch.other;
  final ws = sizeOf(want.size);
  if (ws == null) return PriceMatch.exact;
  final os = sizeOf(title);
  if (os != null && ws.same(os)) return PriceMatch.exact;
  return hasBrand ? PriceMatch.brand : (os == null ? PriceMatch.brand : PriceMatch.other);
}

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
    final title = (r['t'] as String? ?? '').trim();
    final price = parsePrice(r['p'] as String? ?? '', bare: r['src'] == 'ld');
    if (title.isEmpty || price == null) continue;
    // A product's first price on the page is its price; later ones are old prices or per kilo.
    if (!seen.add(foldAr(title))) continue;
    var store = source.name;
    if (source.many) {
      final seller = (r['s'] as String? ?? '').trim();
      if (seller.isNotEmpty) store = seller;
    }
    out.add(PriceOffer(source.id, store, title, price, r['u'] as String? ?? ''));
  }
  return out;
}

/// Reads products and prices off any store page: schema.org data first, then
/// every short text with a price, its product card, title and link.
/// Struck-through prices and instalment offers are left out.
const priceExtractJs = r'''
(function(){
  var out=[], seen={};
  var cur='(?:SAR|SR|ر\\.?\\s?س\\.?|ريال|﷼)';
  var num='[0-9٠-٩][0-9٠-٩.,٫٬]*';
  var priceRe=new RegExp('(?:'+cur+'\\s*'+num+'|'+num+'\\s*'+cur+')','i');
  var skipRe=/(شهري|بالشهر|\/\s*شهر|دفعات|أقساط|اقساط|tabby|tamara|تابي|تمارا|per month|\/\s*mo|لكل\s|\/\s*(كجم|كغ|kg|100))/i;
  function add(t,p,u,src,s){
    t=(t||'').replace(/\s+/g,' ').trim().slice(0,220);
    if(t.length<3)return;
    var k=t+'|'+p; if(seen[k])return; seen[k]=1;
    out.push({t:t,p:String(p),u:u||location.href,src:src,s:s||''});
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
  var els=document.querySelectorAll('body *'), n=0;
  for(var i=0;i<els.length&&n<400;i++){
    var el=els[i];
    if(el.children.length>4)continue;
    var tx=(el.innerText||'').trim();
    if(!tx||tx.length>48||!priceRe.test(tx)||skipRe.test(tx))continue;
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
    var lines=(card.innerText||'').split('\n').map(function(x){return x.trim();}).filter(function(x){return x.length>2&&!priceRe.test(x);});
    var title=lines.slice().sort(function(x,y){return y.length-x.length;})[0]||'';
    var img=card.querySelector('img[alt]');
    if(img&&img.alt&&img.alt.length>title.length)title=img.alt;
    var seller='';
    for(var q=0;q<lines.length;q++){var l=lines[q];if(l!==title&&l.length<=32&&!/[0-9٠-٩]/.test(l)&&!/(توصيل|شحن|مجان|delivery|free|تقييم|reviews?)/i.test(l)){seller=l;}}
    add(title,tx,a.href,'dom',seller);
  }
  return JSON.stringify(out.slice(0,120));
})()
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
  const PriceRecord(this.store, this.title, this.price, this.url, this.at, {this.sure = false});

  Map<String, Object?> toJson() => {
    's': store,
    't': title,
    'p': price,
    'u': url,
    'a': at.toIso8601String(),
    if (sure) 'k': 1,
  };

  factory PriceRecord.fromJson(Map<String, dynamic> m) => PriceRecord(
    m['s'] as String,
    m['t'] as String? ?? '',
    m['p'] as int,
    m['u'] as String? ?? '',
    DateTime.parse(m['a'] as String),
    sure: m['k'] == 1,
  );
}

/// Prices found, kept on this phone only (meta `price_memory`, not synced, so
/// the family does not see them). Keyed by product: `s:<item id>|<brand id>`
/// for the shopping list, `w:<wish id>` for the wishlist.
class PriceMemory extends ChangeNotifier {
  PriceMemory._();
  static final instance = PriceMemory._();

  static const _key = 'price_memory';
  static const _srcKey = 'price_sources';

  /// How long a price counts for comparing stores.
  static const fresh = Duration(days: 21);

  AppDatabase? _db;
  Map<String, List<PriceRecord>> _all = {};
  List<PriceSource> _sources = PriceSource.defaults;
  bool _loaded = false;

  static String shopKey(String itemId, String? brandId) => 's:$itemId|${brandId ?? ''}';
  static String wishKey(String id) => 'w:$id';

  Future<void> load(AppDatabase db) async {
    if (_loaded && identical(db, _db)) return;
    _db = db;
    _all = decode(await db.getMeta(_key));
    _sources = decodeSources(await db.getMeta(_srcKey));
    _loaded = true;
    notifyListeners();
  }

  /// Test hook: memory with no database.
  @visibleForTesting
  void reset([Map<String, List<PriceRecord>>? all]) {
    _db = null;
    _all = all ?? {};
    _sources = PriceSource.defaults;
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
      return [for (final r in jsonDecode(raw) as List) PriceSource.fromJson(r as Map<String, dynamic>)];
    } catch (_) {
      return PriceSource.defaults;
    }
  }

  Future<void> _save() async {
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

  /// The latest price of each store, recent ones only, cheapest first.
  List<PriceRecord> latestByStore(String key, {DateTime? now}) {
    final limit = (now ?? DateTime.now()).subtract(fresh);
    final byStore = <String, PriceRecord>{};
    for (final r in history(key)) {
      if (r.at.isBefore(limit)) continue;
      final old = byStore[r.store];
      // A price picked by hand wins over one taken automatically the same day.
      if (old == null ||
          r.at.isAfter(old.at) && !(old.sure && !r.sure && r.at.difference(old.at).inHours < 24) ||
          r.sure && !old.sure && old.at.difference(r.at).inHours < 24) {
        byStore[r.store] = r;
      }
    }
    return byStore.values.toList()..sort((a, b) => a.price.compareTo(b.price));
  }

  PriceRecord? best(String key, {DateTime? now}) => latestByStore(key, now: now).firstOrNull;

  /// The price before the latest one at [store], to show a rise or a fall.
  PriceRecord? previousAt(String key, String store) {
    final list = history(key).where((r) => r.store == store).toList()..sort((a, b) => b.at.compareTo(a.at));
    return list.length < 2 ? null : list[1];
  }

  /// The latest price ever kept at [store].
  PriceRecord? lastAt(String key, String store) {
    PriceRecord? last;
    for (final r in history(key)) {
      if (r.store == store && (last == null || r.at.isAfter(last.at))) last = r;
    }
    return last;
  }

  Future<void> add(String key, PriceRecord r) => addAll(key, [r]);

  Future<void> addAll(String key, Iterable<PriceRecord> records) async {
    final list = [...history(key)];
    for (final r in records) {
      // The same price at the same store the same day is one record.
      list.removeWhere(
        (x) => x.store == r.store && x.price == r.price && _day(x.at) == _day(r.at) && (!x.sure || r.sure),
      );
      list.add(r);
    }
    list.sort((a, b) => a.at.compareTo(b.at));
    _all[key] = list.length > 40 ? list.sublist(list.length - 40) : list;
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

  /// The cheapest offer of each store among exact matches, as records taken
  /// automatically (so a later look at stores has them).
  static List<PriceRecord> autoRecords(PriceWant want, Iterable<PriceOffer> offers, DateTime at) {
    final byStore = <String, PriceOffer>{};
    for (final o in offers) {
      if (matchOf(want, o.title) != PriceMatch.exact) continue;
      final old = byStore[o.store];
      if (old == null || o.price < old.price) byStore[o.store] = o;
    }
    return [for (final o in byStore.values) PriceRecord(o.store, o.title, o.price, o.url, at)];
  }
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
  const BasketPick(this.line, this.record);
  int get total => record.price * line.qty;
}

/// The whole list priced at one store, or at two.
class BasketPlan {
  final List<String> stores;
  final List<BasketPick> picks;
  final List<BasketLine> missing;
  const BasketPlan(this.stores, this.picks, this.missing);
  int get total => picks.fold(0, (s, p) => s + p.total);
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

BasketResult priceBasket(List<BasketLine> lines, List<PriceRecord> Function(String key) prices) {
  final known = {for (final l in lines) l.key: prices(l.key)};
  final stores = {for (final v in known.values) ...v.map((r) => r.store)}.toList();

  BasketPlan plan(List<String> at) {
    final picks = <BasketPick>[];
    final missing = <BasketLine>[];
    for (final l in lines) {
      PriceRecord? best;
      for (final r in known[l.key]!) {
        if ((at.isEmpty || at.contains(r.store)) && (best == null || r.price < best.price)) best = r;
      }
      best == null ? missing.add(l) : picks.add(BasketPick(l, best));
    }
    return BasketPlan(at, picks, missing);
  }

  int better(BasketPlan a, BasketPlan b) =>
      a.missing.length != b.missing.length ? a.missing.length.compareTo(b.missing.length) : a.total.compareTo(b.total);

  final singles = [
    for (final s in stores) plan([s]),
  ]..sort(better);
  BasketPlan? pair;
  for (var i = 0; i < stores.length; i++) {
    for (var j = i + 1; j < stores.length; j++) {
      final p = plan([stores[i], stores[j]]);
      if (pair == null || better(p, pair) < 0) pair = p;
    }
  }
  if (pair != null && singles.isNotEmpty && better(pair, singles.first) >= 0) pair = null;
  // A pair where one store gives nothing is a single store.
  if (pair != null && pair.stores.any((s) => !pair!.picks.any((p) => p.record.store == s))) pair = null;
  return BasketResult(plan(const []), singles, pair);
}
