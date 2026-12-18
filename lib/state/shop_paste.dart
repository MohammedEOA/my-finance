import '../data/purchases.dart';

/// One line of a pasted shopping list and the product it most likely means.
class PastedLine {
  final String raw;
  final String name;
  final int qty; // 0 = not written
  final ShopItem? match;
  final double score; // 1 = the same name
  /// Other close products, best first (for picking another one).
  final List<ShopItem> others;
  const PastedLine({
    required this.raw,
    required this.name,
    required this.qty,
    required this.match,
    required this.score,
    this.others = const [],
  });

  bool get exact => match != null && score >= 1;
}

/// Arabic text made comparable: no diacritics, one form of alef/ta marbuta/ya,
/// no «ال» at the start of a word, one space.
String shopKey(String s) {
  var t = s
      .replaceAll(RegExp('[\u064B-\u0652\u0640\u0670]'), '')
      .replaceAll(RegExp('[أإآٱ]'), 'ا')
      .replaceAll('ة', 'ه')
      .replaceAll('ى', 'ي')
      .replaceAll('ؤ', 'و')
      .replaceAll('ئ', 'ي')
      .toLowerCase()
      .replaceAll(RegExp(r'[^\u0621-\u064Aa-z0-9 ]'), ' ');
  t = t
      .split(RegExp(r'\s+'))
      .where((w) => w.isNotEmpty)
      .map((w) {
        if (w.length > 4 && w.startsWith('ال')) return w.substring(2);
        return w;
      })
      .join(' ');
  return t.trim();
}

const _digits = {'٠': '0', '١': '1', '٢': '2', '٣': '3', '٤': '4', '٥': '5', '٦': '6', '٧': '7', '٨': '8', '٩': '9'};

String _western(String s) => s.split('').map((c) => _digits[c] ?? c).join();

/// Splits a pasted list into lines with an optional quantity:
/// «2 حليب», «حليب ×2», «حليب 2», «- خبز», «1) أرز», «حليب، خبز».
List<({String raw, String name, int qty})> splitPasted(String text) {
  final out = <({String raw, String name, int qty})>[];
  for (var line in text.split(RegExp(r'[\n\r،,؛;]+'))) {
    final raw = line.trim();
    if (raw.isEmpty) continue;
    var t = _western(raw);
    // Bullets and numbering: «-», «•», «*», «1-», «1)», «1.».
    t = t.replaceFirst(RegExp(r'^\s*(?:[-•*▪●◦✓✔☐□]+|\d+\s*[-).:]\s+)\s*'), '');
    var qty = 0;
    final lead = RegExp(r'^(\d{1,3})\s*[x×*]?\s+(.+)$').firstMatch(t);
    final tail = RegExp(r'^(.+?)\s*[x×*]?\s*(\d{1,3})\s*(?:حبه|حبة|حبات|علب|علبه|علبة|كيس|اكياس|أكياس|كرتون|حبتين)?$')
        .firstMatch(t);
    if (lead != null) {
      qty = int.parse(lead.group(1)!);
      t = lead.group(2)!;
    } else if (tail != null) {
      qty = int.parse(tail.group(2)!);
      t = tail.group(1)!;
    } else if (RegExp(r'(?:^|\s)(?:حبتين|علبتين|كيسين|كرتونين)$').hasMatch(t)) {
      qty = 2;
      t = t.replaceFirst(RegExp(r'\s*(?:حبتين|علبتين|كيسين|كرتونين)$'), '');
    }
    t = t.trim();
    if (t.isEmpty || shopKey(t).isEmpty) continue;
    out.add((raw: raw, name: t, qty: qty));
  }
  return out;
}

int _distance(String a, String b) {
  if (a == b) return 0;
  if (a.isEmpty) return b.length;
  if (b.isEmpty) return a.length;
  var prev = List<int>.generate(b.length + 1, (i) => i);
  for (var i = 1; i <= a.length; i++) {
    final cur = List<int>.filled(b.length + 1, 0)..[0] = i;
    for (var j = 1; j <= b.length; j++) {
      final cost = a[i - 1] == b[j - 1] ? 0 : 1;
      cur[j] = [prev[j] + 1, cur[j - 1] + 1, prev[j - 1] + cost].reduce((x, y) => x < y ? x : y);
    }
    prev = cur;
  }
  return prev[b.length];
}

/// How alike two names are, 0..1 (1 = the same once normalised).
double nameScore(String typed, String product) {
  final a = shopKey(typed), b = shopKey(product);
  if (a.isEmpty || b.isEmpty) return 0;
  if (a == b) return 1;
  final spelled = 1 - _distance(a, b) / (a.length > b.length ? a.length : b.length);
  // One holds the other as whole words («حليب» / «حليب طازج»).
  final wa = a.split(' ').toSet(), wb = b.split(' ').toSet();
  final shared = wa.intersection(wb).length;
  final words = shared == 0 ? 0.0 : 0.6 + 0.3 * shared / (wa.length > wb.length ? wa.length : wb.length);
  // Word by word with spelling slips («حلييب طازج» / «حليب طازج»).
  var near = 0.0;
  for (final x in wa) {
    var best = 0.0;
    for (final y in wb) {
      final d = 1 - _distance(x, y) / (x.length > y.length ? x.length : y.length);
      if (d > best) best = d;
    }
    near += best;
  }
  final wordsNear = near / (wa.length > wb.length ? wa.length : wb.length) * 0.9;
  return [spelled, words, wordsNear].reduce((x, y) => x > y ? x : y).clamp(0, 0.99);
}

/// Below this a product is not suggested at all.
const shopSuggestMin = 0.6;

/// Each pasted line with its product: the same name, or the closest one to confirm.
List<PastedLine> matchPasted(String text, List<ShopItem> items) {
  final out = <PastedLine>[];
  for (final l in splitPasted(text)) {
    final scored = [for (final i in items) (i: i, s: nameScore(l.name, i.name))]..sort((a, b) => b.s.compareTo(a.s));
    final best = scored.isEmpty || scored.first.s < shopSuggestMin ? null : scored.first;
    out.add(
      PastedLine(
        raw: l.raw,
        name: l.name,
        qty: l.qty,
        match: best?.i,
        score: best?.s ?? 0,
        others: [
          for (final x in scored.skip(best == null ? 0 : 1).take(4))
            if (x.s >= 0.4) x.i,
        ],
      ),
    );
  }
  return out;
}
