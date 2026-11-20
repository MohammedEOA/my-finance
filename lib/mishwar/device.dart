import 'dart:async';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:flutter/services.dart';
import 'package:geolocator/geolocator.dart';
import 'package:share_plus/share_plus.dart';
import 'package:url_launcher/url_launcher.dart';

import 'geo.dart';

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
      req.headers.set(
        'User-Agent',
        'Mozilla/5.0 (Linux; Android 14) AppleWebKit/537.36 Chrome/120 Mobile Safari/537.36',
      );
      final res = await req.close().timeout(const Duration(seconds: 10));
      final loc = res.headers.value('location');
      await res.drain<void>();
      if (res.isRedirect && loc != null) {
        cur = cur.resolve(loc);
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

/// Short links being looked up, so each is followed once.
final _resolving = <String>{};

/// Follows a short Maps link and hands back its coordinates.
Future<LatLng?> resolveShort(String raw) async {
  final url = findUrl(raw).isEmpty ? raw.trim() : findUrl(raw);
  if (!isShortLink(url) || _resolving.contains(url)) return null;
  _resolving.add(url);
  try {
    return parseLoc(await expandShortLink(url));
  } finally {
    _resolving.remove(url);
  }
}

/// Text shared to the app from WhatsApp, Google Maps … (Android «مشاركة»).
class SharedIn {
  static const _ch = MethodChannel('mali/share');
  static final text = ValueNotifier<String?>(null);

  static Future<void> init() async {
    _ch.setMethodCallHandler((c) async {
      if (c.method == 'shared' && c.arguments is String) text.value = c.arguments as String;
    });
    try {
      final first = await _ch.invokeMethod<String>('initial');
      if (first != null && first.isNotEmpty) text.value = first;
    } catch (_) {}
  }
}
