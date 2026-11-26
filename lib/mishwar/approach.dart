import 'dart:async';
import 'dart:io';

import 'package:flutter/widgets.dart';
import 'package:geolocator/geolocator.dart';

import '../util/error_log.dart';
import 'device.dart';
import 'geo.dart';
import 'messages.dart';
import 'parser.dart' show normPhone;
import 'store.dart';

/// «اقتربت»: follows where I am while a trip has specialists to pick up, and
/// a couple of minutes before each one opens WhatsApp with the message ready.
/// Android does not let an app open another from the background, so then a
/// notification does it with one tap.
class ApproachWatch {
  static StreamSubscription<Position>? _sub;

  /// Wakes [sync] when the next trip's time to set off comes.
  static Timer? _wake;

  /// Shows a notification (title, body, payload «wa:<link>»).
  static void Function(String title, String body, String payload)? notify;

  /// Starts or stops following, as the open trips need it.
  static void sync(MishwarStore s) {
    if (!Platform.isAndroid) return;
    final need = s.approachDue.isNotEmpty;
    _wake?.cancel();
    _wake = null;
    final next = s.approachNextStart;
    if (next != null) _wake = Timer(next.difference(DateTime.now()) + const Duration(seconds: 1), () => sync(s));
    if (need && _sub == null) {
      unawaited(_start(s));
    } else if (!need && _sub != null) {
      stop();
    }
  }

  static void stop() {
    _sub?.cancel();
    _sub = null;
  }

  static Future<void> _start(MishwarStore s) async {
    try {
      if (!await Geolocator.isLocationServiceEnabled()) return;
      final p = await Geolocator.checkPermission();
      if (p == LocationPermission.denied || p == LocationPermission.deniedForever) return;
      if (_sub != null) return;
      _sub = Geolocator.getPositionStream(
        locationSettings: AndroidSettings(
          accuracy: LocationAccuracy.high,
          distanceFilter: 30,
          intervalDuration: const Duration(seconds: 5),
          foregroundNotificationConfig: const ForegroundNotificationConfig(
            notificationTitle: 'مشوار جارٍ',
            notificationText: 'أتابع موقعك لأنبّه المختص قبل وصولك',
            notificationChannelName: 'المشاوير',
            enableWakeLock: true,
            setOngoing: true,
          ),
        ),
      ).listen((pos) => _at(s, pos), onError: (Object e) => logError('approach', e));
    } catch (e, st) {
      logError('approach.start', e, st);
      stop();
    }
  }

  static void _at(MishwarStore s, Position pos) {
    final hit = s.closeTo(LatLng(pos.latitude, pos.longitude), speedKmh: pos.speed < 0 ? 0 : pos.speed * 3.6);
    if (hit == null) return;
    final (_, sp) = hit;
    sp.nearSent = true;
    s.save(now: true);
    final url = whatsappUrl(normPhone(s.specialist(sp.sid)?.phone ?? ''), s.approachMsg(sp));
    final front = WidgetsBinding.instance.lifecycleState == AppLifecycleState.resumed;
    if (front) {
      unawaited(openLink(url));
    } else {
      notify?.call('اقتربت من ${sp.name}', 'اضغط لفتح واتساب والرسالة جاهزة', 'wa:$url');
    }
    sync(s);
  }
}
