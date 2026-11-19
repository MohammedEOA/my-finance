import 'dart:convert';

import '../data/purchases.dart';
import 'app_state.dart';

/// When each family request was first seen on this phone (id → time).
/// Kept in local meta; the shared list has no request time of its own.
final _since = <String, DateTime>{};

/// Family purchase requests across every family space, and the reminder for
/// the ones that waited too long.
extension FamilyRequests on AppState {
  /// Everything someone else in the family asked for, in every family space.
  List<ShopItem> get allRequests =>
      allShopItems.where((i) => i.needed && i.requestedBy.isNotEmpty && i.requestedBy != me).toList();

  /// Everything needed in the family lists, the owner's own items included.
  List<ShopItem> get familyNeeds {
    final family = {for (final sp in listSpaces) sp.id};
    return allShopItems.where((i) => i.needed && !isBrandLine(i.id) && family.contains(i.spaceId)).toList();
  }

  DateTime? requestedSince(String id) => _since[id];

  /// Hours after which a request counts as late (set by hand).
  int get lateAfterHours => int.tryParse(prefs['req_late_hours'] ?? '') ?? 24;

  /// The hour of the daily reminder about late requests; null when off.
  int? get requestRemindHour => int.tryParse(prefs['req_remind_at'] ?? '');

  /// The daily reminder covers everything on the family lists, not only late requests.
  bool get remindAllNeeds => prefs['req_remind_all'] == '1';

  Future<void> setRequestReminder({int? hour, required int lateHours, bool all = false}) async {
    await setPref('req_remind_all', all ? '1' : null);
    await setPref('req_late_hours', '$lateHours');
    await setPref('req_remind_at', hour == null ? '' : '$hour');
  }

  bool isLate(ShopItem i, [DateTime? at]) {
    final since = _since[i.id];
    return since != null && !since.add(Duration(hours: lateAfterHours)).isAfter(at ?? DateTime.now());
  }

  /// Records when new requests appeared and forgets the ones bought or removed.
  Future<void> trackRequestTimes() async {
    final raw = await db.getMeta('req_first');
    final stored = <String, DateTime>{};
    if (raw != null) {
      try {
        (jsonDecode(raw) as Map<String, dynamic>).forEach((k, v) {
          final t = DateTime.tryParse('$v');
          if (t != null) stored[k] = t;
        });
      } catch (_) {}
    }
    final now = DateTime.now();
    final current = {
      for (final i in {...allRequests, ...familyNeeds}) i.id: stored[i.id] ?? now,
    };
    _since
      ..clear()
      ..addAll(current);
    await db.setMeta('req_first', jsonEncode(current.map((k, v) => MapEntry(k, v.toIso8601String()))));
  }
}

/// One notification the app showed (or planned and its time has passed).
class NotifEntry {
  final String title;
  final String body;
  final DateTime at;
  final String kind; // shop, debt, bill, budget, sms, update...
  const NotifEntry(this.title, this.body, this.at, this.kind);

  Map<String, Object> toJson() => {'t': title, 'b': body, 'at': at.toIso8601String(), 'k': kind};
  static NotifEntry? fromJson(Object? o) {
    if (o is! Map) return null;
    final at = DateTime.tryParse('${o['at']}');
    if (at == null) return null;
    return NotifEntry('${o['t']}', '${o['b']}', at, '${o['k'] ?? ''}');
  }
}

/// A log of the notifications of this phone, newest first («سجل الإشعارات»).
extension NotifLog on AppState {
  static const _max = 150;

  Future<List<NotifEntry>> _read(String key) async {
    final raw = await db.getMeta(key);
    if (raw == null) return [];
    try {
      return [for (final o in jsonDecode(raw) as List) ?NotifEntry.fromJson(o)];
    } catch (_) {
      return [];
    }
  }

  Future<void> _write(String key, List<NotifEntry> list) =>
      db.setMeta(key, jsonEncode([for (final e in list.take(_max)) e.toJson()]));

  /// A notification shown now.
  Future<void> logNotif(String title, String body, String? kind) async {
    final list = await _read('notif_log');
    list.insert(0, NotifEntry(title, body, DateTime.now(), kind ?? ''));
    await _write('notif_log', list);
  }

  /// The reminders just scheduled. Those of the previous set whose time has
  /// passed were delivered, so they move to the log first.
  Future<void> setPlannedNotifs(List<NotifEntry> planned) async {
    final now = DateTime.now();
    final old = await _read('notif_planned');
    final fired = old.where((e) => !e.at.isAfter(now)).toList();
    if (fired.isNotEmpty) {
      final list = [...fired, ...await _read('notif_log')]..sort((a, b) => b.at.compareTo(a.at));
      await _write('notif_log', list);
    }
    await _write('notif_planned', planned);
  }

  /// Everything delivered so far, newest first, and what is coming next.
  Future<({List<NotifEntry> past, List<NotifEntry> next})> notifHistory() async {
    final now = DateTime.now();
    final planned = await _read('notif_planned');
    final past = [...await _read('notif_log'), ...planned.where((e) => !e.at.isAfter(now))]
      ..sort((a, b) => b.at.compareTo(a.at));
    final next = planned.where((e) => e.at.isAfter(now)).toList()..sort((a, b) => a.at.compareTo(b.at));
    return (past: past, next: next);
  }
}
