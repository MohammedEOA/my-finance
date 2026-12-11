import 'dart:math';

import 'text.dart';

class LatLng {
  final double lat;
  final double lng;

  /// Only guessed from a Google place id (can be off by a few km): it sets no
  /// district and raises no district warning.
  final bool approx;

  /// For an approximate spot: the place's name and address as Google wrote
  /// them in its link, so a route can lead to the place itself.
  final String place;
  const LatLng(this.lat, this.lng, {this.approx = false, this.place = ''});

  Map<String, dynamic> toJson() => {
    'lat': lat,
    'lng': lng,
    if (approx) 'approx': true,
    if (place.isNotEmpty) 'place': place,
  };

  static LatLng? fromJson(Object? j) {
    if (j is! Map) return null;
    final a = j['lat'], b = j['lng'];
    if (a is! num || b is! num) return null;
    return LatLng(a.toDouble(), b.toDouble(), approx: j['approx'] == true, place: (j['place'] ?? '') as String);
  }

  String get text => '${lat.toStringAsFixed(6)},${lng.toStringAsFixed(6)}';

  /// How a route names this stop: by the place's name when its spot is only
  /// approximate (Maps finds it exactly), else by its coordinates.
  String get stop => approx && place.isNotEmpty ? place : text;

  @override
  bool operator ==(Object other) => other is LatLng && other.lat == lat && other.lng == lng;
  @override
  int get hashCode => Object.hash(lat, lng);
}

/// Where a Google Maps place is, from its feature id («0x15c2…:0xb5b3…», in
/// `!1s…` or `ftid=`): the first half is an S2 cell near the place, usually on
/// it but for some places a few km away, so it is marked [LatLng.approx].
LatLng? latLngOfFeature(String? s) {
  final m = RegExp(r'0x([0-9a-fA-F]{16}):0x[0-9a-fA-F]+').firstMatch(s ?? '');
  if (m == null) return null;
  final hex = m[1]!;
  final id = (int.parse(hex.substring(0, 8), radix: 16) << 32) | int.parse(hex.substring(8), radix: 16);
  if (id == 0) return null;
  final face = id >>> 61;
  if (face > 5) return null;
  const posToIJ = [
    [0, 1, 3, 2],
    [0, 2, 3, 1],
    [3, 2, 0, 1],
    [3, 1, 0, 2],
  ];
  const posToOrient = [1, 0, 0, 3];
  var orient = face & 1, i = 0, j = 0;
  for (var level = 0; level < 30; level++) {
    final pos = (id >>> (59 - 2 * level)) & 3;
    final ij = posToIJ[orient][pos];
    i = (i << 1) | (ij >> 1);
    j = (j << 1) | (ij & 1);
    orient ^= posToOrient[pos];
  }
  double uv(double st) => st >= 0.5 ? (4 * st * st - 1) / 3 : (1 - 4 * (1 - st) * (1 - st)) / 3;
  final u = uv((i + 0.5) / (1 << 30)), v = uv((j + 0.5) / (1 << 30));
  final (x, y, z) = switch (face) {
    0 => (1.0, u, v),
    1 => (-u, 1.0, v),
    2 => (-u, -v, 1.0),
    3 => (-1.0, -v, -u),
    4 => (v, -1.0, -u),
    _ => (v, u, -1.0),
  };
  final lat = atan2(z, sqrt(x * x + y * y)) * 180 / pi, lng = atan2(y, x) * 180 / pi;
  if (lat == 0 && lng == 0) return null;
  return LatLng(double.parse(lat.toStringAsFixed(7)), double.parse(lng.toStringAsFixed(7)), approx: true);
}

final _patterns = [
  RegExp(r'!3d(-?\d+\.\d+)!4d(-?\d+\.\d+)'),
  RegExp(r'[?&](?:q|query|ll|destination|daddr|center|sll)=(?:loc:)?\s*(-?\d{1,3}\.\d+)\s*,\s*(-?\d{1,3}\.\d+)'),
  RegExp(r'@(-?\d{1,3}\.\d+),(-?\d{1,3}\.\d+)'),
  RegExp(r'(-?\d{1,2}\.\d+)\s*[,،]\s*(-?\d{1,3}\.\d+)'),
];

const jeddah = LatLng(21.54, 39.17);
const _olc = '23456789CFGHJMPQRVWX';

/// The spot of a plus code in [s] («Q52C+MHF» or a full «7GF7Q52C+MHF»), a
/// short one taken as the one nearest [near].
LatLng? plusCodeLoc(String s, {LatLng near = jeddah}) {
  final m = RegExp(r'(?<![0-9A-Za-z])([23456789CFGHJMPQRVWX]{4,8})\+([23456789CFGHJMPQRVWX]{2,3})(?![0-9A-Za-z])')
      .firstMatch(s);
  if (m == null || m[1]!.length.isOdd) return null;
  var code = m[1]!;
  final missing = 8 - code.length;
  if (missing > 0) {
    // The leading digits from [near].
    var lat = near.lat + 90, lng = near.lng + 180, res = 20.0, pre = '';
    for (var k = 0; k < missing ~/ 2; k++) {
      final a = (lat / res).floor(), b = (lng / res).floor();
      pre += _olc[a] + _olc[b];
      lat -= a * res;
      lng -= b * res;
      res /= 20;
    }
    code = pre + code;
  }
  code += m[2]!;
  var lat = -90.0, lng = -180.0, res = 20.0, last = res;
  for (var k = 0; k < 10 && k < code.length; k += 2) {
    lat += _olc.indexOf(code[k]) * res;
    lng += _olc.indexOf(code[k + 1]) * res;
    last = res;
    res /= 20;
  }
  var rLat = last, rLng = last;
  for (var k = 10; k < code.length; k++) {
    rLat /= 5;
    rLng /= 4;
    final d = _olc.indexOf(code[k]);
    lat += (d ~/ 4) * rLat;
    lng += (d % 4) * rLng;
  }
  lat += rLat / 2;
  lng += rLng / 2;
  if (missing > 0) {
    // The nearest of the neighbouring cells.
    final span = 20 / pow(20, missing ~/ 2 - 1), half = span / 2;
    if (near.lat + half < lat) lat -= span;
    if (near.lat - half > lat) lat += span;
    if (near.lng + half < lng) lng -= span;
    if (near.lng - half > lng) lng += span;
  }
  return LatLng(lat, lng);
}

/// The place's name and address in a Google Maps link (`q=…` or `/place/…/`).
String placeNameIn(String url) {
  final u = Uri.tryParse(findUrl(url).isEmpty ? url.trim() : findUrl(url));
  if (u == null) return '';
  var name = u.queryParameters['q'] ?? u.queryParameters['query'] ?? '';
  if (name.isEmpty) {
    final i = u.pathSegments.indexOf('place');
    if (i >= 0 && i + 1 < u.pathSegments.length) name = u.pathSegments[i + 1];
  }
  name = name.replaceAll('+', ' ').replaceAll(RegExp('[\u200e\u200f\u202a-\u202e]'), '').trim();
  // Coordinates are not a name.
  return RegExp(r'^-?\d+\.\d+\s*,').hasMatch(name) ? '' : name;
}

/// Coordinates from a Google Maps link, a WhatsApp location link or "lat, lng".
LatLng? parseLoc(String? input) {
  if (input == null || input.trim().isEmpty) return null;
  var s = westernDigits(input);
  try {
    s = Uri.decodeFull(s);
  } catch (_) {}
  // The place's own pin first; else its plus code («Q52C+MHF»), placed by its
  // feature id or Jeddah; else the feature id alone (only near the place: it
  // can be off by a few km).
  final pin = RegExp(r'!3d(-?\d+\.\d+)!4d(-?\d+\.\d+)').firstMatch(s);
  if (pin == null) {
    final f = latLngOfFeature(s);
    final code = plusCodeLoc(s, near: f ?? jeddah);
    if (code != null) return code;
    // The map's view of a shared place is centred on it: nearer than the feature id.
    if (f != null) {
      final name = placeNameIn(input);
      for (final re in [_patterns[1], _patterns[2]]) {
        final m = re.firstMatch(s);
        final lat = double.tryParse(m?[1] ?? ''), lng = double.tryParse(m?[2] ?? '');
        if (lat != null && lng != null && distanceKm(LatLng(lat, lng), f) < 5) return LatLng(lat, lng);
      }
      return LatLng(f.lat, f.lng, approx: true, place: name);
    }
  }
  s = s.replaceAll('+', ' ');
  for (final re in _patterns) {
    final m = re.firstMatch(s);
    if (m == null) continue;
    final lat = double.tryParse(m[1]!), lng = double.tryParse(m[2]!);
    if (lat != null && lng != null && lat.abs() <= 90 && lng.abs() <= 180) return LatLng(lat, lng);
  }
  return null;
}

/// Coordinates written inside a Google Maps page (the map's centre, the pin).
LatLng? coordsInHtml(String html) {
  final t = html.replaceAll(RegExp('%2C', caseSensitive: false), ',').replaceAll(r'\u0026', '&');
  // The place's own pin, or its feature id, before any map view (which may be
  // centred on where the phone is, not on the place).
  final pin = RegExp(r'!3d(-?\d+\.\d+)!4d(-?\d+\.\d+)').firstMatch(t);
  if (pin != null) return LatLng(double.parse(pin[1]!), double.parse(pin[2]!));
  // The full Maps addresses in the page: one with the place's spot first, the
  // feature id (a few km off at times) only after.
  LatLng? rough, view;
  for (final m in RegExp(r'''https?:(?://|\\/\\/)(?:www\.)?google\.[a-z.]+(?:/|\\/)maps[^"'\s<>]*''').allMatches(t)) {
    final u = m[0]!.replaceAll(r'\/', '/');
    final ll = parseLoc(u);
    // Only the place's pin or plus code: a map view may be around the phone.
    final exact = u.contains('!3d') || plusCodeLoc(u) != null;
    if (ll != null && !ll.approx && exact) return ll;
    if (ll != null && ll.approx) rough ??= ll;
    if (ll != null && !ll.approx) view ??= ll;
  }
  final f = latLngOfFeature(t) ?? rough;
  if (f != null) return f;
  for (final re in [
    RegExp(r'!3d(-?\d+\.\d+)!4d(-?\d+\.\d+)'),
    RegExp(r'center=(-?\d{1,2}\.\d+),(-?\d{1,3}\.\d+)'),
    RegExp(r'markers=(-?\d{1,2}\.\d+),(-?\d{1,3}\.\d+)'),
    RegExp(r'@(-?\d{1,2}\.\d{3,}),(-?\d{1,3}\.\d{3,})'),
    RegExp(r'\[null,null,(-?\d{1,2}\.\d{3,}),(-?\d{1,3}\.\d{3,})\]'),
  ]) {
    final m = re.firstMatch(t);
    if (m == null) continue;
    final lat = double.parse(m[1]!), lng = double.parse(m[2]!);
    if (lat.abs() <= 90 && lng.abs() <= 180 && (lat != 0 || lng != 0)) return LatLng(lat, lng);
  }
  return view;
}

String findUrl(String? s) => RegExp(r'https?://\S+').firstMatch(s ?? '')?.group(0) ?? '';

/// Short links (maps.app.goo.gl …) hold no coordinates until they're opened.
bool isShortLink(String? s) => RegExp(r'goo\.gl|maps\.app|g\.co/|bit\.ly', caseSensitive: false).hasMatch(s ?? '');

/// Kilometres between two points.
double distanceKm(LatLng a, LatLng b) {
  const r = 6371.0;
  double rad(double x) => x * pi / 180;
  final dl = rad(b.lat - a.lat), dg = rad(b.lng - a.lng);
  final h = pow(sin(dl / 2), 2) + cos(rad(a.lat)) * cos(rad(b.lat)) * pow(sin(dg / 2), 2);
  return 2 * r * asin(sqrt(h));
}

bool inPolygon(LatLng p, List<LatLng> poly) {
  var inside = false;
  for (var i = 0, j = poly.length - 1; i < poly.length; j = i++) {
    final xi = poly[i].lng, yi = poly[i].lat, xj = poly[j].lng, yj = poly[j].lat;
    if ((yi > p.lat) != (yj > p.lat) && p.lng < (xj - xi) * (p.lat - yi) / (yj - yi) + xi) inside = !inside;
  }
  return inside;
}

/// The order of [stops] that makes the shortest drive from [origin] (if known)
/// through all of them and on to [target] (if known).
List<T> bestOrder<T>(List<T> stops, LatLng Function(T) at, {LatLng? origin, LatLng? target}) {
  if (stops.length < 2 && origin == null) return List.of(stops);
  double cost(List<T> l) {
    var c = 0.0;
    var prev = origin;
    for (final s in l) {
      if (prev != null) c += distanceKm(prev, at(s));
      prev = at(s);
    }
    if (target != null && prev != null) c += distanceKm(prev, target);
    return c;
  }

  if (stops.length > 7) {
    // Too many to try every order: nearest next stop each time.
    final rest = List.of(stops), out = <T>[];
    var cur = origin ?? at(rest.first);
    while (rest.isNotEmpty) {
      rest.sort((a, b) => distanceKm(cur, at(a)).compareTo(distanceKm(cur, at(b))));
      final n = rest.removeAt(0);
      out.add(n);
      cur = at(n);
    }
    return out;
  }
  var best = List.of(stops);
  var bestCost = double.infinity;
  void perm(List<T> left, List<T> done) {
    if (left.isEmpty) {
      final c = cost(done);
      if (c < bestCost) {
        bestCost = c;
        best = done;
      }
      return;
    }
    for (var i = 0; i < left.length; i++) {
      perm([...left.sublist(0, i), ...left.sublist(i + 1)], [...done, left[i]]);
    }
  }

  perm(stops, []);
  return best;
}

/// Google Maps directions through [points] in order, starting where the phone is.
String routeUrl(List<LatLng> points, {LatLng? origin}) {
  if (points.isEmpty) return '';
  final dest = points.last;
  final way = points.sublist(0, points.length - 1);
  final q = <String, String>{'api': '1', 'travelmode': 'driving', 'destination': dest.stop};
  if (way.isNotEmpty) q['waypoints'] = way.map((e) => e.stop).join('|');
  if (origin != null) q['origin'] = origin.stop;
  return Uri.https('www.google.com', '/maps/dir/', q).toString();
}
