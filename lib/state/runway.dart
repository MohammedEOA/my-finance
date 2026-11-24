import '../data/models.dart';
import 'app_state.dart';
import 'forecast.dart';
import 'freelance.dart';

/// A payment (or income) with a known day before the next salary.
class RunwayItem {
  final DateTime day;
  final String name;

  /// Halalas: below zero goes out, above zero comes in.
  final int amount;

  /// `bill`, `debt` or `income`.
  final String kind;

  /// Was due before today and is still unpaid (counted today).
  final bool late;
  const RunwayItem(this.day, this.name, this.amount, this.kind, {this.late = false});
}

/// «هل يكفيني الرصيد حتى الراتب؟»: the balance now, the payments with a known
/// day until the next income, and the usual spending (an estimate) kept apart.
class Runway {
  /// The next income's day (null: no recurring income, up to the month's end).
  final DateTime? until;
  final String untilName;
  final int incomeAmount;
  final DateTime today;
  final int start;

  /// Known-day items before [until], by day.
  final List<RunwayItem> items;

  /// The usual spending (categories, scheduled purchases, debt plans with no
  /// day) for the days until [until]: an estimate, never mixed with [items].
  final int estimate;

  /// The lowest balance from the known-day items only, its day and the item that brings it.
  final int lowest;
  final DateTime lowestDay;
  final RunwayItem? cause;

  /// The lowest point with the usual spending spread on the days too.
  final int lowestAll;
  const Runway({
    required this.until,
    required this.untilName,
    required this.incomeAmount,
    required this.today,
    required this.start,
    required this.items,
    required this.estimate,
    required this.lowest,
    required this.lowestDay,
    required this.cause,
    required this.lowestAll,
  });

  int get knownOut => items.where((i) => i.amount < 0).fold(0, (a, i) => a - i.amount);
  int get knownIn => items.where((i) => i.amount > 0).fold(0, (a, i) => a + i.amount);

  /// Before the income with the known items only, and with the usual spending too.
  int get endKnown => start + knownIn - knownOut;
  int get end => endKnown - estimate;

  /// Days left until the income (the income's day not counted).
  int get days => (until ?? DateTime(today.year, today.month + 1, 1)).difference(today).inDays;

  /// Nothing falls below zero, with the usual spending too.
  bool get enough => lowestAll >= 0;

  /// How much a day can be spent and still reach the income with nothing below zero.
  int get perDay => days <= 0 || lowest <= 0 ? 0 : lowest ~/ days;
}

extension RunwayOf on AppState {
  static DateTime _day(DateTime d) => DateTime(d.year, d.month, d.day);

  static bool _isSalary(AppState s, Recurring r) =>
      r.note.contains('راتب') || (s.category(r.categoryId)?.name.contains('راتب') ?? false);

  Runway runway({DateTime? now}) {
    final n = now ?? DateTime.now();
    final today = _day(n);
    final monthEnd = DateTime(today.year, today.month + 1, 0);

    // The next income: the salary's next day when there is one, else the nearest recurring income.
    DateTime? nextOf(Recurring r) {
      var d = _day(r.dueDate);
      for (var g = 0; d.isBefore(today) && g < 400; g++) {
        d = r.after(d);
      }
      if (r.endDate != null && d.isAfter(r.endDate!)) return null;
      return d;
    }

    Recurring? pick;
    DateTime? until;
    for (final salaryOnly in [true, false]) {
      for (final r in recurring.where((r) => r.active && r.kind == TxnKind.income)) {
        if (salaryOnly && !_isSalary(this, r)) continue;
        final d = nextOf(r);
        if (d == null || d.isAfter(today.add(const Duration(days: 70)))) continue;
        if (until == null || d.isBefore(until)) {
          until = d;
          pick = r;
        }
      }
      if (pick != null) break;
    }
    // Up to the day before the income (or the month's end, all of it).
    final last = until != null ? until.subtract(const Duration(days: 1)) : monthEnd;

    final items = <RunwayItem>[];
    void add(DateTime d, String name, int amount, String kind) {
      if (amount == 0) return;
      final late = d.isBefore(today);
      items.add(RunwayItem(late ? today : _day(d), name, amount, kind, late: late));
    }

    // Bills and recurring operations, and other incomes before it.
    for (final r in recurring.where((r) => r.active && r.kind != TxnKind.transfer && r != pick)) {
      final name = r.note.isNotEmpty ? r.note : (category(r.categoryId)?.name ?? 'عملية متكررة');
      final sign = r.kind == TxnKind.income ? 1 : -1;
      if (r.kind == TxnKind.expense && r.arrears > 0) add(today, '$name (متأخر)', -r.arrears, 'bill');
      var d = _day(r.dueDate);
      var first = true;
      for (var g = 0; !d.isAfter(last) && g < 400; g++) {
        if (r.endDate != null && d.isAfter(r.endDate!)) break;
        // A late income may never come: only bills count when late.
        if (!(d.isBefore(today) && sign > 0)) {
          add(d, name, sign * (first ? billLeft(r) : r.amount), sign > 0 ? 'income' : 'bill');
        }
        first = false;
        d = r.after(d);
      }
    }

    // Debts with a day: installments, a due date, a weekly pay day.
    final notFreelance = nonFreelanceLeft();
    final planned = <int Function(DateTime)>[];
    for (final d in debts.where((d) => d.direction == DebtDirection.iOwe && !isClosed(d))) {
      var cap = notFreelance[d.id] ?? remainingOf(d);
      if (d.mode == DebtMode.scheduled) {
        final cov = installmentCoverage(d);
        for (final i in scheduleOf(d)) {
          if (i.dueDate.isAfter(last) || cap <= 0) break;
          var left = i.amount - (cov[i.id] ?? 0);
          if (left <= 0) continue;
          if (left > cap) left = cap;
          cap -= left;
          add(i.dueDate, 'قسط ${d.person}', -left, 'debt');
        }
      } else if (d.plan.isNotEmpty) {
        // A payment plan has months, not days: with the estimate.
        planned.add((m) => plannedLeft(d, m).clamp(0, cap));
      } else if (nextDue(d) case (final day, final amount) when !day.isAfter(last)) {
        add(day, 'دين ${d.person}', -(amount < cap ? amount : cap), 'debt');
      }
    }
    // What is held for the freelance weekly party: paid at the week's end (Thursday).
    if (freelanceOwed > 0) {
      final thu = DateTime(today.year, today.month, today.day + (DateTime.thursday - today.weekday + 7) % 7);
      if (!thu.isAfter(last)) add(thu, '$freelanceWeekly (العمل الحر)', -freelanceOwed, 'debt');
    }
    items.sort((a, b) => a.day.compareTo(b.day));

    // The usual spending, day by day from each month's plan (not the bills: those have days).
    final perDay = <DateTime, double>{};
    void spread(int Function(DateTime month) amountOf) {
      for (var m = DateTime(today.year, today.month); !m.isAfter(last); m = DateTime(m.year, m.month + 1)) {
        final monthEnd = DateTime(m.year, m.month + 1, 0);
        final start = m.isBefore(today) ? today : m;
        final rate = amountOf(m) / (monthEnd.difference(start).inDays + 1);
        for (var d = start; !d.isAfter(monthEnd) && !d.isAfter(last); d = DateTime(d.year, d.month, d.day + 1)) {
          perDay[d] = (perDay[d] ?? 0) + rate;
        }
      }
    }

    for (final f in planned) {
      spread(f);
    }
    spread((m) => planFor(m, now: n).expenses.where((l) => l.basis != 'متكرر').fold(0, (a, l) => a + l.left));
    final estimate = perDay.values.fold(0.0, (a, v) => a + v).round();

    // The lowest point from the known items only, and with the usual spending too.
    var bal = totalBalance, lowest = bal;
    var all = bal.toDouble(), lowestAll = all;
    var lowestDay = today;
    RunwayItem? cause;
    var k = 0;
    for (var d = today; !d.isAfter(last); d = DateTime(d.year, d.month, d.day + 1)) {
      all -= perDay[d] ?? 0;
      for (; k < items.length && !items[k].day.isAfter(d); k++) {
        final i = items[k];
        bal += i.amount;
        all += i.amount;
        if (bal < lowest) {
          lowest = bal;
          lowestDay = i.day;
          cause = i;
        }
      }
      if (all < lowestAll) lowestAll = all;
    }
    // The biggest payment of that day is what brings it.
    final sameDay = items.where((i) => i.day == lowestDay && i.amount < 0).toList()
      ..sort((a, b) => a.amount.compareTo(b.amount));
    if (cause != null && sameDay.isNotEmpty) cause = sameDay.first;

    return Runway(
      until: until,
      untilName: pick == null ? '' : (pick.note.isNotEmpty ? pick.note : (category(pick.categoryId)?.name ?? 'الدخل')),
      incomeAmount: pick?.amount ?? 0,
      today: today,
      start: totalBalance,
      items: items,
      estimate: estimate,
      lowest: lowest,
      lowestDay: lowestDay,
      cause: cause,
      lowestAll: lowestAll.round(),
    );
  }
}
