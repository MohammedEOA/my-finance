import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../data/models.dart';
import '../state/app_state.dart';
import '../util/format.dart';

/// Local reminders for debt due dates: the day before and on the day, at 9 AM.
/// The whole set is rebuilt after every data change, so edits and payments
/// never leave a stale reminder behind.
class Reminders {
  final _plugin = FlutterLocalNotificationsPlugin();
  bool _ready = false;
  String _lastSignature = '';

  static const _details = NotificationDetails(
    android: AndroidNotificationDetails(
      'debt_reminders',
      'تذكير الديون',
      channelDescription: 'تذكير قبل موعد سداد الديون والأقساط',
      importance: Importance.high,
      priority: Priority.high,
    ),
  );

  Future<void> init() async {
    tzdata.initializeTimeZones();
    tz.setLocalLocation(tz.getLocation('Asia/Riyadh'));
    await _plugin.initialize(
      settings: const InitializationSettings(android: AndroidInitializationSettings('@mipmap/ic_launcher')),
    );
    await _plugin
        .resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>()
        ?.requestNotificationsPermission();
    _ready = true;
  }

  void _collect(SpaceView s, List<({String key, DateTime when, String title, String body})> items) {
    for (final d in s.debts) {
      if (s.isClosed(d)) continue;
      final who = d.direction == DebtDirection.owedToMe ? 'تحصيل من ${d.person}' : 'سداد لـ ${d.person}';
      final dues = <(DateTime, int, String)>[];
      if (d.mode == DebtMode.scheduled) {
        final cov = s.installmentCoverage(d);
        for (final i in s.scheduleOf(d)) {
          final left = i.amount - (cov[i.id] ?? 0);
          if (left > 0) dues.add((i.dueDate, left, 'القسط ${i.seq}'));
        }
      } else if (d.dueDate != null) {
        dues.add((d.dueDate!, s.remainingOf(d), 'الدين'));
      }
      for (final (date, amount, label) in dues) {
        final body = '$label: ${formatMoney(amount)}';
        items.add((
          key: '${d.id}-$date-before',
          when: DateTime(date.year, date.month, date.day - 1, 9),
          title: 'غداً موعد $who',
          body: body,
        ));
        items.add((
          key: '${d.id}-$date-day',
          when: DateTime(date.year, date.month, date.day, 9),
          title: 'اليوم موعد $who',
          body: body,
        ));
      }
    }
  }

  int _alertId = 1000;

  /// Immediate notification (budget warnings).
  Future<void> showNow(String title, String body) async {
    if (!_ready) return;
    await _plugin.show(id: _alertId++, title: title, body: body, notificationDetails: _alertDetails);
  }

  static const _alertDetails = NotificationDetails(
    android: AndroidNotificationDetails(
      'budget_alerts',
      'تنبيهات الميزانية',
      channelDescription: 'تنبيه عند الاقتراب من حد الميزانية أو تجاوزه',
      importance: Importance.high,
      priority: Priority.high,
    ),
  );

  Future<void> sync(AppState s) async {
    if (!_ready) return;
    final items = <({String key, DateTime when, String title, String body})>[];
    final now = tz.TZDateTime.now(tz.local);

    for (final space in s.spaces) {
      final v = s.viewOf(space.id);
      _collect(v, items);
    }

    final upcoming = items.where((i) => i.when.isAfter(now)).toList()..sort((a, b) => a.when.compareTo(b.when));
    // Android limits pending alarms per app; the nearest 50 are plenty.
    final chosen = upcoming.take(50).toList();
    final signature = chosen.map((i) => '${i.key}|${i.body}').join(';');
    if (signature == _lastSignature) return;
    _lastSignature = signature;

    for (var n = 0; n < 50; n++) {
      await _plugin.cancel(id: n);
    }
    for (var n = 0; n < chosen.length; n++) {
      final i = chosen[n];
      await _plugin.zonedSchedule(
        id: n,
        title: i.title,
        body: i.body,
        scheduledDate: tz.TZDateTime(tz.local, i.when.year, i.when.month, i.when.day, i.when.hour),
        notificationDetails: _details,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      );
    }
  }
}
