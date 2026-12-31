import 'dart:convert';

import '../data/models.dart';
import 'app_state.dart';
import 'freelance.dart';

/// How far back a trend chart looks.
enum TrendPeriod { month, year, all }

/// Calculations behind the reports screen.
extension Reports on AppState {
  /// Payments made on debts I owe, each with what of it paid my own debt.
  /// Left out: money that only passed through (a second party paid in the same
  /// operation), and the freelance money handed to the weekly party (theirs).
  List<(Txn, int)> debtRepayments(Iterable<Txn> list) {
    final shares = freelanceShares();
    return [
      for (final t in list)
        if (t.kind == TxnKind.debtOut &&
            debt(t.debtId)?.direction == DebtDirection.iOwe &&
            debt(t.debtId)?.trust != true &&
            !t.id.contains('-fl2-') &&
            !t.id.contains('-flr') &&
            !t.id.contains('-in2-') &&
            t.amount > (shares[t.id] ?? 0))
          (t, t.amount - (shares[t.id] ?? 0)),
    ];
  }

  /// The total of [debtRepayments].
  int debtRepaid(Iterable<Txn> list) => debtRepayments(list).fold(0, (a, x) => a + x.$2);

  /// Repayments grouped by person, largest first.
  List<MapEntry<String, int>> repaymentsByPerson(Iterable<Txn> list) {
    final m = <String, int>{};
    for (final (t, amount) in debtRepayments(list)) {
      final who = debt(t.debtId)?.person ?? 'دين';
      m[who] = (m[who] ?? 0) + amount;
    }
    return m.entries.toList()..sort((a, b) => b.value.compareTo(a.value));
  }

  /// Money in all accounts at the end of [day].
  int balanceAt(DateTime day) {
    final end = DateTime(day.year, day.month, day.day + 1);
    var total = accounts.fold(0, (a, x) => a + x.openingBalance);
    final ids = {for (final a in accounts) a.id};
    for (final t in txns) {
      if (!t.date.isBefore(end)) continue;
      final from = ids.contains(t.accountId), to = ids.contains(t.toAccountId);
      switch (t.kind) {
        case TxnKind.income || TxnKind.debtIn:
          if (from) total += t.amount;
        case TxnKind.expense || TxnKind.debtOut:
          if (from) total -= t.amount;
        case TxnKind.transfer:
          if (from) total -= t.amount;
          if (to) total += t.amount;
      }
    }
    return total;
  }

  /// What was still owed at the end of [day]: (by me, to me).
  (int, int) debtsAt(DateTime day) {
    final end = DateTime(day.year, day.month, day.day + 1);
    var mine = 0, theirs = 0;
    for (final d in debts) {
      if (!d.startDate.isBefore(end)) continue;
      final adds = txns.where((t) => t.debtId == d.id && t.kind == d.openingKind && t.id.startsWith('add-'));
      final base = d.amount - adds.fold<int>(0, (a, t) => a + t.amount);
      final added = adds.where((t) => t.date.isBefore(end)).fold<int>(0, (a, t) => a + t.amount);
      final paid = txns
          .where((t) => t.debtId == d.id && t.kind == d.paymentKind && t.date.isBefore(end))
          .fold(0, (a, t) => a + t.amount);
      final left = base + added - paid;
      if (left <= 0) continue;
      if (d.direction == DebtDirection.iOwe) {
        mine += left;
      } else {
        theirs += left;
      }
    }
    return (mine, theirs);
  }

  /// The dates a trend chart shows: each day of this month, the end of each
  /// of the last 12 months, or the end of every month since the first record.
  /// The points of a trend: the days of [month] (the one open in the reports,
  /// up to today), the 12 months ending with it, or every month until now.
  List<DateTime> trendDates(TrendPeriod p, {DateTime? month}) {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final open = month == null || month.isAfter(today)
        ? DateTime(now.year, now.month)
        : DateTime(month.year, month.month);
    final lastDay = DateTime(open.year, open.month + 1, 0);
    final days = lastDay.isAfter(today) ? today.day : lastDay.day;
    DateTime monthEnd(DateTime m) {
      final e = DateTime(m.year, m.month + 1, 0);
      return e.isAfter(today) ? today : e;
    }

    switch (p) {
      case TrendPeriod.month:
        return [for (var d = 1; d <= days; d++) DateTime(open.year, open.month, d)];
      case TrendPeriod.year:
        return [for (var i = 11; i >= 0; i--) monthEnd(DateTime(open.year, open.month - i))];
      case TrendPeriod.all:
        var first = DateTime(now.year, now.month);
        for (final t in txns) {
          if (t.date.isBefore(first)) first = DateTime(t.date.year, t.date.month);
        }
        for (final d in debts) {
          if (d.startDate.isBefore(first)) first = DateTime(d.startDate.year, d.startDate.month);
        }
        return [for (var m = first; !m.isAfter(today); m = DateTime(m.year, m.month + 1)) monthEnd(m)];
    }
  }

  String get _outlookKey => 'outlook_hist_$currentSpaceId';

  /// Saved daily values of «يتبقى معك بعد سدادها» (day → amount).
  Future<Map<String, int>> outlookHistory() async {
    try {
      final raw = await db.getMeta(_outlookKey);
      if (raw == null) return {};
      return (jsonDecode(raw) as Map).map((k, v) => MapEntry(k as String, (v as num).toInt()));
    } catch (_) {
      return {};
    }
  }

  /// Keeps today's value of «يتبقى معك بعد سدادها» for the trend chart.
  Future<void> recordOutlook() async {
    final h = await outlookHistory();
    final today = dayString(DateTime.now());
    final v = monthOutlook().balanceAfter;
    if (h[today] == v) return;
    h[today] = v;
    if (h.length > 1200) {
      final keys = h.keys.toList()..sort();
      for (final k in keys.take(h.length - 1200)) {
        h.remove(k);
      }
    }
    await db.setMeta(_outlookKey, jsonEncode(h));
  }

  /// «يتبقى معك» on each date: the saved value, or, before the app started
  /// saving it, the balance at that time (what was left once that month's
  /// payments were made).
  List<int> outlookSeries(List<DateTime> dates, Map<String, int> saved) {
    final keys = saved.keys.toList()..sort();
    return [
      for (final d in dates)
        saved[dayString(d)] ??
            (keys.isNotEmpty && dayString(d).compareTo(keys.first) > 0
                ? saved[keys.lastWhere((k) => k.compareTo(dayString(d)) <= 0)]!
                : balanceAt(d)),
    ];
  }

  /// The biggest expenses in [list].
  List<Txn> biggestExpenses(Iterable<Txn> list, [int n = 5]) =>
      (list.where((t) => t.kind == TxnKind.expense && !isAdjustment(t)).toList()
            ..sort((a, b) => b.amount.compareTo(a.amount)))
          .take(n)
          .toList();
}
