import '../data/models.dart';
import '../util/format.dart';
import 'app_state.dart';

/// One amount received from freelance work and where it went.
///
/// It is kept as ordinary records so it counts everywhere in the app:
/// * `fl-<k>`: my share, income into the receiving account;
/// * `add-<debt>-fl-<k>` (or `open-<debt>-fl-<k>` when it started the debt):
///   the first party's part, held for them (a debt in their name, paid once a
///   week);
/// * `add-<debt>-fl2-<k>` / `open-…` and `pay-<debt>-fl2-<k>`: the second
///   party's part, a debt in their name that arrives with the money and is
///   paid in the same operation, from any account;
/// * `fl-<k>-2`: older receipts (v0.7.7) kept the second part as an expense.
///
/// When the first party received the money themselves, my share and their
/// part go through `pay-<debt>-flr-<k>` (settled against what I owe them,
/// so nothing moves in my accounts) and the second party, paid from my
/// account, is `pay-<debt>-flr2-<k>` on the same debt (its note holds the
/// name). What I owe them can then go below zero: they owe me.
class FreelanceReceipt {
  final String id;
  final Txn? income;
  final Txn? first;
  final Txn? secondIn;
  final Txn? secondPay;
  final Txn? legacySecond;
  final Txn? settle;
  final Txn? secondSettle;
  final String secondName;

  /// Every second party of the receipt (a trip can pay several specialists
  /// at once); [secondIn] and [secondPay] are the first of them.
  final List<Txn> secondIns;
  final List<Txn> secondPays;
  const FreelanceReceipt(
    this.id, {
    this.income,
    this.first,
    this.secondIn,
    this.secondPay,
    this.legacySecond,
    this.settle,
    this.secondSettle,
    this.secondName = '',
    this.secondIns = const [],
    this.secondPays = const [],
  });

  /// The first party received the money; I got nothing in my accounts.
  bool get receivedByFirst => settle != null || secondSettle != null;

  Txn get anchor => (income ?? first ?? settle ?? secondIn ?? secondPay ?? secondSettle ?? legacySecond)!;
  DateTime get date => anchor.date;

  /// The day with the hour it was given (records keep the hour apart).
  DateTime get when {
    final c = anchor.createdAt?.toLocal();
    return c != null && c.year == date.year && c.month == date.month && c.day == date.day ? c : date;
  }

  String get accountId => anchor.accountId;
  String get note => income?.note ?? '';
  int get firstPart => first?.amount ?? 0;
  int get secondPart => secondIns.length > 1
      ? secondIns.fold(0, (a, t) => a + t.amount)
      : secondIn?.amount ?? secondSettle?.amount ?? legacySecond?.amount ?? 0;

  /// Recorded from a trip («المشاوير»): changed from the trip, not the form.
  bool get fromTrip => note.startsWith(tripNotePrefix);
  int get mine => (income?.amount ?? 0) - (legacySecond?.amount ?? 0);
  int get total => mine + firstPart + secondPart;
  String? get secondAccountId => secondPay?.accountId ?? secondSettle?.accountId ?? legacySecond?.accountId;

  /// The first party's debt this receipt touched.
  String? get firstDebtId => first?.debtId ?? settle?.debtId ?? secondSettle?.debtId;
}

/// Weekly payments: `wk<yyyymmdd>` pays that week, `ar<yyyymmdd>` the weeks before it.
final _weekTag = RegExp(r'-(wk|ar)(\d{8})-');

String _ymd(DateTime d) => '${d.year}${d.month.toString().padLeft(2, '0')}${d.day.toString().padLeft(2, '0')}';

/// The Saturday that starts the freelance week of the work day [d]. A week
/// runs Saturday 4 am to the next Saturday 4 am; records keep only the day,
/// so the early Saturday hours are written on Friday (see [freelanceWorkDay])
/// and a week is Saturday to Friday.
DateTime freelanceWeekOf(DateTime d) {
  final day = DateTime(d.year, d.month, d.day);
  return DateTime(day.year, day.month, day.day - (day.weekday - DateTime.saturday + 7) % 7);
}

/// The work day of the moment [t]: until 4 am it is still the day before.
DateTime freelanceWorkDay(DateTime t) {
  final d = t.subtract(const Duration(hours: 4));
  return DateTime(d.year, d.month, d.day);
}

/// One freelance week of the weekly party.
class FreelanceWeek {
  final DateTime start;

  /// Held for them from receipts of this week.
  int held = 0;

  /// Taken off because they received the money themselves (my share, and what I paid the second party).
  int settled = 0;

  /// Paid to them from this week's payments (for any week).
  int paid = 0;

  /// Payments counted against this week.
  int covered = 0;
  final costCoverage = <DateTime, int>{};

  int get coveredByCost => costCoverage.values.fold(0, (sum, amount) => sum + amount);

  void applyPayment(Txn payment, int amount) {
    covered += amount;
    if (Freelance.isFreelanceCost(payment)) {
      final source = Freelance.costWeek(payment);
      costCoverage.update(source, (value) => value + amount, ifAbsent: () => amount);
    }
  }

  FreelanceWeek(this.start);

  /// Thursday, the week's last working day.
  DateTime get end => DateTime(start.year, start.month, start.day + 5);

  /// What this week added to what I owe them.
  int get due => held - settled;

  /// Still owed for this week (below zero: they owe me).
  int get left => due - covered;
}

/// The note of a receipt recorded from a trip starts with this.
const tripNotePrefix = 'مشوار رقم ';

final _keyRe = RegExp(r'(?:^fl-|-fl(?:2|r|r2)?-)([0-9a-f]+)(-2)?$');

extension Freelance on AppState {
  List<FreelanceReceipt> get freelanceReceipts {
    final parts = <String, Map<String, Txn>>{};
    final ins = <String, List<Txn>>{}, pays = <String, List<Txn>>{};
    for (final t in txns) {
      // A bank transfer fee (`fee-<id>`) is an expense of its own, not a part of the receipt.
      if (t.id.startsWith('fee-')) continue;
      final m = _keyRe.firstMatch(t.id);
      if (m == null) continue;
      final k = m.group(1)!;
      final String role;
      if (t.id.startsWith('fl-')) {
        role = m.group(2) != null ? 'legacy' : 'income';
      } else if (t.id.contains('-flr2-')) {
        role = 'secondSettle';
      } else if (t.id.contains('-flr-')) {
        role = 'settle';
      } else if (t.id.contains('-fl2-')) {
        role = t.id.startsWith('pay-') ? 'pay' : 'in';
      } else {
        role = 'first';
      }
      parts.putIfAbsent(k, () => {});
      if (role == 'in' || role == 'pay') {
        (role == 'in' ? ins : pays).putIfAbsent(k, () => []).add(t);
        // The main payment before the part sent from a second account.
        final main = role == 'pay' && t.id != _sentPayId(t.debtId, 'fl2-$k');
        if (main || parts[k]![role] == null) parts[k]![role] = t;
      } else {
        parts[k]![role] = t;
      }
    }
    // Income recorded from the add button in the freelance category counts too.
    final cat = freelanceIncomeCategory;
    final out = [
      if (cat != null)
        for (final t in txns)
          if (t.kind == TxnKind.income && t.categoryId == cat && !t.id.startsWith('fl-'))
            FreelanceReceipt('txn:${t.id}', income: t),
      for (final e in parts.entries)
        FreelanceReceipt(
          e.key,
          income: e.value['income'],
          first: e.value['first'],
          secondIn: e.value['in'],
          secondPay: e.value['pay'],
          legacySecond: e.value['legacy'],
          settle: e.value['settle'],
          secondSettle: e.value['secondSettle'],
          secondName: (ins[e.key]?.length ?? 0) > 1
              ? ins[e.key]!.map((t) => debt(t.debtId)?.person ?? '').where((n) => n.isNotEmpty).join('، ')
              : debt(e.value['in']?.debtId)?.person ?? e.value['secondSettle']?.note ?? e.value['legacy']?.note ?? '',
          secondIns: ins[e.key] ?? const [],
          secondPays: pays[e.key] ?? const [],
        ),
    ];
    out.sort((a, b) => b.date.compareTo(a.date));
    return out;
  }

  /// The first party (paid weekly): whoever got the latest first part.
  String get freelanceWeekly {
    for (final r in freelanceReceipts) {
      final d = debt(r.firstDebtId);
      if (d != null) return d.person;
    }
    return '';
  }

  /// Names of second parties, the latest first.
  List<String> get freelanceSecondNames {
    final out = <String>[];
    for (final r in freelanceReceipts) {
      final n = r.secondName.trim();
      if (n.isNotEmpty && !out.contains(n)) out.add(n);
    }
    return out;
  }

  /// The latest debt owed to [name].
  Debt? personDebt(String name) {
    if (name.isEmpty) return null;
    final list = debts.where((d) => d.direction == DebtDirection.iOwe && d.person == name).toList()
      ..sort((a, b) => b.startDate.compareTo(a.startDate));
    return list.firstOrNull;
  }

  /// The client of a receipt: its note, unless the app wrote that note itself.
  String clientOf(FreelanceReceipt r) => r.note.startsWith('استلمه ') || r.fromTrip ? '' : r.note.trim();

  /// Clients named so far, the latest first.
  List<String> get freelanceClients {
    final out = <String>[];
    for (final r in freelanceReceipts) {
      final c = clientOf(r);
      if (c.isNotEmpty && !out.contains(c)) out.add(c);
    }
    return out;
  }

  /// Per client in [list]: how many receipts, the total received and my share;
  /// the largest total first. Receipts without a client are grouped last.
  List<({String client, int count, int total, int mine})> clientTotals(Iterable<FreelanceReceipt> list) {
    final m = <String, ({String client, int count, int total, int mine})>{};
    for (final r in list) {
      final c = clientOf(r);
      final old = m[foldAr(c)];
      m[foldAr(c)] = (
        client: old?.client ?? c,
        count: (old?.count ?? 0) + 1,
        total: (old?.total ?? 0) + r.total,
        mine: (old?.mine ?? 0) + r.mine,
      );
    }
    return m.values.toList()
      ..sort((a, b) => a.client.isEmpty != b.client.isEmpty ? (a.client.isEmpty ? 1 : -1) : b.total.compareTo(a.total));
  }

  /// What I still owe on the debt named «عمل حر» (the «l» of «تمام الأسبوع»):
  /// its own debts, not the weekly freelance money. When that money sits in
  /// the same debt, only the part that is not from freelance counts.
  int get freelanceOtherDebt {
    String key(String n) => n.replaceAll(RegExp(r'\s+'), ' ').trim().replaceFirst(RegExp(r'^ال'), '');
    final shared = nonFreelanceLeft();
    var sum = 0;
    for (final d in debts) {
      if (key(d.person) != 'عمل حر' || isClosed(d)) continue;
      final left = shared[d.id] ?? remainingOf(d);
      sum += d.direction == DebtDirection.iOwe ? left : -left;
    }
    return sum;
  }

  /// The weekly party's debt.
  Debt? freelanceDebt([String? name]) => personDebt(name ?? freelanceWeekly);

  /// What is held for the weekly party and not yet paid to them, over all
  /// weeks. Below zero when they hold more of mine than I hold of theirs.
  /// Only freelance money counts: another debt to the same person (or the
  /// part of their debt that is not from freelance) follows its own dates.
  int get freelanceOwed => freelanceWeeks().fold(0, (a, w) => a + w.left);

  /// Freelance payments to the weekly party: tagged by week or arrears, or
  /// the older ones made from the freelance tab.
  static bool isFreelancePayment(Txn t) => _weekTag.hasMatch(t.id) || t.note.startsWith('سداد العمل الحر');

  /// The weekly party's debts with what of each is not freelance money and
  /// still unpaid (a loan with its own due date, say).
  /// Money held for the weekly party from a receipt: freelance records, and
  /// also the part for them of an income in their category recorded from the
  /// add screen (`add-<debt>-<n>`), which belongs to that day's week too.
  static bool isFreelanceHeld(Debt d, Txn t) =>
      t.kind == d.openingKind && (t.id.contains('-fl-') || RegExp('^add-${RegExp.escape(d.id)}-\\d+\$').hasMatch(t.id));

  /// What was held for the weekly party in the week starting [week] from
  /// incomes recorded on the add screen (not in the freelance records list).
  int freelanceHeldOutsideRecords(DateTime week) {
    final who = freelanceWeekly;
    var sum = 0;
    for (final d in debts.where((d) => d.direction == DebtDirection.iOwe && d.person == who)) {
      for (final t in txnsOfDebt(d.id)) {
        if (isFreelanceHeld(d, t) && !t.id.contains('-fl-') && freelanceWeekOf(t.date) == week) sum += t.amount;
      }
    }
    return sum;
  }

  Map<String, int> nonFreelanceLeft() {
    final who = freelanceWeekly;
    final out = <String, int>{};
    if (who.isEmpty) return out;
    for (final d in debts.where((d) => d.direction == DebtDirection.iOwe && d.person == who)) {
      final list = txnsOfDebt(d.id);
      final held = list.where((t) => isFreelanceHeld(d, t)).fold<int>(0, (a, t) => a + t.amount);
      final other = list
          .where((t) => t.kind == d.paymentKind && !t.id.contains('-flr') && !isFreelancePayment(t))
          .fold<int>(0, (a, t) => a + t.amount);
      final rest = d.amount - held - other;
      out[d.id] = rest < 0 ? 0 : rest;
    }
    return out;
  }

  /// What of each payment to the weekly party handed them their own money
  /// (transaction id → amount): not a debt of mine, and never my income when
  /// it came. Payments tagged by week or for a freelance expense count whole;
  /// others first pay the part of the debt that is not from freelance, and
  /// what is above it counts here.
  Map<String, int> freelanceShares() {
    final who = freelanceWeekly;
    final out = <String, int>{};
    if (who.isEmpty) return out;
    for (final d in debts.where((d) => d.direction == DebtDirection.iOwe && d.person == who)) {
      final list = txnsOfDebt(d.id);
      final held = list.where((t) => isFreelanceHeld(d, t)).fold<int>(0, (a, t) => a + t.amount);
      var otherLeft = d.amount - held < 0 ? 0 : d.amount - held;
      final pays = list.where((t) => t.kind == d.paymentKind && !t.id.contains('-flr')).toList()
        ..sort((a, b) => a.date.compareTo(b.date));
      for (final t in pays) {
        final take = isFreelancePayment(t) ? 0 : (t.amount < otherLeft ? t.amount : otherLeft);
        otherLeft -= take;
        if (t.amount > take) out[t.id] = t.amount - take;
      }
    }
    return out;
  }

  /// Handed to the weekly party in [list] (their own money, weekly).
  int freelanceHanded(Iterable<Txn> list) {
    final shares = freelanceShares();
    return list.fold(0, (a, t) => a + (shares[t.id] ?? 0));
  }

  /// The weekly party's account week by week (Saturday to Thursday), oldest
  /// first. A week's [FreelanceWeek.left] is what is still owed for it.
  List<FreelanceWeek> freelanceWeeks() {
    final who = freelanceWeekly;
    if (who.isEmpty) return const [];
    final weeks = <DateTime, FreelanceWeek>{};
    FreelanceWeek at(DateTime d) => weeks.putIfAbsent(freelanceWeekOf(d), () => FreelanceWeek(freelanceWeekOf(d)));
    final targeted = <(Txn, DateTime)>[];
    final arrears = <(Txn, DateTime)>[];
    final loose = <(Txn, int)>[];
    final shares = freelanceShares();
    for (final d in debts.where((d) => d.direction == DebtDirection.iOwe && d.person == who)) {
      final list = txnsOfDebt(d.id);
      for (final t in list) {
        if (isFreelanceHeld(d, t)) at(t.date).held += t.amount;
      }
      final pays = list.where((t) => t.kind == d.paymentKind).toList()..sort((a, b) => a.date.compareTo(b.date));
      for (final t in pays) {
        if (t.id.contains('-flr')) {
          at(t.date).settled += t.amount;
        } else if (_weekTag.firstMatch(t.id) case final m?) {
          final day = DateTime.parse(m.group(2)!);
          (m.group(1) == 'wk' ? targeted : arrears).add((t, freelanceWeekOf(day)));
        } else if (shares[t.id] case final share?) {
          loose.add((t, share));
        }
      }
    }
    for (final (_, w) in [...targeted, ...arrears]) {
      at(w);
    }
    final list = weeks.values.toList()..sort((a, b) => a.start.compareTo(b.start));
    // A week's payment goes to that week first, then to the weeks before it (the latest first).
    for (final (t, w) in targeted) {
      var left = t.amount;
      final own = list.firstWhere((x) => x.start == w);
      own.paid += t.amount;
      for (final x in list.reversed.where((x) => !x.start.isAfter(w))) {
        if (left == 0) break;
        final take = left.clamp(0, x.left > 0 ? x.left : 0);
        x.applyPayment(t, take);
        left -= take;
      }
      own.applyPayment(t, left); // above everything owed: they now owe me
    }
    // Arrears go to the weeks before, the oldest first.
    for (final (t, w) in arrears) {
      var left = t.amount;
      list.firstWhere((x) => x.start == w).paid += t.amount;
      for (final x in list.where((x) => x.start.isBefore(w))) {
        if (left == 0) break;
        final take = left.clamp(0, x.left > 0 ? x.left : 0);
        x.applyPayment(t, take);
        left -= take;
      }
      if (left > 0) list.lastWhere((x) => !x.start.isAfter(w)).applyPayment(t, left);
    }
    // Older payments (made before weeks existed): the oldest weeks first.
    for (final (t, amount) in loose) {
      var left = amount;
      final w = freelanceWeekOf(t.date);
      at(t.date).paid += amount;
      for (final x in list.where((x) => !x.start.isAfter(w))) {
        if (left == 0) break;
        final take = left.clamp(0, x.left > 0 ? x.left : 0);
        x.applyPayment(t, take);
        left -= take;
      }
      if (left > 0) {
        list.where((x) => !x.start.isAfter(w)).lastOrNull?.applyPayment(t, left);
      }
    }
    return list;
  }

  /// Pays the weekly party: [week] pays that week (the rest, if any, goes to
  /// the weeks before it, the latest first); [arrearsBefore] pays the weeks
  /// before that week, the oldest first.
  Future<String?> payFreelanceWeek(
    int amount,
    String accountId,
    DateTime date, {
    DateTime? week,
    DateTime? arrearsBefore,
    String? cost,
    bool? fee,
  }) async {
    final who = freelanceWeekly;
    if (who.isEmpty || amount <= 0) return null;
    final d = _freelanceDebt() ?? personDebt(who);
    if (d == null) return null;
    final tag = arrearsBefore != null
        ? 'ar${_ymd(freelanceWeekOf(arrearsBefore))}'
        : 'wk${_ymd(freelanceWeekOf(week ?? date))}';
    final txnId = 'pay-${d.id}-$tag-${cost != null ? 'cost' : ''}${newId().substring(0, 8)}';
    await saveTxn(
      fee: fee,
      Txn(
        id: txnId,
        kind: d.paymentKind,
        amount: amount,
        accountId: accountId,
        date: DateTime(date.year, date.month, date.day),
        note: cost != null
            ? 'منصرف العمل الحر · $cost'
            : arrearsBefore != null
            ? 'سداد العمل الحر · متأخرات قبل ${formatShortDate(freelanceWeekOf(arrearsBefore))}'
            : 'سداد العمل الحر · أسبوع ${formatShortDate(freelanceWeekOf(week ?? date))}',
        debtId: d.id,
      ),
    );
    return txnId;
  }

  /// A freelance expense of the week not tied to a session (a thing bought for
  /// the work): paid from [accountId], it comes off what the weekly party is owed for the week.
  /// It is written on the work day of [date] (a Saturday before 4 am is still the Friday before).
  /// [date] with its hour is the expense's time (it places it among the trips).
  Future<void> addFreelanceCost(String name, int amount, String accountId, DateTime date) async {
    final id = await payFreelanceWeek(amount, accountId, freelanceWorkDay(date), cost: name);
    if (id != null) await setPref('cost_at_$id', date.toIso8601String());
  }

  /// When a freelance expense was (set by hand, else when it was recorded).
  DateTime costTime(Txn c) => DateTime.tryParse(prefs['cost_at_${c.id}'] ?? '') ?? c.createdAt ?? c.date;

  static bool isFreelanceCost(Txn t) => t.id.contains(RegExp(r'-(wk|ar)\d{8}-cost'));

  /// The week's freelance expenses (of the week of [week]) recorded before [before] (all of them when null).
  int freelanceWeekCosts(DateTime week, {DateTime? before}) =>
      freelanceWeekCostList(week, before: before).fold(0, (a, t) => a + t.amount);

  /// Paid to the weekly party for [week] (chosen as its week when paying), up
  /// to [before]: it comes off the week's running total at its time, like an expense.
  List<Txn> freelanceWeekPaidList(DateTime week, {DateTime? before}) {
    final ymd = _ymd(freelanceWeekOf(week));
    return txns
        .where(
          (t) =>
              t.id.startsWith('pay-') &&
              t.id.contains('-wk$ymd-') &&
              !isFreelanceCost(t) &&
              (before == null || costTime(t).isBefore(before)),
        )
        .toList()
      ..sort((a, b) => costTime(a).compareTo(costTime(b)));
  }

  /// The week a payment is for (from its id), else its date's.
  static DateTime paymentWeek(Txn t) {
    final m = RegExp(r'-wk(\d{4})(\d{2})(\d{2})-').firstMatch(t.id);
    return m == null
        ? freelanceWeekOf(t.date)
        : freelanceWeekOf(DateTime(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!)));
  }

  int freelanceWeekPaid(DateTime week, {DateTime? before}) =>
      freelanceWeekPaidList(week, before: before).fold(0, (a, t) => a + t.amount);

  /// Moves a payment to another week (this one or the one before): the same
  /// amount, account, day and time, under the other week.
  Future<void> movePaymentToWeek(Txn p, DateTime week) async {
    final at = costTime(p);
    final fee = hasFee(p.id);
    await deleteTxn(p.id);
    final id = await payFreelanceWeek(p.amount, p.accountId, p.date, week: week, fee: fee);
    if (id != null) await setPref('cost_at_$id', at.toIso8601String());
  }

  /// The expenses themselves, oldest first.
  List<Txn> freelanceWeekCostList(DateTime week, {DateTime? before}) {
    final w = freelanceWeekOf(week);
    return txns
        .where((t) => isFreelanceCost(t) && costWeek(t) == w && (before == null || costTime(t).isBefore(before)))
        .toList()
      ..sort((a, b) => costTime(a).compareTo(costTime(b)));
  }

  /// Changes a freelance expense: its item, amount, account and time (its week stays).
  Future<void> editFreelanceCost(Txn c, String name, int amount, String accountId, {DateTime? at}) async {
    if (at != null) await setPref('cost_at_${c.id}', at.toIso8601String());
    final day = at == null ? c.date : freelanceWorkDay(at);
    await saveTxn(
      Txn(
        spaceId: c.spaceId,
        id: c.id,
        kind: c.kind,
        amount: amount,
        accountId: accountId,
        categoryId: c.categoryId,
        date: day,
        note: 'منصرف العمل الحر · $name',
        debtId: c.debtId,
        createdAt: c.createdAt,
        forMonth: c.forMonth,
      ),
    );
  }

  /// Payments to the weekly party recorded in the week of [week] (not its
  /// expenses): for that week, or arrears of the weeks before it. Newest first.
  List<Txn> freelanceWeekPayments(DateTime week) {
    final ymd = _ymd(freelanceWeekOf(week));
    return txns
        .where(
          (t) =>
              t.id.startsWith('pay-') &&
              (t.id.contains('-wk$ymd-') || t.id.contains('-ar$ymd-')) &&
              !isFreelanceCost(t),
        )
        .toList()
      ..sort((a, b) => (b.createdAt ?? b.date).compareTo(a.createdAt ?? a.date));
  }

  /// A payment of the arrears of the weeks before (not of one week).
  static bool isArrearsPayment(Txn t) => RegExp(r'-ar\d{8}-').hasMatch(t.id);

  /// The item name of a freelance expense (from its note).
  static String costName(Txn t) => t.note.replaceFirst('منصرف العمل الحر · ', '');

  /// The week a freelance expense is for: the one in its id, else its date's.
  static DateTime costWeek(Txn t) {
    final m = RegExp(r'-(?:wk|ar)(\d{4})(\d{2})(\d{2})-cost').firstMatch(t.id);
    return m == null
        ? freelanceWeekOf(t.date)
        : freelanceWeekOf(DateTime(int.parse(m[1]!), int.parse(m[2]!), int.parse(m[3]!)));
  }

  /// The latest debt of the weekly party that holds freelance money.
  /// The debt the weekly party's payments go to.
  Debt? get freelanceWeeklyDebt => freelanceWeekly.isEmpty ? null : _freelanceDebt() ?? personDebt(freelanceWeekly);

  Debt? _freelanceDebt() {
    for (final r in freelanceReceipts) {
      final d = debt(r.firstDebtId);
      if (d != null) return d;
    }
    return null;
  }

  /// Every income of mine from the freelance work: a receipt's or a trip's
  /// whatever category it was saved in, and what was added in its category.
  /// The app's reports and the trips' report both count these.
  List<Txn> get freelanceIncome {
    final cat = freelanceIncomeCategory;
    return [
      for (final t in txns)
        if (t.kind == TxnKind.income && (t.id.startsWith('fl-') || cat != null && t.categoryId == cat)) t,
    ];
  }

  String? get freelanceIncomeCategory {
    for (final t in txns) {
      if (t.id.startsWith('fl-') && t.kind == TxnKind.income && category(t.categoryId) != null) return t.categoryId;
    }
    // All of them, also when the category is hidden from pickers on this phone.
    final inc = categories.where((c) => c.kind == TxnKind.income);
    return (inc.where((c) => c.icon == 'freelance').firstOrNull ?? inc.where((c) => c.name.contains('حر')).firstOrNull)
        ?.id;
  }

  /// Adds [amount] to what is owed to [name] (one debt per person, reopened
  /// when needed); the money arrives in [accountId]. Ids end with [tag].
  /// Returns the debt.
  Future<Debt> holdFor(String name, int amount, String accountId, DateTime day, String tag, String note) async {
    final d = personDebt(name);
    if (d != null) {
      await addToDebt(d, amount, accountId, day, note, id: 'add-${d.id}-$tag');
      return debt(d.id)!;
    }
    final nd = Debt(
      id: newId(),
      direction: DebtDirection.iOwe,
      person: name,
      amount: amount,
      mode: DebtMode.lump,
      startDate: day,
      note: note,
    );
    await saveDebt(nd, const [], accountId: accountId, openingId: 'open-${nd.id}-$tag');
    return debt(nd.id)!;
  }

  /// Money that passes through: it arrives in [inAccount] for [name] and is
  /// paid to them at once from [outAccount] (a debt opened and settled).
  Future<void> passThrough(
    String name,
    int amount,
    String inAccount,
    String outAccount,
    DateTime day,
    String tag,
    String note, {
    List<int> transfers = const [],
    String? sentAccount,
    List<int> sent = const [],
  }) async {
    final d = await holdFor(name, amount, inAccount, day, tag, note);
    final part = sentAccount == null ? 0 : sent.fold(0, (a, b) => a + b);
    Txn pay(String id, int value, String account) =>
        Txn(id: id, kind: d.paymentKind, amount: value, accountId: account, date: day, note: note, debtId: d.id);
    await _payOut(pay('pay-${d.id}-$tag', amount - part, outAccount), transfers);
    if (part > 0) await _payOut(pay(_sentPayId(d.id, tag), part, sentAccount!), sent);
  }

  /// The id of the part of a payment that was sent from a second account.
  static String _sentPayId(String? debtId, String tag) => 'pay-s$debtId-$tag';

  Future<void> _payOut(Txn pay, List<int> transfers) async {
    final outAccount = pay.accountId;
    // Paid from a bank: a transfer fee for each of [transfers] (one per person paid).
    final fees = [for (final a in transfers) sendFeeFor(outAccount, a) ?? 0].fold(0, (a, b) => a + b);
    await saveTxn(pay, fee: fees > 0 ? true : null);
    final feeTxn = txns.where((x) => x.id == 'fee-${pay.id}').firstOrNull;
    if (feeTxn != null && fees > 0 && feeTxn.amount != fees) {
      await saveTxn(
        Txn(
          id: feeTxn.id,
          kind: TxnKind.expense,
          amount: fees,
          accountId: feeTxn.accountId,
          categoryId: feeTxn.categoryId,
          date: feeTxn.date,
          note: transfers.length > 1 ? 'رسوم تحويل (${transfers.length})' : feeTxn.note,
        ),
      );
    }
  }

  /// Undoes one addition made by [holdFor] (and its payment, if any).
  Future<void> releaseHold(Txn added, [Txn? payment]) async {
    if (payment != null) await deleteTxn(payment.id);
    final d = debt(added.debtId);
    if (d == null) return deleteTxn(added.id);
    final paid = paidOf(d);
    if (d.amount <= added.amount && paid == 0) return deleteDebt(d.id);
    // Payments already made stay; the total never drops below them.
    final left = d.amount - added.amount;
    await removeDebtIncrease(d, added, amount: left < paid ? paid : left);
  }

  /// Records (or replaces) a receipt. [first] is held for [firstName] and paid
  /// weekly; [second] is paid now to [secondName] from [secondAccountId].
  /// Returns the receipt's key.
  Future<String> saveFreelance({
    String? id,
    required int total,
    required String accountId,
    required String incomeCategoryId,
    required DateTime date,
    String note = '',
    int first = 0,
    String firstName = '',
    int second = 0,
    String secondName = '',
    String? secondAccountId,
    bool receivedByFirst = false,
  }) async {
    // An edit replaces the old records (deleted rows can't be reused by id).
    if (id != null) await deleteFreelance(id);
    final key = newId();
    // The hour picked is kept with the day (shown and ordering the records).
    final day = date;
    final mine = total - first - second;
    if (receivedByFirst) {
      await _savedWithFirst(
        key,
        day,
        accountId,
        incomeCategoryId,
        note,
        mine,
        first,
        firstName.trim(),
        second,
        secondName.trim(),
        secondAccountId ?? accountId,
      );
      return key;
    }
    if (mine > 0) {
      await saveTxn(
        Txn(
          id: 'fl-$key',
          kind: TxnKind.income,
          amount: mine,
          accountId: accountId,
          categoryId: incomeCategoryId,
          date: day,
          note: note,
        ),
      );
    }
    final from = 'من استلام ${formatShortDate(day)}';
    if (first > 0 && firstName.trim().isNotEmpty) {
      await holdFor(firstName.trim(), first, accountId, day, 'fl-$key', from);
    }
    if (second > 0 && secondName.trim().isNotEmpty) {
      await passThrough(secondName.trim(), second, accountId, secondAccountId ?? accountId, day, 'fl2-$key', from);
    }
    return key;
  }

  /// The first party has the whole amount: my share and their part are
  /// settled against what I owe them in [accountId] (it nets to zero there),
  /// and what I paid the second party from [secondAccountId] is charged to
  /// them too.
  Future<void> _savedWithFirst(
    String key,
    DateTime day,
    String accountId,
    String incomeCategoryId,
    String note,
    int mine,
    int first,
    String firstName,
    int second,
    String secondName,
    String secondAccountId,
  ) async {
    final from = 'استلمه $firstName ${formatShortDate(day)}';
    if (mine > 0) {
      await saveTxn(
        Txn(
          id: 'fl-$key',
          kind: TxnKind.income,
          amount: mine,
          accountId: accountId,
          categoryId: incomeCategoryId,
          date: day,
          note: note.isEmpty ? from : note,
        ),
      );
    }
    var d = personDebt(firstName);
    if (first > 0) {
      d = await holdFor(firstName, first, accountId, day, 'fl-$key', from);
    }
    if (d == null) throw StateError('no debt for $firstName');
    if (mine + first > 0) {
      await saveTxn(
        Txn(
          id: 'pay-${d.id}-flr-$key',
          kind: d.paymentKind,
          amount: mine + first,
          accountId: accountId,
          date: day,
          note: 'حصتي عند $firstName',
          debtId: d.id,
        ),
      );
    }
    if (second > 0) {
      await saveTxn(
        Txn(
          id: 'pay-${d.id}-flr2-$key',
          kind: d.paymentKind,
          amount: second,
          accountId: secondAccountId,
          date: day,
          note: secondName,
          debtId: d.id,
        ),
      );
    }
  }

  Future<void> deleteFreelance(String id) async {
    final r = freelanceReceipts.where((x) => x.id == id).firstOrNull;
    if (r == null) return;
    if (r.settle != null) await deleteTxn(r.settle!.id);
    if (r.secondSettle != null) await deleteTxn(r.secondSettle!.id);
    if (r.first != null) await releaseHold(r.first!);
    for (final p in r.secondPays) {
      if (p.id == _sentPayId(p.debtId, 'fl2-${r.id}')) await deleteTxn(p.id);
    }
    if (r.secondIns.length > 1) {
      for (final t in r.secondIns) {
        await releaseHold(t, r.secondPays.where((p) => p.id == 'pay-${t.debtId}-fl2-${r.id}').firstOrNull);
      }
    } else if (r.secondIn != null) {
      await releaseHold(r.secondIn!, r.secondPay);
    } else if (r.secondPay != null) {
      await deleteTxn(r.secondPay!.id);
    }
    if (r.legacySecond != null) await deleteTxn(r.legacySecond!.id);
    if (r.income != null) await deleteTxn(r.income!.id);
  }

  /// Records a trip's money as one receipt and returns its key:
  /// [mine] (the delivery) is my income, each of [seconds] (specialists paid
  /// on the spot) arrives and is paid at once ([sent] of it, one per transfer,
  /// from [sentAccountId]), and [owed] is added to what I
  /// owe [weeklyName] (below zero: they hold my money, so it is taken off).
  Future<String> saveTripReceipt({
    required int mine,
    required int owed,
    required List<(String, int)> seconds,
    required String weeklyName,
    required String accountId,
    required String incomeCategoryId,
    required DateTime date,
    required String note,
    String? payAccountId,
    String? key,
    List<int> transfers = const [],
    String? sentAccountId,
    List<int> sent = const [],
  }) async {
    key ??= newId();
    final day = DateTime(date.year, date.month, date.day);
    if (mine > 0) {
      await saveTxn(
        Txn(
          id: 'fl-$key',
          kind: TxnKind.income,
          amount: mine,
          accountId: accountId,
          categoryId: incomeCategoryId,
          date: day,
          note: note,
        ),
      );
    }
    final from = '$note · ${formatShortDate(day)}';
    if (owed > 0) {
      await holdFor(weeklyName, owed, accountId, day, 'fl-$key', from);
    } else if (owed < 0) {
      // No debt to them yet (a debt can't start at zero): it starts with this
      // amount and the payment takes it back as well.
      var extra = 0;
      var d = personDebt(weeklyName);
      if (d == null) {
        d = await holdFor(weeklyName, -owed, accountId, day, 'fl-$key', from);
        extra = -owed;
      }
      await saveTxn(
        Txn(
          id: 'pay-${d.id}-flr-$key',
          kind: d.paymentKind,
          amount: -owed + extra,
          accountId: accountId,
          date: day,
          note: '$note: الباقي لي عند $weeklyName',
          debtId: d.id,
        ),
      );
    }
    // One debt per person: the same specialist twice is one payment.
    final byName = <String, int>{};
    for (final (n, a) in seconds) {
      if (n.trim().isNotEmpty && a > 0) byName[n.trim()] = (byName[n.trim()] ?? 0) + a;
    }
    for (final e in byName.entries) {
      // Paid out from where I paid them (often cash), not always the account the money came to.
      await passThrough(
        e.key,
        e.value,
        accountId,
        payAccountId ?? accountId,
        day,
        'fl2-$key',
        from,
        transfers: byName.length == 1 ? transfers : const [],
        sentAccount: byName.length == 1 ? sentAccountId : null,
        sent: sent,
      );
    }
    return key;
  }

  /// Pays the weekly party, the latest week first.
  Future<void> payFreelanceWeekly(int amount, String accountId, DateTime date) {
    final open = freelanceWeeks().where((w) => w.left > 0).toList();
    return payFreelanceWeek(amount, accountId, date, week: open.isEmpty ? date : open.last.start);
  }
}
