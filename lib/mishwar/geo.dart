import 'dart:math';

import 'text.dart';

class LatLng {
  final double lat;
  final double lng;
  const LatLng(this.lat, this.lng);

  Map<String, dynamic> toJson() => {'lat': lat, 'lng': lng};

  static LatLng? fromJson(Object? j) {
    if (j is! Map) return null;
    final a = j['lat'], b = j['lng'];
    if (a is! num || b is! num) return null;
    return LatLng(a.toDouble(), b.toDouble());
  }

  String get text => '${lat.toStringAsFixed(6)},${lng.toStringAsFixed(6)}';

  @override
  bool operator ==(Object other) => other is LatLng && other.lat == lat && other.lng == lng;
  @override
  int get hashCode => Object.hash(lat, lng);
}

final _patterns = [
  RegExp(r'!3d(-?\d+\.\d+)!4d(-?\d+\.\d+)'),
  RegExp(r'[?&](?:q|query|ll|destination|daddr|center|sll)=(?:loc:)?\s*(-?\d{1,3}\.\d+)\s*,\s*(-?\d{1,3}\.\d+)'),
  RegExp(r'@(-?\d{1,3}\.\d+),(-?\d{1,3}\.\d+)'),
  RegExp(r'(-?\d{1,2}\.\d+)\s*[,،]\s*(-?\d{1,3}\.\d+)'),
];

/// Coordinates from a Google Maps link, a WhatsApp location link or "lat, lng".
LatLng? parseLoc(String? input) {
  if (input == null || input.trim().isEmpty) return null;
  var s = westernDigits(input);
  try {
    s = Uri.decodeFull(s);
  } catch (_) {}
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
  // A page that only sends on to the full Maps address: read it from there.
  for (final m in RegExp(r'''https?:(?://|\\/\\/)(?:www\.)?google\.[a-z.]+(?:/|\\/)maps[^"'\s<>]*''').allMatches(t)) {
    final ll = parseLoc(m[0]!.replaceAll(r'\/', '/'));
    if (ll != null) return ll;
  }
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
  return null;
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
  final q = <String, String>{'api': '1', 'travelmode': 'driving', 'destination': dest.text};
  if (way.isNotEmpty) q['waypoints'] = way.map((e) => e.text).join('|');
  if (origin != null) q['origin'] = origin.text;
  return Uri.https('www.google.com', '/maps/dir/', q).toString();
}
