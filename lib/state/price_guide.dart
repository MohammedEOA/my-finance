import 'dart:convert';

import '../util/format.dart';
import 'price_hunt.dart';
import 'price_kinds.dart';

/// What is meant by one product of the list: how to search for it, the words a
/// result must and must not have, and what it can cost. Comes from a file the
/// person imports, so nobody else's app has it.
class PriceGuide {
  final String name;

  /// Search words, Arabic and English.
  final String ar;
  final String en;

  /// A result has one word of each group («دقيق|طحين», «بر|اسمر»).
  final List<String> must;
  final String not;

  /// What a kilo, litre or piece costs, or the whole thing for unit «any» (riyals).
  final double? low, high;
  final String unit; // kg, l, pc, any

  /// The packs worth buying: grams, millilitres or pieces in all.
  final double? from, to;

  /// f:dry, f:frozen… or empty.
  final String form;

  const PriceGuide(
    this.name, {
    this.ar = '',
    this.en = '',
    this.must = const [],
    this.not = '',
    this.low,
    this.high,
    this.unit = 'any',
    this.from,
    this.to,
    this.form = '',
  });

  factory PriceGuide.fromJson(Map<String, dynamic> m) {
    double? n(String k) => (m[k] as num?)?.toDouble();
    return PriceGuide(
      '${m['name']}',
      ar: '${m['ar'] ?? ''}',
      en: '${m['en'] ?? ''}',
      must: [for (final x in m['must'] as List? ?? const []) '$x'],
      not: '${m['not'] ?? ''}',
      low: n('low'),
      high: n('high'),
      unit: '${m['unit'] ?? 'any'}',
      from: n('from'),
      to: n('to'),
      form: '${m['form'] ?? ''}',
    );
  }

  Map<String, Object?> toJson() => {
    'name': name,
    'ar': ar,
    'en': en,
    'must': must,
    'not': not,
    'low': ?low,
    'high': ?high,
    'unit': unit,
    'from': ?from,
    'to': ?to,
    if (form.isNotEmpty) 'form': form,
  };

  static const kind = 'mali-price-guide';

  static String keyOf(String name) => foldAr(name).replaceAll(RegExp(r'\s+'), ' ').trim();

  /// Reads a guide file; throws a [FormatException] when it is something else.
  static Map<String, PriceGuide> read(String text) {
    final Object? m;
    try {
      m = jsonDecode(text);
    } catch (_) {
      throw const FormatException('not a guide');
    }
    if (m is! Map || m['kind'] != kind || m['items'] is! List) throw const FormatException('not a guide');
    return {
      for (final i in (m['items'] as List).whereType<Map<String, dynamic>>())
        if (i['name'] != null) keyOf('${i['name']}'): PriceGuide.fromJson(i),
    };
  }

  static String write(Iterable<PriceGuide> items) => jsonEncode({
    'kind': kind,
    'version': 1,
    'items': [for (final i in items) i.toJson()],
  });

  bool means(String title) {
    final t = titleTokens(title);
    return must.every((g) => hasPhrase(t, g));
  }

  /// Ruled out, unless a word is one of [but] (a kind he picked himself).
  bool rulesOut(String title, {Iterable<String> but = const []}) {
    if (not.isEmpty) return false;
    final t = titleTokens(title);
    final free = {for (final b in but) ...b.split('|').map(foldAr)};
    final words = free.isEmpty ? not : not.split('|').where((w) => !free.contains(foldAr(w))).join('|');
    return words.isNotEmpty && hasPhrase(t, words);
  }

  static bool _measures(String unit, String of) =>
      unit == 'pc' ? of == 'pc' : unit != 'any' && (of == 'g' || of == 'ml');

  /// A pack he would buy, at a price it can have.
  bool sensible(String title, int price) {
    final z = sizeOf(title);
    if (unit == 'any') return _within(price / 100, low, high);
    if (z == null || !_measures(unit, z.unit)) {
      // Not said: at least the whole price is possible.
      final k = unit == 'pc' ? 1 : 1000;
      return _within(
        price / 100,
        low == null || from == null ? null : low! * from! / k,
        high == null || to == null ? null : high! * to! / k,
      );
    }
    if (!_within(z.total, from, to)) return false;
    return _within(price / 100 / z.total * (unit == 'pc' ? 1 : 1000), low, high);
  }

  static bool _within(double v, double? a, double? b) => (a == null || v >= a) && (b == null || v <= b);
}
