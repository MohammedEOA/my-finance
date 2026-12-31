import 'dart:convert';

import '../data/models.dart';
import '../data/purchases.dart';
import '../util/format.dart';
import 'app_state.dart';
import 'freelance.dart';
import 'reports.dart';

/// One line of a month's plan: a category, a bill or a debt.
class PlanLine {
  final String name;

  /// Expected in the month (for this month: the whole month).
  final int expected;

  /// Already in this month (0 for later months).
  final int done;

  /// What the expectation stands on: «حد» (the limit set), «متوسط» (the
  /// last 3 months), «متكرر» (a recurring bill/income), «دين».
  final String basis;
  final String? categoryId;
  final String? debtId;

  /// The monthly limit set for the category (expenses only).
  final int? limit;

  /// The last 3 months' monthly average (categories only).
  final int average;

  /// What the line is, for a value set by hand: `c:category`, `r:recurring`, `d:debt`, `f`.
  final String key;

  /// What it would be without a value set by hand (shown beside it).
  final int auto;
  const PlanLine(
    this.name,
    this.expected, {
    this.done = 0,
    required this.basis,
    this.categoryId,
    this.debtId,
    this.limit,
    this.average = 0,
    this.key = '',
    this.auto = 0,
  });

  PlanLine withExpected(int v, {bool keepBaseline = false}) => PlanLine(
    name,
    v < done && !keepBaseline ? done : v,
    done: done,
    basis: 'يدوي',
    categoryId: categoryId,
    debtId: debtId,
    limit: limit,
    average: average,
    key: key,
    auto: expected,
  );

  /// Still to come in the month.
  int get left => expected - done < 0 ? 0 : expected - done;

  /// What the month really takes: the expected, or what was spent when more (over a limit).
  int get actual => done > expected ? done : expected;

  /// Spent above a limit.
  int get over => limit != null && done > limit! ? done - limit! : 0;

  Map<String, Object?> toJson() => {
    'n': name,
    'e': expected,
    'd': done,
    'b': basis,
    if (categoryId != null) 'c': categoryId,
    if (debtId != null) 'debt': debtId,
    if (limit != null) 'l': limit,
    if (average != 0) 'a': average,
    if (key.isNotEmpty) 'k': key,
  };

  factory PlanLine.fromJson(Map j) => PlanLine(
    '${j['n'] ?? ''}',
    (j['e'] as num?)?.toInt() ?? 0,
    done: (j['d'] as num?)?.toInt() ?? 0,
    basis: '${j['b'] ?? ''}',
    categoryId: j['c'] as String?,
    debtId: j['debt'] as String?,
    limit: (j['l'] as num?)?.toInt(),
    average: (j['a'] as num?)?.toInt() ?? 0,
    key: '${j['k'] ?? ''}',
  );
}

/// A month's expected budget.
class MonthPlan {
  final DateTime month;
  final List<PlanLine> income;
  final List<PlanLine> expenses;
  final List<PlanLine> debtsOut;
  final List<PlanLine> debtsIn;

  /// Balance of all accounts at the start (this month: now) and the end.
  final int startBalance;
  const MonthPlan(this.month, this.income, this.expenses, this.debtsOut, this.debtsIn, this.startBalance);

  static int _sum(List<PlanLine> l) => l.fold(0, (a, x) => a + x.actual);
  static int _left(List<PlanLine> l) => l.fold(0, (a, x) => a + x.left);

  int get incomeTotal => _sum(income) + _sum(debtsIn);
  int get outTotal => _sum(expenses) + _sum(debtsOut);

  /// Debts of mine only: the freelance money (`f`) is the weekly party's own,
  /// never counted in the income, so handing it over takes nothing from the month.
  List<PlanLine> get ownDebts => [
    for (final x in debtsOut)
      if (x.key != 'f') x,
  ];

  /// The month's whole income less all its spending and debt payments.
  int get net => incomeTotal - _sum(expenses) - _sum(ownDebts);

  int get endBalance => startBalance + _left(income) + _left(debtsIn) - _left(expenses) - _left(debtsOut);

  /// What is still to come in the month (this month: less what already happened).
  int get incomeLeft => _left(income) + _left(debtsIn);
  int get outLeft => _left(expenses) + _left(debtsOut);
  int get expensesLeft => _left(expenses);
  int get debtsOutLeft => _left(debtsOut);

  Map<String, Object?> toJson() => {
    'm': '${month.year}-${month.month}',
    'start': startBalance,
    'in': [for (final x in income) x.toJson()],
    'out': [for (final x in expenses) x.toJson()],
    'dOut': [for (final x in debtsOut) x.toJson()],
    'dIn': [for (final x in debtsIn) x.toJson()],
  };

  factory MonthPlan.fromJson(Map j) {
    final ym = '${j['m']}'.split('-');
    List<PlanLine> lines(String k) => [for (final x in (j[k] as List? ?? const [])) PlanLine.fromJson(x as Map)];
    return MonthPlan(
      DateTime(int.parse(ym[0]), int.parse(ym[1])),
      lines('in'),
      lines('out'),
      lines('dOut'),
      lines('dIn'),
      (j['start'] as num?)?.toInt() ?? 0,
    );
  }
}

/// A finished month's budget against what really happened: [plan] holds the
/// expected (as saved on the month's last day the app was open) and the done.
/// [saved] false: no budget was saved for it (before this was kept), so the
/// lines are what happened, with each category's limit when one is set.
class PastBudget {
  final MonthPlan plan;
  final bool saved;
  const PastBudget(this.plan, {required this.saved});
}

/// A hint to make the budget better.
class BudgetHint {
  final String text;

  /// warn: a problem; tip: an advice; good: going well.
  final String level;

  /// A limit to set with one tap: (category, amount).
  final (String, int)? setLimit;
  const BudgetHint(this.text, this.level, {this.setLimit});
}

/// The budget of this month and the months after, from the bills and
/// recurring income, the debts' payment plans, and each category's usual
/// spending and income (its limit when one is set).
extension Forecast on AppState {
  String get _planHistKey => 'plan_hist_$currentSpaceId';

  /// The budgets kept for each month (`yyyy-MM` → the month's plan).
  Future<Map<String, MonthPlan>> planHistory() async {
    try {
      final raw = await db.getMeta(_planHistKey);
      if (raw == null) return {};
      return (jsonDecode(raw) as Map).map((k, v) => MapEntry(k as String, MonthPlan.fromJson(v as Map)));
    } catch (_) {
      return {};
    }
  }

  /// Keeps this month's budget as it stands (each time the app opens), so a
  /// finished month's budget, what was expected against what was spent, stays.
  Future<void> recordPlan({DateTime? now}) async {
    final n = now ?? DateTime.now();
    final raw = await db.getMeta(_planHistKey);
    final Map<String, Object?> h;
    try {
      h = raw == null ? {} : Map<String, Object?>.from(jsonDecode(raw) as Map);
    } catch (_) {
      return;
    }
    h[_monthKey(n)] = planFor(DateTime(n.year, n.month), now: n).toJson();
    if (h.length > 60) {
      final keys = h.keys.toList()..sort();
      for (final k in keys.take(h.length - 60)) {
        h.remove(k);
      }
    }
    await db.setMeta(_planHistKey, jsonEncode(h));
  }

  /// The finished months to look back on, newest first (up to [count]): those
  /// with a saved budget, and those with operations.
  List<DateTime> pastBudgetMonths(Map<String, MonthPlan> saved, {int count = 12, DateTime? now}) {
    final n = now ?? DateTime.now();
    final thisMonth = DateTime(n.year, n.month);
    final out = <DateTime>[];
    for (var i = 1; i <= count; i++) {
      final m = DateTime(thisMonth.year, thisMonth.month - i);
      if (saved.containsKey(_monthKey(m)) || txnsInMonth(m).isNotEmpty) out.add(m);
    }
    return out;
  }

  /// A finished month's budget: the saved one, or what happened in it.
  PastBudget pastBudget(DateTime month, Map<String, MonthPlan> saved) {
    final m = DateTime(month.year, month.month);
    final kept = saved[_monthKey(m)];
    if (kept != null) {
      // What each category really took, to the month's last operation (the
      // budget was saved when the app was last opened in the month).
      PlanLine really(PlanLine x, TxnKind kind) {
        // The limit then, or the month's own amount over it.
        final limit = x.limit == null ? null : limitOver(x.limit!, x.key, m);
        final own = limit != null && limit == planFixed(x.key, m);
        return PlanLine(
          x.name,
          own ? limit : x.expected,
          done: _doneIn(x.categoryId!, kind, m),
          basis: x.basis,
          categoryId: x.categoryId,
          debtId: x.debtId,
          limit: limit,
          average: x.average,
          key: x.key,
        );
      }

      List<PlanLine> fix(List<PlanLine> l, TxnKind kind) => [
        for (final x in l) x.categoryId == null || !x.key.startsWith('c:') ? x : really(x, kind),
      ];
      return PastBudget(
        MonthPlan(
          m,
          fix(kept.income, TxnKind.income),
          fix(kept.expenses, TxnKind.expense),
          _ownDebtsOf(kept, m),
          kept.debtsIn,
          kept.startBalance,
        ),
        saved: true,
      );
    }
    final list = txnsInMonth(m);
    PlanLine line(MapEntry<Category, int> e, {bool limits = false}) {
      final limit = limits ? limitIn(e.key.id, m) : null;
      return PlanLine(
        e.key.name,
        limit ?? e.value,
        done: e.value,
        basis: limit != null ? 'حد' : 'فعلي',
        categoryId: e.key.id,
        limit: limit,
      );
    }

    return PastBudget(
      MonthPlan(
        m,
        [for (final e in byCategory(list, TxnKind.income)) line(e)],
        [for (final e in byCategory(list, TxnKind.expense)) line(e, limits: true)],
        [for (final e in repaymentsByPerson(list)) PlanLine(e.key, e.value, done: e.value, basis: 'دين')],
        const [],
        balanceAt(DateTime(m.year, m.month, 0)),
      ),
      saved: false,
    );
  }

  /// A saved month's debts without the freelance money: months saved before
  /// it was apart had it among the debts paid.
  List<PlanLine> _ownDebtsOf(MonthPlan kept, DateTime m) {
    final who = freelanceWeekly;
    final parts = debtRepayments(txnsInMonth(m));
    final out = <PlanLine>[];
    for (final x in kept.ownDebts) {
      if (who.isEmpty || debt(x.debtId)?.person != who) {
        out.add(x);
        continue;
      }
      final done = parts.where((p) => p.$1.debtId == x.debtId).fold(0, (a, p) => a + p.$2);
      final expected = x.done > done ? x.expected - (x.done - done) : x.expected;
      if (expected <= 0 && done == 0) continue;
      out.add(PlanLine(x.name, expected, done: done, basis: x.basis, debtId: x.debtId, key: x.key));
    }
    return out;
  }

  static bool _same(DateTime a, DateTime b) => a.year == b.year && a.month == b.month;

  static String _monthKey(DateTime m) => '${m.year}-${m.month.toString().padLeft(2, '0')}';

  /// What is planned for a wishlist item, month by month («جدولة المقتنيات»,
  /// like the debts' payment plan): `YYYY-MM` → amount. An older plan kept
  /// as `wish_at_<id>` = `YYYY-MM[:installments]` is read as equal parts.
  Map<String, int> wishPlan(WishItem w) {
    final raw = prefs['wish_plan_${w.id}'];
    if (raw != null) {
      try {
        return {for (final e in (jsonDecode(raw) as Map).entries) e.key as String: (e.value as num).toInt()};
      } catch (_) {}
    }
    final old = prefs['wish_at_${w.id}']?.split(':');
    final price = w.price ?? 0;
    if (old == null || price <= 0) return {};
    final p = old.first.split('-');
    if (p.length < 2) return {};
    final start = DateTime(int.parse(p[0]), int.parse(p[1]));
    final n = old.length < 2 ? 1 : (int.tryParse(old[1]) ?? 1).clamp(1, 60);
    final part = price ~/ n;
    return {
      for (var k = 0; k < n; k++)
        _monthKey(DateTime(start.year, start.month + k)): k == n - 1 ? price - part * (n - 1) : part,
    };
  }

  /// Saves an item's months; [auto] when «توزيع تلقائي» made them. Months
  /// written by hand are fixed: a new spread leaves them as they are.
  Future<void> _saveWishPlan(String id, Map<String, int> plan, {bool auto = false}) async {
    final keys = plan.keys.toList()..sort();
    await setPref('wish_plan_$id', plan.isEmpty ? null : jsonEncode({for (final k in keys) k: plan[k]}));
    if (prefs.containsKey('wish_at_$id')) await setPref('wish_at_$id', null);
    if (auto && plan.isNotEmpty) {
      await setPref('wish_auto_$id', '1');
    } else if (prefs.containsKey('wish_auto_$id')) {
      await setPref('wish_auto_$id', null);
    }
  }

  /// Planned by «توزيع تلقائي» (not written by hand).
  bool wishAuto(WishItem w) => prefs['wish_auto_${w.id}'] == '1' && wishPlan(w).isNotEmpty;

  /// Planned by hand: fixed when spreading.
  bool wishPinned(WishItem w) => !wishAuto(w) && wishPlan(w).isNotEmpty;

  /// The amount for [month]; 0 clears it.
  Future<void> setWishPlan(WishItem w, DateTime month, int amount) {
    final plan = wishPlan(w);
    amount <= 0 ? plan.remove(_monthKey(month)) : plan[_monthKey(month)] = amount;
    return _saveWishPlan(w.id, plan);
  }

  /// ⟳: [amount] in [from] and each month after until the price is covered
  /// (the last month takes what is left); later months are cleared.
  Future<void> fillWishPlan(WishItem w, DateTime from, int amount) {
    final f = DateTime(from.year, from.month);
    final plan = {
      for (final e in wishPlan(w).entries)
        if (_keyMonth(e.key).isBefore(f)) e.key: e.value,
    };
    var left = (w.price ?? 0) - plan.values.fold<int>(0, (a, v) => a + v);
    for (var m = f; left > 0 && amount > 0; m = DateTime(m.year, m.month + 1)) {
      final int v = amount < left ? amount : left;
      plan[_monthKey(m)] = v;
      left -= v;
    }
    return _saveWishPlan(w.id, plan);
  }

  /// The whole price in [month] (null: no plan).
  Future<void> setWishMonth(String id, DateTime? month) {
    final w = wishlist.where((x) => x.id == id).firstOrNull;
    if (w == null) return Future.value();
    return _saveWishPlan(id, month == null || (w.price ?? 0) <= 0 ? {} : {_monthKey(month): w.price!});
  }

  static DateTime _keyMonth(String k) {
    final p = k.split('-');
    return DateTime(int.parse(p[0]), int.parse(p[1]));
  }

  /// The first month planned for it (null: not planned).
  DateTime? wishMonth(String id) {
    final w = wishlist.where((x) => x.id == id).firstOrNull;
    if (w == null) return null;
    final keys = wishPlan(w).keys.toList()..sort();
    return keys.isEmpty ? null : _keyMonth(keys.first);
  }

  /// The last month planned for it.
  DateTime? wishLastMonth(WishItem w) {
    final keys = wishPlan(w).keys.toList()..sort();
    return keys.isEmpty ? null : _keyMonth(keys.last);
  }

  /// The price less everything planned (below zero: planned more than it costs).
  int wishLeftAfterPlan(WishItem w) => (w.price ?? 0) - wishPlan(w).values.fold(0, (a, v) => a + v);

  /// What [w] asks in [month] (this month: with what was planned for months gone by and not bought).
  int wishIn(WishItem w, DateTime month, {DateTime? now}) {
    if (w.bought) return 0;
    final n = now ?? DateTime.now();
    final cur = DateTime(n.year, n.month);
    final m = DateTime(month.year, month.month);
    if (m.isBefore(cur)) return 0;
    var sum = 0;
    for (final e in wishPlan(w).entries) {
      final at = _keyMonth(e.key);
      if (at == m || (m == cur && at.isBefore(cur))) sum += e.value;
    }
    return sum;
  }

  /// Items not bought yet with an amount in [month], and the amount.
  List<(WishItem, int)> wishPlannedIn(DateTime month, {DateTime? now}) => [
    for (final w in wishlist.where((w) => !w.bought))
      if (wishIn(w, month, now: now) case final a when a > 0) (w, a),
  ];

  /// Spreads [items] over [months] months from [from], the same amount each
  /// month: they are paid one after the other, an item running into the next
  /// month when the month is full. Their earlier plans are replaced.
  /// With [perMonth] each month takes that much at most (as many months as it needs).
  Future<void> spreadWishes(List<WishItem> items, {required DateTime from, int months = 0, int? perMonth}) async {
    final list = items.where((w) => (w.price ?? 0) > 0).toList();
    final total = list.fold(0, (a, w) => a + w.price!);
    if (total == 0 || (perMonth == null && months <= 0) || (perMonth != null && perMonth <= 0)) return;
    // What the items written by hand already take in each month.
    final ids = {for (final w in list) w.id};
    final fixed = <String, int>{};
    for (final w in wishlist) {
      if (w.bought || ids.contains(w.id) || !wishPinned(w)) continue;
      for (final e in wishPlan(w).entries) {
        fixed[e.key] = (fixed[e.key] ?? 0) + e.value;
      }
    }
    if (perMonth == null) {
      var inRange = 0;
      for (var k = 0; k < months; k++) {
        inRange += fixed[_monthKey(DateTime(from.year, from.month + k))] ?? 0;
      }
      perMonth = (total + inRange + months - 1) ~/ months;
    }
    final cap = perMonth;
    var k = 0;
    int roomOf(int k) => cap - (fixed[_monthKey(DateTime(from.year, from.month + k))] ?? 0);
    var room = roomOf(0);
    for (final w in list) {
      final plan = <String, int>{};
      var left = w.price!;
      while (left > 0) {
        // A month already full with what was written by hand is skipped.
        while (room <= 0 && k < 1200) {
          room = roomOf(++k);
        }
        final v = left < room ? left : room;
        final key = _monthKey(DateTime(from.year, from.month + k));
        plan[key] = (plan[key] ?? 0) + v;
        left -= v;
        room -= v;
      }
      await _saveWishPlan(w.id, plan, auto: true);
    }
  }

  /// The items not bought yet, most wanted first: in the order dragged in
  /// «حسب الأولوية» (kept in prefs wish_order), the others after them in the
  /// order of their categories.
  List<WishItem> get wishesByPriority {
    List<String> order;
    try {
      order = (jsonDecode(prefs['wish_order'] ?? '[]') as List).cast<String>();
    } catch (_) {
      order = const [];
    }
    final open = wishlist.where((w) => !w.bought).toList();
    final rank = {for (var k = 0; k < open.length; k++) open[k].id: order.length + k};
    for (var k = 0; k < order.length; k++) {
      if (rank.containsKey(order[k])) rank[order[k]] = k;
    }
    return open..sort((a, b) => rank[a.id]!.compareTo(rank[b.id]!));
  }

  Future<void> setWishPriority(List<String> ids) => setPref('wish_order', jsonEncode(ids));

  /// Clears the months plan of every item ([onlyAuto]: of those «توزيع تلقائي» made).
  Future<void> clearWishPlans({bool onlyAuto = false}) async {
    if (onlyAuto) {
      for (final w in wishlist.where(wishAuto).toList()) {
        await _saveWishPlan(w.id, const {});
      }
      return;
    }
    for (final k
        in prefs.keys
            .where((k) => k.startsWith('wish_plan_') || k.startsWith('wish_at_') || k.startsWith('wish_auto_'))
            .toList()) {
      await setPref(k, null);
    }
  }

  /// A line's amount set by hand for [month]: set for that month only, else
  /// the latest «from this month on» at or before it (null: worked out).
  int? planFixed(String key, DateTime month) {
    final only = prefs['plan_${key}_${_monthKey(month)}'];
    return only != null ? int.tryParse(only) : planFixedFrom(key, month);
  }

  /// The amount set by hand «from a month on» as it stands in [month], a
  /// single month's own amount aside.
  int? planFixedFrom(String key, DateTime month) {
    final at = _monthKey(month);
    String? best, value = prefs['plan_$key']; // from before «from this month on» existed: every month
    final prefix = 'plan_${key}_from_';
    for (final e in prefs.entries) {
      if (!e.key.startsWith(prefix)) continue;
      final from = e.key.substring(prefix.length);
      if (from.compareTo(at) > 0 || (best != null && from.compareTo(best) < 0)) continue;
      best = from;
      value = e.value;
    }
    return int.tryParse(value ?? '');
  }

  /// Sets (or with null clears) a line's amount by hand: for [month] only, or
  /// for [month] and every month after it (the months before keep theirs).
  Future<void> setPlanFixed(String key, int? amount, {required DateTime month, bool onlyThis = false}) async {
    final at = _monthKey(month);
    if (onlyThis) return setPref('plan_${key}_$at', amount?.toString());
    for (final k in prefs.keys.toList()) {
      if (!k.startsWith('plan_${key}_')) continue;
      final rest = k.substring('plan_${key}_'.length);
      final m = rest.startsWith('from_') ? rest.substring(5) : rest;
      if (m.compareTo(at) >= 0) await setPref(k, null);
    }
    // Back to the worked-out amount: nothing before to cover → just none.
    final before = planFixed(key, DateTime(month.year, month.month - 1)) != null;
    if (amount != null || before) await setPref('plan_${key}_from_$at', amount?.toString() ?? 'auto');
    if (amount == null && !before) await setPref('plan_$key', null);
  }

  /// Drops a line's amount written «from a month on», for [month] and after it
  /// (the months before keep theirs, and so does an amount for one month only).
  Future<void> clearPlanFrom(String key, DateTime month) async {
    final at = _monthKey(month), prefix = 'plan_${key}_from_';
    final from = [
      for (final k in prefs.keys)
        if (k.startsWith(prefix)) k,
    ];
    if (from.isEmpty && !prefs.containsKey('plan_$key')) return;
    for (final k in from) {
      if (k.substring(prefix.length).compareTo(at) >= 0) await setPref(k, null);
    }
    await setPref('$prefix$at', 'auto');
  }

  /// Whether a line's amount is set for [month] only.
  bool planFixedMonthOnly(String key, DateTime month) => prefs.containsKey('plan_${key}_${_monthKey(month)}');

  /// A category's monthly average from the first record in the app until now
  /// (debt movements left out), and what it had last month.
  (int average, int lastMonth) suggestFor(String categoryId, TxnKind kind, {DateTime? now}) {
    final n = now ?? DateTime.now();
    if (txns.isEmpty) return (0, 0);
    final first = txns.map((t) => t.date).reduce((a, b) => a.isBefore(b) ? a : b);
    var sum = 0;
    for (final t in txns) {
      // Bills made by the app are apart (their own lines).
      if (t.kind != kind || t.categoryId != categoryId || t.debtId != null) continue;
      if (t.id.startsWith('r-') || isAdjustment(t)) continue;
      if (!t.date.isAfter(n)) sum += t.amount;
    }
    final months = n.difference(first).inHours / 24 / (365.25 / 12);
    final avg = (sum / (months < 1 ? 1 : months) / 100).round() * 100; // whole riyals
    final last = txnsInMonth(DateTime(n.year, n.month - 1))
        .where(
          (t) =>
              t.kind == kind &&
              t.categoryId == categoryId &&
              t.debtId == null &&
              !t.id.startsWith('r-') &&
              !isAdjustment(t),
        )
        .fold(0, (a, t) => a + t.amount);
    return (avg, last);
  }

  /// A category's monthly average over the last 3 full months, by hand only
  /// (not bills made by the app, not debt movements).
  int averageOf(String categoryId, TxnKind kind, {DateTime? now}) {
    final n = now ?? DateTime.now();
    final from = DateTime(n.year, n.month - 3), to = DateTime(n.year, n.month);
    var sum = 0;
    for (final t in txns) {
      if (t.kind != kind || t.categoryId != categoryId || t.debtId != null) continue;
      if (t.id.startsWith('r-') || isAdjustment(t)) continue;
      if (t.month.isBefore(from) || !t.month.isBefore(to)) continue;
      sum += t.amount;
    }
    // Months with records only (a new app has fewer than 3).
    final first = txns.isEmpty ? n : txns.map((t) => t.date).reduce((a, b) => a.isBefore(b) ? a : b);
    final since = DateTime(first.year, first.month);
    var months = 0;
    for (var k = 1; k <= 3; k++) {
      if (!DateTime(n.year, n.month - k).isBefore(since)) months++;
    }
    return months <= 0 ? 0 : sum ~/ months;
  }

  /// What a category had in [month] (by hand only, as in [averageOf]).
  /// Spent (or received) in a category in [month]. A bill's own payments
  /// count only for a bill paid through its category (its «تم السداد» or a
  /// part paid from the bill); other bills have their own line.
  int _doneIn(String categoryId, TxnKind kind, DateTime month) {
    final own = [
      for (final r in recurring)
        if (r.fromCategory && r.categoryId == categoryId) 'r-${r.id}-',
    ];
    return txnsInMonth(month)
        .where(
          (t) =>
              t.kind == kind &&
              t.categoryId == categoryId &&
              t.debtId == null &&
              (!t.id.startsWith('r-') || own.any(t.id.startsWith)),
        )
        .fold(0, (a, t) => a + t.amount);
  }

  /// The plan of [month] (this month or a later one).
  MonthPlan planFor(DateTime month, {int? startBalance, DateTime? now}) {
    final n = now ?? DateTime.now();
    final m = DateTime(month.year, month.month);
    final current = _same(m, n);
    final monthEnd = DateTime(m.year, m.month + 1, 0);
    final prevEnd = DateTime(m.year, m.month, 0);

    // Recurring: each time it falls in the month (this month: what is not paid yet, arrears too).
    final recIn = <PlanLine>[], recOut = <PlanLine>[];
    final billCategories = <String, int>{};
    final monthTxns = current ? txnsInMonth(m) : const <Txn>[];
    for (final r in recurring.where((r) => r.kind != TxnKind.transfer)) {
      // This month: what was paid for it already stays on its line (done), so a
      // bill paid stays in the budget instead of leaving it.
      final paid = r.fromCategory
          ? 0
          : monthTxns.where((t) => t.id.startsWith('r-${r.id}-')).fold(0, (a, t) => a + t.amount);
      if (!r.active && paid == 0) continue;
      var amount = current && r.active ? r.arrears : 0;
      var d = r.nextDate;
      var first = true;
      for (var guard = 0; r.active && !d.isAfter(monthEnd) && guard < 400; guard++) {
        if (r.endDate != null && d.isAfter(r.endDate!)) break;
        if (!d.isBefore(DateTime(m.year, m.month)) || current) amount += first && current ? billLeft(r) : r.amount;
        first = false;
        d = r.after(d);
      }
      if (r.fromCategory && r.categoryId != null) {
        // Paid through its category's expenses: counted in the category.
        // This month: only what the bill still needs (its category's expenses already covered the rest).
        billCategories[r.categoryId!] = (billCategories[r.categoryId!] ?? 0) + amount;
        continue;
      }
      if (amount + paid <= 0) continue;
      final name = r.note.isNotEmpty ? r.note : (category(r.categoryId)?.name ?? 'عملية متكررة');
      (r.kind == TxnKind.income ? recIn : recOut).add(
        PlanLine(name, amount + paid, done: paid, basis: 'متكرر', categoryId: r.categoryId, key: 'r:${r.id}'),
      );
    }

    // Categories: the limit when set, else the usual (and never below a bill paid through it).
    PlanLine? cat(Category c, TxnKind kind) {
      if (c.name == AppState.adjustmentName) return null; // settlements: not the month's spending
      final avg = averageOf(c.id, kind, now: n);
      final limit = kind == TxnKind.expense ? budgetFor(c.id)?.amount : null;
      final bill = billCategories[c.id] ?? 0;
      final done = current ? _doneIn(c.id, kind, m) : 0;
      var expected = limit ?? avg;
      if (billCategories.containsKey(c.id)) {
        // A category that pays a bill: the bill, not its usual (which is the bill paid before).
        expected = done + bill;
      } else if (expected < bill) {
        expected = bill;
      }
      if (expected == 0 && done == 0 && planFixed('c:${c.id}', m) == null) return null;
      // A limit stays the limit: spending above it shows as over the limit, not a bigger limit.
      final keep = kind == TxnKind.income || (limit != null && !billCategories.containsKey(c.id));
      return PlanLine(
        c.name,
        expected < done && !keep ? done : expected,
        done: done,
        basis: billCategories.containsKey(c.id) ? 'متكرر' : (limit != null ? 'حد' : 'متوسط'),
        categoryId: c.id,
        limit: limit == null ? null : limitIn(c.id, m),
        average: avg,
        key: 'c:${c.id}',
      );
    }

    final income = [...recIn, for (final c in categoriesOf(TxnKind.income)) ?cat(c, TxnKind.income)]
      ..sort((a, b) => b.expected.compareTo(a.expected));
    // Wishlist items scheduled for the month: one line, «مقتنيات».
    final wishSum = wishPlannedIn(m, now: n).fold(0, (a, x) => a + x.$2);
    final wish = wishSum > 0 || planFixed('w', m) != null
        ? PlanLine('مقتنيات', wishSum, basis: 'مقتنيات', key: 'w')
        : null;
    final expenses = [...recOut, for (final c in categoriesOf(TxnKind.expense)) ?cat(c, TxnKind.expense), ?wish]
      ..sort((a, b) => b.expected.compareTo(a.expected));

    // Debts: what their plans and installments ask in the month.
    final out = <PlanLine>[], inn = <PlanLine>[];
    final notFreelance = nonFreelanceLeft();
    // This month: what was already paid (or received) on each debt.
    final paid = <String, int>{};
    if (current) {
      final shares = freelanceShares();
      for (final t in txnsInMonth(m)) {
        final d = debt(t.debtId);
        if (d == null || d.trust || t.id.contains('-fl2-') || t.id.contains('-flr') || t.id.contains('-in2-')) continue;
        if (t.kind != (d.direction == DebtDirection.iOwe ? TxnKind.debtOut : TxnKind.debtIn)) continue;
        // The freelance money handed to the weekly party is theirs, not a debt paid.
        paid[d.id] = (paid[d.id] ?? 0) + t.amount - (shares[t.id] ?? 0);
      }
    }
    for (final d in debts) {
      if (d.trust) continue; // kept for someone: passes through, not the month's money
      var due = dueOnDebtBy(d, monthEnd) - (current ? 0 : dueOnDebtBy(d, prevEnd));
      final rest = d.direction == DebtDirection.iOwe ? notFreelance[d.id] : null;
      // The freelance money held for them is apart (weekly).
      if (rest != null && due > rest) due = rest;
      if (due < 0) due = 0;
      final done = paid[d.id] ?? 0;
      if (due + done <= 0) continue;
      (d.direction == DebtDirection.iOwe ? out : inn).add(
        PlanLine(d.person, due + done, done: done, basis: 'دين', debtId: d.id, key: 'd:${d.id}'),
      );
    }
    // Money borrowed in the month (a loan, not a trust): it came in and is spent
    // like the rest, so the month's end isn't shown short. Not income in the reports.
    final loans = <String, int>{};
    for (final t in txnsInMonth(m)) {
      final d = debt(t.debtId);
      if (d == null || d.trust || d.direction != DebtDirection.iOwe || t.kind != d.openingKind) continue;
      if (t.id.contains('-fl') || t.id.contains('-in2-')) continue;
      loans[d.id] = (loans[d.id] ?? 0) + t.amount;
    }
    loans.forEach((id, v) {
      final d = debt(id)!;
      inn.add(PlanLine('${d.person} (مستلم كدين)', v, done: v, basis: 'قرض', debtId: id, key: 'l:$id'));
    });
    if (current && freelanceVisible && freelanceOwed > 0) {
      out.add(
        PlanLine(
          '${freelanceWeekly.isEmpty ? 'العمل الحر' : freelanceWeekly} (الأسبوعي)',
          freelanceOwed,
          basis: 'دين',
          key: 'f',
        ),
      );
    }
    // Amounts set by hand win over what was worked out.
    List<PlanLine> fixed(List<PlanLine> l, {bool keepBaseline = false}) => [
      for (final x in l)
        // An amount that is the month's limit stays as written when spending passes it.
        if (planFixed(x.key, m) case final v?) x.withExpected(v, keepBaseline: keepBaseline || v == x.limit) else x,
    ];
    return MonthPlan(
      m,
      fixed(income, keepBaseline: true),
      fixed(expenses),
      fixed(out),
      fixed(inn),
      startBalance ?? totalBalance,
    );
  }

  /// This month and the [count] − 1 after it, each starting from the last one's end.
  List<MonthPlan> plans({int count = 6, DateTime? now}) {
    final n = now ?? DateTime.now();
    final out = <MonthPlan>[];
    int? start;
    for (var i = 0; i < count; i++) {
      final p = planFor(DateTime(n.year, n.month + i), startBalance: start, now: n);
      out.add(p);
      start = p.endBalance;
    }
    return out;
  }

  /// Hints to make the budget better, the most pressing first.
  List<BudgetHint> budgetHints(List<MonthPlan> months, {DateTime? now}) {
    final n = now ?? DateTime.now();
    final out = <BudgetHint>[];
    if (months.isEmpty) return out;
    final cur = months.first;

    // The balance falling below zero.
    final low = months.where((p) => p.endBalance < 0).firstOrNull;
    if (low != null) {
      out.add(
        BudgetHint(
          'رصيدك المتوقع ينزل تحت الصفر نهاية ${formatMonth(low.month)} (${formatMoney(low.endBalance)}). خفّض مصروفاً أو أجّل دفعة دين.',
          'warn',
        ),
      );
    }
    // Months spending more than they bring.
    for (final p in months.where((p) => p.net < 0).take(2)) {
      out.add(
        BudgetHint('${formatMonth(p.month)}: المصروفات والأقساط أكثر من الدخل بـ ${formatMoney(-p.net)}.', 'warn'),
      );
    }
    // Over the limit, or going faster than the month.
    final day = n.day, days = DateTime(n.year, n.month + 1, 0).day;
    for (final l in cur.expenses.where((l) => l.limit != null)) {
      if (l.done > l.limit!) {
        out.add(BudgetHint('تجاوزت حد ${l.name} بـ ${formatMoney(l.done - l.limit!)} هذا الشهر.', 'warn'));
      } else if (day >= 5 && l.done > l.limit! * day / days * 1.2) {
        final pace = (l.done * days / day).round();
        out.add(
          BudgetHint(
            '${l.name}: بهذه السرعة تصل ${formatMoney(pace)} نهاية الشهر، وحدّك ${formatMoney(l.limit!)}.',
            'warn',
          ),
        );
      }
    }
    // Debt payments heavy against income.
    final debtOut = cur.debtsOut.where((x) => x.key != 'f').fold(0, (a, x) => a + x.expected);
    if (cur.incomeTotal > 0 && debtOut > cur.incomeTotal * 0.4) {
      out.add(
        BudgetHint(
          'أقساط الديون هذا الشهر ${(debtOut * 100 / cur.incomeTotal).round()}% من دخلك. الأفضل أقل من 40%: وزّع خطة السداد على أشهر أكثر.',
          'tip',
        ),
      );
    }
    // The biggest categories with no limit: one tap sets the usual less 10%.
    final noLimit =
        cur.expenses
            .where((l) => l.categoryId != null && l.limit == null && l.basis == 'متوسط' && l.average > 0)
            .toList()
          ..sort((a, b) => b.average.compareTo(a.average));
    for (final l in noLimit.take(3)) {
      final target = (l.average * 0.9 / 5000).floor() * 5000;
      if (target <= 0) continue;
      out.add(
        BudgetHint(
          '${l.name} بلا حد، ومتوسطه ${formatMoney(l.average)} شهرياً. حدّ ${formatMoney(target)} يوفّر ${formatMoney(l.average - target)}.',
          'tip',
          setLimit: (l.categoryId!, target),
        ),
      );
    }
    // A limit far above what is really spent.
    for (final l in cur.expenses.where((l) => l.limit != null && l.average > 0)) {
      final limit = standingLimit(l.categoryId, cur.month) ?? 0; // the every-month one, which the tap changes
      if (limit <= l.average * 1.5) continue;
      final target = ((l.average * 1.1) / 5000).ceil() * 5000;
      out.add(
        BudgetHint(
          'حد ${l.name} (${formatMoney(limit)}) أعلى بكثير من صرفك المعتاد (${formatMoney(l.average)}). حد أقرب للواقع يحرّر ${formatMoney(limit - target)} للتخطيط.',
          'tip',
          setLimit: (l.categoryId!, target),
        ),
      );
    }
    // Saving rate.
    if (cur.incomeTotal > 0 && cur.net > 0) {
      final rate = (cur.net * 100 / cur.incomeTotal).round();
      out.add(
        BudgetHint(
          rate >= 10
              ? 'يتبقى لك هذا الشهر ${formatMoney(cur.net)} ($rate% من الدخل). جيد، خصّص جزءاً منه لهدف ادخار.'
              : 'يتبقى لك هذا الشهر $rate% فقط من الدخل. المقترح 10% على الأقل.',
          rate >= 10 ? 'good' : 'tip',
        ),
      );
    }
    return out;
  }
}
