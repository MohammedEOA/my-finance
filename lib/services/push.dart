import 'dart:async';

import 'package:firebase_core/firebase_core.dart';
import 'package:firebase_messaging/firebase_messaging.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config.dart';
import '../state/app_state.dart';
import '../util/error_log.dart';
import 'reminders.dart';

/// Instant notifications sent by the server when a family member asks for
/// something or apologises for not buying it, like a chat app: the phone is
/// woken by Google's push service, so nothing runs in the background here.
class Push {
  static String? _token;

  /// Starts push when it is set up; does nothing otherwise.
  static Future<void> init(AppState state, Reminders reminders) async {
    if (!pushConfigured) return;
    try {
      await Firebase.initializeApp(
        options: const FirebaseOptions(
          apiKey: fcmApiKey,
          appId: fcmAppId,
          messagingSenderId: fcmSenderId,
          projectId: fcmProjectId,
        ),
      );
      final fm = FirebaseMessaging.instance;
      // While the app is open Android does not show the push: show it ourselves
      // (the notification log gets it from the next sync).
      FirebaseMessaging.onMessage.listen((m) {
        final n = m.notification;
        if (n != null) reminders.showNow(n.title ?? '', n.body ?? '', payload: m.data['payload'] as String?);
      });
      // A tapped push opens the space it is about.
      FirebaseMessaging.onMessageOpenedApp.listen((m) => Reminders.tapped.value = m.data['payload'] as String?);
      final first = await fm.getInitialMessage();
      if (first != null) Reminders.tapped.value = first.data['payload'] as String?;
      // The classic token, which the server's FCM v1 send accepts as is.
      // ignore: deprecated_member_use
      fm.onTokenRefresh.listen((t) {
        _token = t;
        unawaited(register(state));
      });
      // ignore: deprecated_member_use
      _token = await fm.getToken();
      await register(state);
    } catch (e, st) {
      logError('push.init', e, st);
    }
  }

  /// Tells the server where to reach this phone (after sign-in too). Until it
  /// succeeds the app keeps its own alerts, so nothing is missed.
  static Future<void> register(AppState state) async {
    final t = _token;
    if (t == null) return;
    try {
      final c = Supabase.instance.client;
      if (c.auth.currentUser == null) return;
      await c.rpc('save_push_token', params: {'p_token': t});
      state.pushActive = true;
    } catch (e, st) {
      state.pushActive = false;
      logError('push.register', e, st);
    }
  }

  /// Before signing out: stop sending this account's notices to this phone.
  static Future<void> unregister(AppState state) async {
    final t = _token;
    state.pushActive = false;
    if (t == null) return;
    try {
      await Supabase.instance.client.rpc('drop_push_token', params: {'p_token': t});
    } catch (e, st) {
      logError('push.unregister', e, st);
    }
  }
}
