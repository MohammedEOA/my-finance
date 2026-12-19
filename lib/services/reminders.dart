import 'dart:convert';

import 'package:flutter/foundation.dart' show ValueNotifier;
import 'package:flutter_local_notifications/flutter_local_notifications.dart';
import 'package:timezone/data/latest.dart' as tzdata;
import 'package:timezone/timezone.dart' as tz;

import '../data/models.dart';
import '../state/app_state.dart';
import '../state/month_close.dart';
import '../state/requests.dart';
import '../util/format.dart';
import '../i18n/tr.dart';

/// Local reminders for debt due dates: the day before and on the day, at 9 AM.
/// The whole set is rebuilt after every data change, so edits and payments
/// never leave a stale reminder behind.
class Reminders {
  final _plugin = FlutterLocalNotificationsPlugin();
  bool _ready = false;
  String _lastSignature = '';

  /// What a tapped notification is about ('shop', 'debt', 'bill', 'budget'),
  /// so the app opens the matching tab.
  static final tapped = ValueNotifier<String?>(null);

  static const _details = NotificationDetails(
    android: AndroidNotificationDetails(
      'debt_reminders',
      'تذكير المواعيد',
      channelDescription: 'تذكير بمواعيد الديون والأقساط والفواتير الدورية',
      importance: Importance.high,
      priority: Priority.high,
    ),
  );

  Future<void> init() async {
    tzdata.initializeTimeZones();
    tz.setLocalLocation(tz.getLocation('Asia/Riyadh'));
    await _plugin.initialize(
      settings: const InitializationSettings(android: AndroidInitializationSettings('@mipmap/ic_launcher')),
      onDidReceiveNotificationResponse: (r) => tapped.value = r.payload,
    );
    try {
      final launch = await _plugin.getNotificationAppLaunchDetails();
      if (launch?.didNotificationLaunchApp ?? false) tapped.value = launch!.notificationResponse?.payload;
    } catch (_) {}
    final android = _plugin.resolvePlatformSpecificImplementation<AndroidFlutterLocalNotificationsPlugin>();
    await android?.requestNotificationsPermission();
    // The channel the server's instant notices arrive on (family requests, apologies).
    await android?.createNotificationChannel(
      const AndroidNotificationChannel(
        'family',
        'طلبات العائلة',
        description: 'طلبات المشتريات من العائلة والاعتذار عنها',
        importance: Importance.high,
      ),
    );
    _ready = true;
  }

  void _collect(SpaceView s, List<({String key, DateTime when, String title, String body})> items) {
    for (final d in s.debts) {
      if (s.isClosed(d)) continue;
      final who = d.direction == DebtDirection.owedToMe
          ? 'تحصيل من ${d.person}'
          : (d.trust ? 'تسليم أمانة ${d.person}' : 'سداد لـ ${d.person}');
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
        final body = '$label: ${formatMoney(amount, mask: false)}';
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
  Future<void> showNow(String title, String body, {String? payload}) async {
    if (!_ready) return;
    await _plugin.show(id: _alertId++, title: tr(title), body: tr(body), notificationDetails: _alertDetails, payload: payload);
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

  Future<void> _reminderQueue = Future.value();

  Future<void> sync(AppState s) {
    final next = _reminderQueue.then((_) => _syncAlarms(s));
    _reminderQueue = next.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return next;
  }

  Future<void> _syncAlarms(AppState s) async {
    if (!_ready) return;
    final items = <({String key, DateTime when, String title, String body})>[];
    final now = tz.TZDateTime.now(tz.local);

    for (final space in s.spaces) {
      final v = s.viewOf(space.id);
      _collect(v, items);
    }

    final today = DateTime(now.year, now.month, now.day);
    // A bill already covered by its category's expenses needs no reminder.
    for (final r in s.allRecurring.where(
      (r) => r.active && r.confirm && !(r.fromCategory && s.billLeft(r) == 0) && !s.billWaitsSalary(r),
    )) {
      final name = r.note.isNotEmpty ? r.note : (s.category(r.categoryId)?.name ?? 'فاتورة');
      final body =
          '${formatMoney(r.fromCategory ? s.billLeft(r) : r.amount, mask: false)} · افتح التطبيق واضغط «تم» بعد السداد';
      final d = r.dueDate;
      if (d.isBefore(today)) {
        // Overdue and not postponed: remind every morning until handled.
        for (var k = 0; k < 3; k++) {
          items.add((
            key: '${r.id}-late-$k',
            when: DateTime(today.year, today.month, today.day + k, 9),
            title: 'متأخر: $name',
            body: body,
          ));
        }
      } else {
        items.add((
          key: '${r.id}-$d-before',
          when: DateTime(d.year, d.month, d.day - 1, 9),
          title: 'غداً موعد $name',
          body: body,
        ));
        items.add((
          key: '${r.id}-$d-day',
          when: DateTime(d.year, d.month, d.day, 9),
          title: 'اليوم موعد $name',
          body: body,
        ));
      }
    }

    // Family requests waiting too long (or everything needed): at the hour he chose, each day (next 3 days).
    final reqSpace = <String, String>{}; // reminder → the family space a tap opens
    final hour = s.requestRemindHour;
    if (hour != null) {
      final spaces = {for (final sp in s.listSpaces) sp.id: sp.name};
      for (var k = 0; k < 3; k++) {
        final when = DateTime(today.year, today.month, today.day + k, hour);
        final all = s.remindAllNeeds;
        final late = all ? s.familyNeeds : s.allRequests.where((i) => s.isLate(i, when)).toList();
        if (late.isEmpty) continue;
        final names = [for (final i in late) spaces.length > 1 ? '${i.name} (${spaces[i.spaceId] ?? ''})' : i.name];
        reqSpace['req-$k'] = late.first.spaceId;
        items.add((
          key: 'req-$k',
          when: when,
          title: all ? 'قائمة مشتريات العائلة (${late.length})' : 'طلبات عائلية متأخرة (${late.length})',
          body: names.take(6).join('، ') + (names.length > 6 ? ' و${names.length - 6} غيرها' : ''),
        ));
      }
    }

    // On the 1st, at 9 AM: the finished month to reconcile and close, per account.
    final first = today.day == 1 && now.hour < 9 ? today : DateTime(today.year, today.month + 1);
    final toClose = s.monthsToClose(now: first);
    if (toClose.isNotEmpty) {
      final names = [for (final (a, m) in toClose) '${a.name} (${formatMonth(m)})'];
      items.add((
        key: 'close-${first.year}-${first.month}',
        when: DateTime(first.year, first.month, 1, 9),
        title: 'طابق الشهر المنتهي وأقفله',
        body: names.take(4).join('، ') + (names.length > 4 ? ' و${names.length - 4} غيرها' : ''),
      ));
    }

    final upcoming = items.where((i) => i.when.isAfter(now)).toList()..sort((a, b) => a.when.compareTo(b.when));
    // Android limits pending alarms per app; the nearest 50 are plenty.
    final chosen = upcoming.take(50).toList();
     final billIds = {for (final r in s.allRecurring) r.id};
    String payloadOf(String key) => key.startsWith('close-')
        ? 'reconcile'
        : key.startsWith('req-')
        ? 'shop:${reqSpace[key] ?? ''}'
        : (billIds.any((id) => key.startsWith('$id-')) ? 'bill' : 'debt');
    final signature = jsonEncode([
      for (final i in chosen) [i.key, i.when.toIso8601String(), i.title, i.body, payloadOf(i.key)],
    ]);
    if (signature == _lastSignature) return;
    _lastSignature = '';
    for (var n = 0; n < 50; n++) {
      await _plugin.cancel(id: n);
    }
    await s.setPlannedNotifs([for (final i in chosen) NotifEntry(i.title, i.body, i.when, payloadOf(i.key))]);
    for (var n = 0; n < chosen.length; n++) {
      final i = chosen[n];
      await _plugin.zonedSchedule(
        payload: payloadOf(i.key),
        id: n,
        title: tr(i.title),
        body: tr(i.body),
        scheduledDate: tz.TZDateTime(tz.local, i.when.year, i.when.month, i.when.day, i.when.hour, i.when.minute),
        notificationDetails: _details,
        androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
      );
    }
    _lastSignature = signature;
  }

  static const _tripDetails = NotificationDetails(
    android: AndroidNotificationDetails(
      'trip_alerts',
      'تنبيهات المشاوير',
      channelDescription: 'وقت التحرك للمرور على المختص',
      importance: Importance.max,
      priority: Priority.high,
      category: AndroidNotificationCategory.alarm,
    ),
  );

  final _tripAlarms = <int, ({DateTime when, String title, String body})>{};
  Future<void> _tripQueue = Future.value();
  bool _tripAlarmsLoaded = false;

  Future<void> scheduleTrip(List<({DateTime when, String title, String body})> items) {
    final next = _tripQueue.then((_) => _applyTripAlarms(items));
    _tripQueue = next.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return next;
  }

  Future<void> _applyTripAlarms(List<({DateTime when, String title, String body})> items) async {
    if (!_ready) return;
    final desired = items.take(20).toList();
    if (!_tripAlarmsLoaded) {
      for (var n = 300; n < 320; n++) {
        await _plugin.cancel(id: n);
      }
      _tripAlarmsLoaded = true;
    }
    for (final slot in _tripAlarms.keys.where((slot) => slot >= desired.length).toList()) {
      await _plugin.cancel(id: 300 + slot);
      _tripAlarms.remove(slot);
    }
    for (var k = 0; k < desired.length; k++) {
      final i = desired[k];
      if (_tripAlarms[k] == i) continue;
      final when = tz.TZDateTime.from(i.when, tz.local);
      try {
        await _plugin.zonedSchedule(
          id: 300 + k,
          title: tr(i.title),
          body: tr(i.body),
          payload: 'trip',
          scheduledDate: when,
          notificationDetails: _tripDetails,
          androidScheduleMode: AndroidScheduleMode.exactAllowWhileIdle,
        );
      } catch (_) {
        // No exact alarms allowed: a few minutes late is better than nothing.
        await _plugin.zonedSchedule(
          id: 300 + k,
          title: tr(i.title),
          body: tr(i.body),
          payload: 'trip',
          scheduledDate: when,
          notificationDetails: _tripDetails,
          androidScheduleMode: AndroidScheduleMode.inexactAllowWhileIdle,
        );
      }
      _tripAlarms[k] = i;
    }
  }
}
