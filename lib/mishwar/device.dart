import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import 'geo.dart';

export 'text.dart' show clockText;

/// Opens WhatsApp, Google Maps or any link in its own app.
Future<bool> openLink(String url) async {
  try {
    return await launchUrl(Uri.parse(url), mode: LaunchMode.externalApplication);
  } catch (_) {
    return false;
  }
}

Future<void> shareText(String text) => SharePlus.instance.share(ShareParams(text: text));

Future<void> copyText(String text) => Clipboard.setData(ClipboardData(text: text));

Future<String> pasteText() async => (await Clipboard.getData(Clipboard.kTextPlain))?.text ?? '';

/// The phone's location now, or null (no permission, GPS off, too slow).
Future<LatLng?> currentLocation() async {
  try {
    if (!await Geolocator.isLocationServiceEnabled()) return null;
    var p = await Geolocator.checkPermission();
    if (p == LocationPermission.denied) p = await Geolocator.requestPermission();
    if (p == LocationPermission.denied || p == LocationPermission.deniedForever) return null;
    final pos = await Geolocator.getCurrentPosition(
      locationSettings: const LocationSettings(accuracy: LocationAccuracy.high, timeLimit: Duration(seconds: 15)),
    );
    return LatLng(pos.latitude, pos.longitude);
  } catch (e) {
    debugPrint('location failed: $e');
    try {
      final last = await Geolocator.getLastKnownPosition();
      return last == null ? null : LatLng(last.latitude, last.longitude);
    } catch (_) {
      return null;
    }
  }
}

/// Follows a short link (maps.app.goo.gl …) to the full Google Maps link,
/// which has the coordinates. Returns null when it can't be reached.
Future<String?> expandShortLink(String url) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
  var cur = Uri.tryParse(url);
  if (cur == null) return null;
  try {
    for (var i = 0; i < 8; i++) {
      final req = await client.getUrl(cur!);
      req.followRedirects = false;
      req.headers.set('User-Agent', _desktopUa);
      final res = await req.close().timeout(const Duration(seconds: 10));
      final loc = res.headers.value('location');
      await res.drain<void>();
      if (res.isRedirect && loc != null) {
        cur = cur.resolve(loc);
        // The first address that holds the place is enough (later hops may lose it:
        // a consent page, a «open in the app» page).
        if (RegExp(r'!3d-?\d|0x[0-9a-fA-F]{16}:0x').hasMatch(Uri.decodeFull(cur.toString()))) break;
      } else {
        break;
      }
    }
    return cur.toString();
  } catch (e) {
    debugPrint('expand failed: $e');
    return cur?.toString();
  } finally {
    client.close(force: true);
  }
}

/// A desktop browser: Google's short links answer it with a plain redirect
/// (a phone gets a page that tries to open the Maps app instead).
const _desktopUa =
    'Mozilla/5.0 (Windows NT 10.0; Win64; x64) AppleWebKit/537.36 (KHTML, like Gecko) Chrome/131.0.0.0 Safari/537.36';

/// Some links (a named place, «دبوس مثبت») lead to a page without coordinates
/// in its address; the page itself has them.
Future<LatLng?> _coordsInPage(String url) async {
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
  try {
    final req = await client.getUrl(Uri.parse(url));
    req.headers.set('User-Agent', _desktopUa);
    req.headers.set('Accept-Language', 'ar,en');
    final res = await req.close().timeout(const Duration(seconds: 10));
    final body = StringBuffer();
    await for (final part in res.transform(const Utf8Decoder(allowMalformed: true))) {
      body.write(part);
      if (body.length > 600000) break;
    }
    return coordsInHtml(body.toString());
  } catch (e) {
    debugPrint('page coords failed: $e');
    return null;
  } finally {
    client.close(force: true);
  }
}

/// The full address each short link led to (it often names the district).
final expandedLinks = <String, String>{};

/// Short links being looked up, so each is followed once.
final _resolving = <String, Future<LatLng?>>{};

/// Follows a short Maps link and hands back its coordinates.
Future<LatLng?> resolveShort(String raw) {
  final url = findUrl(raw).isEmpty ? raw.trim() : findUrl(raw);
  if (!isShortLink(url)) return Future.value();
  final known = _resolved[url];
  if (known != null) return Future.value(known);
  // Asked again while it is being looked up: the same answer (it used to say «none»).
  return _resolving[url] ??= () async {
    try {
      // Once more after a moment when the first try fails (the phone just woke, a slow network).
      for (var attempt = 0; attempt < 2; attempt++) {
        if (attempt > 0) await Future<void>.delayed(const Duration(seconds: 2));
        final full = await expandShortLink(url);
        if (full != null) expandedLinks[url] = full;
        final ll = parseLoc(full) ?? (full == null ? null : await _coordsInPage(full));
        if (ll != null) return _resolved[url] = ll;
      }
      return null;
    } finally {
      _resolving.remove(url);
    }
  }();
}

/// Short links already found.
final _resolved = <String, LatLng>{};

/// Text shared to the app from WhatsApp, Google Maps … (Android «مشاركة»).
class SharedIn {
  static const _ch = MethodChannel('mali/share');
  static final text = ValueNotifier<String?>(null);

  /// Statement PDFs shared to the app (copies in its cache, deleted once read).
  static final files = ValueNotifier<List<String>?>(null);

  static Future<void> init() async {
    _ch.setMethodCallHandler((c) async {
      if (c.method == 'shared' && c.arguments is String) text.value = c.arguments as String;
      if (c.method == 'files' && c.arguments is List) files.value = [for (final f in c.arguments as List) '$f'];
    });
    try {
      final first = await _ch.invokeMethod<String>('initial');
      if (first != null && first.isNotEmpty) text.value = first;
      final pdfs = await _ch.invokeMethod<List>('initialFiles');
      if (pdfs != null && pdfs.isNotEmpty) files.value = [for (final f in pdfs) '$f'];
    } catch (_) {}
  }
}

/// A drive: its minutes and kilometres.
typedef Drive = ({int minutes, double km});

/// Minutes of driving through [points] in order. With his Google key the time
/// counts today's traffic; otherwise (or if Google fails) it comes from OSRM
/// (OpenStreetMap routing, free, no key, no traffic). Null when unreachable.
Future<int?> driveMinutes(List<LatLng> points, {String googleKey = ''}) async =>
    (await driveInfo(points, googleKey: googleKey))?.minutes;

/// Minutes and kilometres of driving through [points] in order.
Future<Drive?> driveInfo(List<LatLng> points, {String googleKey = ''}) async {
  if (points.length < 2) return null;
  if (googleKey.isNotEmpty) {
    final g = await _google(points, googleKey);
    if (g != null) return g;
  }
  return _osrm(points);
}

Future<Drive?> _google(List<LatLng> points, String key) async {
  Map<String, dynamic> wp(LatLng p) => {
    'location': {
      'latLng': {'latitude': p.lat, 'longitude': p.lng},
    },
  };
  final body = jsonEncode({
    'origin': wp(points.first),
    'destination': wp(points.last),
    if (points.length > 2) 'intermediates': [for (final p in points.sublist(1, points.length - 1)) wp(p)],
    'travelMode': 'DRIVE',
    'routingPreference': 'TRAFFIC_AWARE',
  });
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
  try {
    final req = await client.postUrl(Uri.parse('https://routes.googleapis.com/directions/v2:computeRoutes'));
    req.headers
      ..contentType = ContentType.json
      ..set('X-Goog-Api-Key', key)
      ..set('X-Goog-FieldMask', 'routes.duration,routes.distanceMeters');
    req.add(utf8.encode(body));
    final res = await req.close().timeout(const Duration(seconds: 12));
    final text = await res.transform(utf8.decoder).join();
    if (res.statusCode != 200) {
      debugPrint('google route ${res.statusCode}: $text');
      return null;
    }
    final r = (jsonDecode(text)['routes'] as List?)?.firstOrNull as Map?;
    final secs = int.tryParse('${r?['duration']}'.replaceAll('s', ''));
    if (secs == null) return null;
    return (minutes: (secs / 60).ceil(), km: ((r?['distanceMeters'] as num?) ?? 0) / 1000);
  } catch (e) {
    debugPrint('google route failed: $e');
    return null;
  } finally {
    client.close(force: true);
  }
}

Future<Drive?> _osrm(List<LatLng> points) async {
  final path = points.map((p) => '${p.lng},${p.lat}').join(';');
  final client = HttpClient()..connectionTimeout = const Duration(seconds: 8);
  try {
    final req = await client.getUrl(Uri.parse('https://router.project-osrm.org/route/v1/driving/$path?overview=false'));
    final res = await req.close().timeout(const Duration(seconds: 12));
    final body = await res.transform(utf8.decoder).join();
    final r = (jsonDecode(body)['routes'] as List?)?.firstOrNull as Map?;
    final secs = r?['duration'];
    if (secs is! num) return null;
    return (minutes: (secs / 60).ceil(), km: ((r?['distance'] as num?) ?? 0) / 1000);
  } catch (e) {
    debugPrint('route time failed: $e');
    return null;
  } finally {
    client.close(force: true);
  }
}

/// Minutes rounded up to the next 5 (33 → 35).
int roundUp5(int minutes) => (minutes + 4) ~/ 5 * 5;
