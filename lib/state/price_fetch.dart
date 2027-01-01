import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'price_hunt.dart';

/// Reads the big shops without opening their pages: only the list of products
/// is fetched, which takes about a second and leaves the phone free. When a
/// shop changes how it answers, null is returned and its page is opened instead.
class PriceFetch {
  PriceFetch._();

  static const ids = {'panda', 'danube', 'tamimi', 'amazon', 'nahdi'};

  /// Why the last shop did not answer, for tests.
  static Object? debugLast;

  static HttpClient? _client;
  static HttpClient get client => _client ??= HttpClient()
    ..connectionTimeout = const Duration(seconds: 10)
    ..maxConnectionsPerHost = 3
    ..userAgent =
        'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/130.0.0.0 Mobile Safari/537.36';
  static set client(HttpClient c) => _client = c;

  /// Tests: answers instead of the network.
  static Future<String> Function(Uri url, String? body)? fake;

  /// Shops that did not answer, and how often: after three times their pages
  /// are opened at once, until one answers again.
  static final _down = <String, int>{};

  static Future<List<PriceOffer>?> search(PriceSource source, String query) async {
    if ((_down[source.id] ?? 0) >= 3) return null;
    var r = await _search(source, query);
    // Amazon says no when asked too often: it is not asked twice.
    if (r == null && source.id != 'amazon') r = await _search(source, query);
    r == null ? _down[source.id] = (_down[source.id] ?? 0) + 1 : _down.remove(source.id);
    return r;
  }

  static Future<List<PriceOffer>?> _search(PriceSource source, String query) async {
    final q = Uri.encodeQueryComponent(query);
    try {
      switch (source.id) {
        case 'panda':
          return panda(source, await _get('https://panda.sa/ar/plp?search_key=$q'));
        case 'danube':
          return danube(
            source,
            await _get(
              'https://1d2iewlqad-dsn.algolia.net/1/indexes/spree_products/query'
              '?x-algolia-application-id=1D2IEWLQAD&x-algolia-api-key=87ca3b6b2ce56f0bb76fc194a8d170e2',
              body: jsonEncode({
                'query': query,
                'hitsPerPage': 60,
                'filters': 'tenant_id = 1',
                'attributesToRetrieve': ['full_name_ar', 'full_name_en', 'price', 'url_ar', 'in_stock', 'image'],
                'attributesToHighlight': <String>[],
              }),
            ),
          );
        case 'tamimi':
          const hidden = 'fmt_options%5Bhidden_fields%5D';
          return tamimi(
            source,
            await _get(
              'https://ac.cnstrc.com/v1/search/${Uri.encodeComponent(query)}?key=key_87HUpZO6lbVJRtwV&section=Products'
              '&num_results_per_page=50&$hidden=price.V152&$hidden=net_price.V152&$hidden=in_stock.V152&us=V152',
            ),
          );
        case 'nahdi':
          return nahdi(source, await _get('https://www.nahdionline.com/ar-sa/search?query=$q'));
        case 'amazon':
          return amazon(source, await _get('https://www.amazon.sa/s?k=$q&language=ar_AE'));
      }
    } catch (e) {
      debugLast = e;
    }
    return null;
  }

  static Future<String> _get(String url, {String? body}) async {
    final uri = Uri.parse(url);
    if (fake != null) return fake!(uri, body);
    Future<String> go() async {
      final r = await (body == null ? client.getUrl(uri) : client.postUrl(uri));
      r.headers.set(HttpHeaders.acceptLanguageHeader, 'ar-SA,ar;q=0.9,en;q=0.5');
      if (body != null) {
        r.headers.contentType = ContentType.json;
        r.add(utf8.encode(body));
      }
      final a = await r.close();
      final text = await a.transform(const Utf8Decoder(allowMalformed: true)).join();
      if (a.statusCode != 200) throw HttpException('${a.statusCode}');
      return text;
    }

    return go().timeout(const Duration(seconds: 12));
  }

  static int? _halalas(Object? v) {
    final n = v is num ? v.toDouble() : double.tryParse('$v');
    return n == null || n <= 0 || n > 1000000 ? null : (n * 100).round();
  }

  /// Panda's page carries its results as data for its own scripts.
  static List<PriceOffer>? panda(PriceSource s, String html) {
    final at = html.indexOf(r'\"products\":[');
    if (at < 0) return html.contains(r'\"search_result_count\":0') ? const [] : null;
    // The list ends with the script's text; brackets are counted outside strings.
    final end = html.indexOf('</script>', at);
    final part = html.substring(at + r'\"products\":'.length, end < 0 ? html.length : end);
    final text = jsonDecode('"${part.substring(0, part.lastIndexOf('"'))}"') as String;
    final list = jsonDecode(text.substring(0, _closing(text) + 1)) as List;
    return [
      for (final p in list.whereType<Map>())
        for (final v in (p['varieties'] as List? ?? const []).whereType<Map>())
          if (_halalas(v['price']) case final price? when v['availability'] != 0)
            PriceOffer(
              s.id,
              s.name,
              _sized('${p['name']}', '${v['size'] ?? ''} ${v['unit'] ?? ''}'),
              price,
              'https://panda.sa/ar/p/${p['id']}',
              image: '${v['imageURL'] ?? ''}',
            ),
    ];
  }

  /// Nahdi's page carries its search's answer, as plain data or as a script's text.
  static List<PriceOffer>? nahdi(PriceSource s, String html) {
    var text = html;
    var at = text.indexOf('"hits":[');
    if (at < 0) {
      final from = html.indexOf(r'\"hits\":[');
      if (from < 0) return null;
      final end = html.indexOf('</script>', from);
      final part = html.substring(from, end < 0 ? html.length : end);
      text = jsonDecode('"${part.substring(0, part.lastIndexOf('"'))}"') as String;
      at = 0;
    }
    text = text.substring(at + '"hits":'.length);
    final list = jsonDecode(text.substring(0, _closing(text) + 1)) as List;
    return [
      for (final h in list.whereType<Map>())
        if (h['price'] case {'SAR': {'default': final Object v}})
          if (_halalas(v) case final price?)
            PriceOffer(
              s.id,
              s.name,
              '${h['name'] ?? ''}'.replaceAll(RegExp(r'\s+'), ' ').trim(),
              price,
              'https://www.nahdionline.com/ar-sa/${Uri.tryParse('${h['url']}')?.pathSegments.lastOrNull ?? 'p'}/pdp/${h['sku']}',
              image: '${h['image_url'] ?? ''}',
            ),
    ];
  }

  static int _closing(String t) {
    var depth = 0, quoted = false;
    for (var i = 0; i < t.length; i++) {
      final c = t[i];
      if (quoted) {
        if (c == r'\') {
          i++;
        } else if (c == '"') {
          quoted = false;
        }
      } else if (c == '"') {
        quoted = true;
      } else if (c == '[' || c == '{') {
        depth++;
      } else if ((c == ']' || c == '}') && --depth == 0) {
        return i;
      }
    }
    throw const FormatException('open list');
  }

  static List<PriceOffer>? danube(PriceSource s, String json) {
    final hits = (jsonDecode(json) as Map)['hits'] as List;
    return [
      for (final h in hits.whereType<Map>())
        if (_halalas(h['price']) case final price? when h['in_stock'] != false && h['url_ar'] != null)
          PriceOffer(
            s.id,
            s.name,
            '${h['full_name_ar'] ?? h['full_name_en'] ?? ''}'.trim(),
            price,
            'https://danube.sa/ar${'${h['url_ar']}'.replaceFirst(RegExp(r'^/ar(?=/)'), '')}',
            image: '${h['image'] ?? ''}',
          ),
    ];
  }

  static final _free = RegExp(r'(\d+)\s*\+\s*(\d+)\s*(?:free)?\s*x\s*', caseSensitive: false);

  static List<PriceOffer>? tamimi(PriceSource s, String json) {
    final list = ((jsonDecode(json) as Map)['response'] as Map)['results'] as List;
    Object? at(Object? m) => m is Map && m.isNotEmpty ? m.values.first : null;
    return [
      for (final r in list.whereType<Map>())
        if (r['data'] case final Map d)
          if (_halalas(at(d['net_price']) ?? at(d['price'])) case final price? when at(d['in_stock']) != false)
            PriceOffer(
              s.id,
              s.name,
              // «5 + 1 free x 120g» is six.
              '${d['brand'] ?? ''} ${r['value'] ?? ''} ${d['variant'] ?? ''}'
                  .replaceAllMapped(_free, (m) => '${int.parse(m[1]!) + int.parse(m[2]!)} x ')
                  .trim(),
              price,
              '${d['url'] ?? ''}',
              image: '${d['image_url'] ?? ''}',
            ),
    ];
  }

  static final _asin = RegExp(r'data-asin="([A-Z0-9]{8,12})"');
  static final _img = RegExp(r'<img[^>]*class="s-image"[^>]*>');
  static final _attr = {
    for (final a in const ['src', 'alt']) a: RegExp(' $a="([^"]*)"'),
  };
  static final _h2 = RegExp(r'<h2[^>]*?(?:aria-label="([^"]*)")?[^>]*>(.*?)</h2>', dotAll: true);
  static final _price = RegExp(
    r'<span class="a-price"(?![^>]*data-a-strike="true")[^>]*>\s*<span class="a-offscreen">([^<]*)</span>',
  );

  static List<PriceOffer>? amazon(PriceSource s, String html) {
    final parts = html.split('data-component-type="s-search-result"');
    if (parts.length < 2) return null; // a check for robots, or another layout
    final out = <PriceOffer>[];
    for (var i = 1; i < parts.length; i++) {
      // The product's number stands before the mark on some pages, after it on others.
      final before = parts[i - 1];
      final id =
          _asin.allMatches(before.substring(before.lastIndexOf('<'))).lastOrNull?.group(1) ??
          _asin.firstMatch(parts[i].substring(0, parts[i].indexOf('>') + 1))?.group(1);
      if (id == null) continue;
      final img = _img.firstMatch(parts[i])?.group(0) ?? '';
      var title = _attr['alt']!.firstMatch(img)?.group(1) ?? '';
      for (final h in _h2.allMatches(parts[i])) {
        final t = h.group(1) ?? h.group(2)!.replaceAll(RegExp(r'<[^>]*>'), ' ');
        if (t.trim().length > title.length) title = t;
      }
      final price = parsePrice(_plain(_price.firstMatch(parts[i])?.group(1) ?? ''));
      title = cleanTitle(_plain(title));
      if (title.isEmpty || price == null) continue;
      out.add(
        PriceOffer(
          s.id,
          s.name,
          title,
          price,
          'https://www.amazon.sa/dp/$id',
          image: _plain(_attr['src']!.firstMatch(img)?.group(1) ?? ''),
        ),
      );
    }
    return out;
  }

  static String _plain(String t) => t
      .replaceAll('&amp;', '&')
      .replaceAll('&quot;', '"')
      .replaceAll('&#39;', "'")
      .replaceAll('&nbsp;', ' ')
      .replaceAllMapped(RegExp(r'&#(x?)([0-9a-fA-F]+);'), (m) {
        final c = int.tryParse(m[2]!, radix: m[1]!.isEmpty ? 10 : 16);
        return c == null ? ' ' : String.fromCharCode(c);
      })
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();

  /// The size is added to a name that does not say it.
  static String _sized(String name, String size) =>
      sizeOf(name) != null || sizeOf(size) == null ? name.trim() : '${name.trim()} ${size.trim()}';
}
