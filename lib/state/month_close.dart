import '../data/models.dart';
import 'app_state.dart';
import 'insights.dart';

/// A finished month of an account, reconciled with the bank and closed: its
/// operations can no longer be added, changed or deleted until it is opened
/// again from the settings. Kept in prefs `close_<account>` = 'YYYY-MM', the
/// last month closed (the months before it are closed too).
extension MonthClose on AppState {
  static String _key(String accountId) => 'close_$accountId';

  /// The last closed month of [accountId] (its first day), if any.
  DateTime? closedThrough(String? accountId) {
    if (accountId == null) return null;
    final v = prefs[_key(accountId)];
    if (v == null) return null;
    final p = v.split('-');
    if (p.length != 2) return null;
    final y = int.tryParse(p[0]), m = int.tryParse(p[1]);
    return y == null || m == null ? null : DateTime(y, m);
  }

  /// Whether [date] falls in a closed month of [accountId].
  bool isClosedOn(String? accountId, DateTime date) {
    final c = closedThrough(accountId);
    return c != null && DateTime(date.year, date.month).compareTo(c) <= 0;
  }

  /// The closed account an operation dated [date] would touch, if any.
  Account? closedAccountFor(Iterable<String?> accountIds, DateTime date) {
    for (final id in accountIds) {
      if (isClosedOn(id, date)) return account(id);
    }
    return null;
  }

  /// The account that keeps [t] closed, if any.
  Account? lockOf(Txn t) => closedAccountFor([t.accountId, t.toAccountId], t.date);

  /// The first day open for [accountId] (the day after its closed months).
  DateTime firstOpenDay(String accountId) {
    final c = closedThrough(accountId);
    return c == null ? DateTime(2000) : DateTime(c.year, c.month + 1);
  }

  /// The month to reconcile and close next: the one after the last closed, or
  /// the account's first month with operations, once it has ended.
  DateTime? nextToClose(String accountId, {DateTime? now}) {
    final n = now ?? DateTime.now();
    final thisMonth = DateTime(n.year, n.month);
    final c = closedThrough(accountId);
    DateTime? m;
    if (c != null) {
      m = DateTime(c.year, c.month + 1);
    } else {
      for (final t in txns) {
        if (t.accountId != accountId && t.toAccountId != accountId) continue;
        final tm = DateTime(t.date.year, t.date.month);
        if (m == null || tm.isBefore(m)) m = tm;
      }
    }
    return m == null || !m.isBefore(thisMonth) ? null : m;
  }

  /// Accounts with a finished month still to close (for the reminder on the 1st).
  List<(Account, DateTime)> monthsToClose({DateTime? now}) => [
    for (final a in activeAccounts)
      if (a.type != AccountType.cash)
        if (nextToClose(a.id, now: now) case final m?) (a, m),
  ];

  /// Closes [month] (and every month before it) of [accountId]. Its ticks in
  /// the reconcile screen are no longer needed: the month is archived.
  Future<void> closeMonth(String accountId, DateTime month) async {
    await setPref(_key(accountId), FinanceQueries.monthKey(month));
    final end = DateTime(month.year, month.month + 1);
    final old = {
      for (final t in txns)
        if ((t.accountId == accountId || t.toAccountId == accountId) && t.date.isBefore(end)) t.id,
    };
    for (final k in ['checked', 'unauto']) {
      final key = 'recon_${accountId}_$k';
      final ids = (prefs[key] ?? '').split(',').where((e) => e.isNotEmpty && !old.contains(e)).toList();
      await setPref(key, ids.isEmpty ? null : ids.join(','));
    }
  }

  /// When [accountId] was last confirmed as matching by [matchAll], and its
  /// balance then.
  ({DateTime at, int balance})? matchedAt(String accountId) {
    final p = (prefs['recon_${accountId}_ok'] ?? '').split('|');
    final at = DateTime.tryParse(p.first);
    final bal = p.length == 2 ? int.tryParse(p[1]) : null;
    return at == null || bal == null ? null : (at: at, balance: bal);
  }

  /// «كل الحسابات مطابقة حتى الآن»: for each of [accountIds] closes every
  /// finished month, ticks this month's operations up to now and drops the
  /// balance typed earlier. Returns what puts it all back.
  Future<Future<void> Function()> matchAll(Iterable<String> accountIds, {DateTime? now}) async {
    final n = now ?? DateTime.now();
    final ids = accountIds.toList();
    final before = {
      for (final id in ids) ...{
        _key(id): prefs[_key(id)],
        for (final k in ['checked', 'unauto', 'bank', 'date', 'ok']) 'recon_${id}_$k': prefs['recon_${id}_$k'],
      },
    };
    for (final id in ids) {
      if (nextToClose(id, now: n) != null) await closeMonth(id, DateTime(n.year, n.month - 1));
      final open = firstOpenDay(id);
      final ticks = [
        for (final t in txns)
          if ((t.accountId == id || t.toAccountId == id) && !t.date.isBefore(open) && !t.date.isAfter(n)) t.id,
      ];
      await setPref('recon_${id}_checked', ticks.isEmpty ? null : ticks.join(','));
      for (final k in ['unauto', 'bank', 'date']) {
        await setPref('recon_${id}_$k', null);
      }
      await setPref('recon_${id}_ok', '${n.toIso8601String()}|${accountBalanceAt(id, n)}');
    }
    return () async {
      for (final e in before.entries) {
        await setPref(e.key, e.value);
      }
    };
  }

  /// Opens the last closed month of [accountId] again (one month at a time).
  Future<void> reopenMonth(String accountId) async {
    final c = closedThrough(accountId);
    if (c == null) return;
    final before = DateTime(c.year, c.month - 1);
    final first = txns
        .where((t) => t.accountId == accountId || t.toAccountId == accountId)
        .map((t) => DateTime(t.date.year, t.date.month))
        .fold<DateTime?>(null, (a, b) => a == null || b.isBefore(a) ? b : a);
    await setPref(_key(accountId), first == null || before.isBefore(first) ? null : FinanceQueries.monthKey(before));
  }

  /// Every closed month of [accountId], newest first.
  List<DateTime> closedMonths(String accountId) {
    final c = closedThrough(accountId);
    if (c == null) return const [];
    final first = txns
        .where((t) => t.accountId == accountId || t.toAccountId == accountId)
        .map((t) => DateTime(t.date.year, t.date.month))
        .fold<DateTime?>(null, (a, b) => a == null || b.isBefore(a) ? b : a);
    final out = <DateTime>[];
    for (var m = c; first != null && !m.isBefore(first) && out.length < 600; m = DateTime(m.year, m.month - 1)) {
      out.add(m);
    }
    return out;
  }
}
