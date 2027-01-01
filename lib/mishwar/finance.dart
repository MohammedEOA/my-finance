import '../data/models.dart';
import '../state/app_state.dart';
import '../state/freelance.dart';
import '../util/format.dart';
import 'messages.dart';
import 'models.dart';
import 'store.dart';

/// A trip's money in the freelance records («العمل الحر»).
///
/// At «وصلت»: the delivery price is my income; a specialist paid now is a
/// second party («الجهة الثانية») paid at once; a specialist left on the
/// account and the rest of what was collected are added to what I owe the
/// weekly party, paid weekly. Recorded in the personal space only.
extension TripMoney on AppState {
  /// The weekly party the rest of a trip is owed to.
  String get tripWeeklyName => freelanceWeekly.isNotEmpty ? freelanceWeekly : 'العمل الحر';

  /// Trips are recorded in the personal space (the family never sees them).
  Future<void> toPersonalSpace() async {
    final p = spaces.where((x) => !x.isFamily).firstOrNull;
    if (p != null && p.id != currentSpaceId) await switchSpace(p.id);
  }

  /// What is owed to the weekly party now, in the personal space.
  Future<int> tripOwedNow() async {
    await toPersonalSpace();
    return freelanceOwed;
  }

  /// Records [t] and returns the receipt key.
  /// [payAccountId]: where the specialists paid now were paid from (the same account when null).
  ///
  /// The key starts with the trip's own, so a press of «وصلت» that was cut
  /// short (the app closed between two records) is redone whole, never twice.
  Future<String> recordTrip(Trip t, String accountId, {DateTime? at, String? payAccountId}) async {
    await toPersonalSpace();
    final cat = freelanceIncomeCategory ?? categoriesOf(TxnKind.income).firstOrNull?.id;
    final base = TripMoney.tripReceiptKey(t);
    // Whatever an earlier press wrote (finished or cut short) goes first. Its
    // ids can't be written again once deleted, so each press adds a few digits.
    for (final r in freelanceReceipts.where((r) => r.id.startsWith(base)).toList()) {
      await deleteFreelance(r.id);
    }
    // Part of it sent by transfer from another account.
    final from = payAccountId ?? accountId;
    final sentFrom = t.sentAccountId;
    final split = sentFrom != null && sentFrom != from && t.sentNow > 0 && t.sentNow < t.paidNow;
    return saveTripReceipt(
      key: '$base${newId().substring(0, 6)}',
      // «مندوب» and the fixed extra are mine; the extra is kept from the session.
      mine: t.fees + t.rates.bonus,
      owed: t.owed,
      // The specialists paid now are one party in the records: «مختصين».
      seconds: [if (t.paidNow > 0) ('مختصين', t.paidNow)],
      weeklyName: tripWeeklyName,
      accountId: accountId,
      payAccountId: payAccountId,
      // Each specialist paid now is a transfer of their own (a fee each from a bank).
      transfers: [
        for (final x in t.specs)
          if (x.nowPart - (split ? x.sentPart : 0) case final a when a > 0) a,
      ],
      sentAccountId: split ? sentFrom : null,
      sent: [
        if (split)
          for (final x in t.specs)
            if (x.sentPart > 0) x.sentPart,
      ],
      incomeCategoryId: cat ?? '',
      date: freelanceWorkDay(at ?? DateTime.now()),
      note: '$tripNotePrefix${t.no}',
    );
  }

  /// The part of [t]'s cash that went to another account: a transfer to it
  /// from the account the receipt was recorded in, so both balances are right.
  Future<void> recordSplit(Trip t, String accountId, {DateTime? at}) async {
    t.splitTxnId = '';
    final to = t.splitAccountId;
    if (t.split <= 0 || to == null || to == accountId || t.split >= t.collected) return;
    final day = freelanceWorkDay(at ?? DateTime.now());
    final id = 'fls-${newId()}';
    await saveTxn(
      Txn(
        id: id,
        kind: TxnKind.transfer,
        amount: t.split,
        accountId: accountId,
        toAccountId: to,
        date: DateTime(day.year, day.month, day.day),
        note: 'جزء من كاش $tripNotePrefix${t.no}',
      ),
      fee: false,
    );
    t.splitTxnId = id;
  }

  /// The receipt key of a trip: its id in hex (receipt keys are hex).
  static String tripReceiptKey(Trip t) => RegExp(r'^[0-9a-f]+$').hasMatch(t.id)
      ? t.id
      : t.id.codeUnits.map((c) => c.toRadixString(16).padLeft(4, '0')).join();

  /// The freelance week of a moment (Saturday 4 am to Saturday 4 am).
  static DateTime weekOfMoment(DateTime d) => freelanceWeekOf(freelanceWorkDay(d));

  /// Expenses already counted this week. The current trip's charges are
  /// subtracted separately, including when the user retries saving the trip.
  int tripCostsBefore(Trip t, DateTime at) {
    final ownCharges = {for (final charge in t.charges) charge.txnId};
    return freelanceWeekCostList(
          TripMoney.weekOfMoment(at),
          before: at,
        ).where((cost) => !ownCharges.contains(cost.id)).fold(0, (total, cost) => total + cost.amount) +
        // Paid for the week before this moment comes off like an expense.
        freelanceWeekPaid(TripMoney.weekOfMoment(at), before: at) -
        manualWeeklyBefore(TripMoney.weekOfMoment(at), at);
  }

  /// What a receipt typed by hand (not a trip's) added to the weekly party's
  /// account: their part, or (they got the money) less what they owe me.
  int weeklyPartOf(FreelanceReceipt r) {
    if (r.fromTrip || debt(r.firstDebtId)?.person != tripWeeklyName) return 0;
    return r.receivedByFirst ? -(r.mine + r.secondPart) : r.firstPart;
  }

  /// The week's account with the weekly party, line by line, from the same
  /// numbers as «تمام الأسبوع» (so the card and the copied text agree).
  WeekAccount weekAccount(MishwarStore store, DateTime week) {
    final trips = [
      for (final t in store.finished)
        if (t.doneAt != null && freelanceWeekOf(freelanceWorkDay(t.doneAt!)) == week) t,
    ];
    final manual = [
      for (final r in freelanceReceipts)
        if (!r.fromTrip && weekOfMoment(r.when) == week) r,
    ];
    final w = store.weekTrips(week);
    int tSum(int Function(Trip) f) => trips.fold(0, (a, t) => a + f(t));
    int mSum(int Function(FreelanceReceipt) f) => manual.fold(0, (a, r) => a + f(r));
    final payments = freelanceWeekPayments(week);
    return WeekAccount(
      fromTrips: tSum((t) => t.collected + t.transferred),
      fromOthers: mSum((r) => r.total),
      byMe: tSum((t) => t.collected) + mSum((r) => r.receivedByFirst ? 0 : r.total),
      byHim: tSum((t) => t.transferred) + mSum((r) => r.receivedByFirst ? r.total : 0),
      mine: tSum((t) => t.fees) + mSum((r) => r.mine),
      his: tSum((t) => t.collected + t.transferred - t.paidNow - t.fees) + mSum((r) => r.firstPart),
      specialists: tSum((t) => t.paidNow) + mSum((r) => r.secondPart),
      costs: freelanceWeekCosts(week),
      sessions: w.sessions,
      withBonus: w.withBonus,
      bonus: w.bonus,
      due: w.total + mSum(weeklyPartOf) - freelanceWeekCosts(week) - w.bonus * w.withBonus,
      paid: payments.where((p) => !Freelance.isArrearsPayment(p)).fold(0, (a, p) => a + p.amount),
      paidArrears: payments.where(Freelance.isArrearsPayment).fold(0, (a, p) => a + p.amount),
    );
  }

  /// The weekly party's parts of receipts typed by hand in [week] before [before].
  int manualWeeklyBefore(DateTime week, DateTime before, {String? except}) => freelanceReceipts
      .where((r) => r.id != except && weekOfMoment(r.when) == week && r.when.isBefore(before))
      .fold(0, (a, r) => a + weeklyPartOf(r));

  /// The week's total before [at] (trips, less expenses, with receipts typed
  /// by hand), for the message of a receipt typed by hand.
  int weekRunningBefore(MishwarStore store, DateTime at, {String? except}) {
    final week = weekOfMoment(at);
    return store.weekTotalBefore(at, weekOfMoment) -
        freelanceWeekCosts(week, before: at) -
        freelanceWeekPaid(week, before: at) +
        manualWeeklyBefore(week, at, except: except);
  }

  /// Rebuilds the message against the trips and expenses still in the register.
  String tripWeekMessage(MishwarStore store, Trip t) {
    if (!t.done) return '';
    final at = t.doneAt ?? t.createdAt;
    return weekMessage(t, previous: store.weekBefore(t, weekOfMoment, at: at) - tripCostsBefore(t, at));
  }

  /// The session's fees of [t], each paid from its account: they come off what
  /// the weekly party is owed for the week, like a freelance expense.
  Future<void> recordCharges(Trip t, {DateTime? at}) async {
    final when = at ?? DateTime.now();
    for (final c in t.charges.where((c) => c.amount > 0 && c.accountId.isNotEmpty && c.txnId.isEmpty)) {
      final id = await payFreelanceWeek(
        c.amount,
        c.accountId,
        freelanceWorkDay(when),
        cost: '${c.name} · $tripNotePrefix${t.no}',
      );
      if (id != null) {
        c.txnId = id;
        await setPref('cost_at_$id', when.toIso8601String());
      }
    }
  }

  /// Opens a finished trip for editing. Its records stay until it is saved
  /// again (they are replaced then) or deleted, so leaving without saving loses
  /// nothing. Also keeps the specialist payout account of trips recorded before
  /// it was stored on the trip.
  Future<void> reopenTrip(MishwarStore store, Trip t) async {
    await toPersonalSpace();
    if (t.fin.isNotEmpty) {
      t.payAccountId ??= freelanceReceipts.where((receipt) => receipt.id == t.fin).firstOrNull?.secondAccountId;
    }
    await store.reopen(t);
  }

  /// Opened again after it was recorded: its records are still in the register.
  static bool isReopened(Trip t) => !t.done && (t.fin.isNotEmpty || t.charges.any((c) => c.txnId.isNotEmpty));

  /// The accounts [t]'s records touch, to check against closed months.
  static List<String?> accountsOf(Trip t) => [
    t.accountId,
    t.payAccountId,
    if (t.sentNow > 0) t.sentAccountId,
    if (t.splitTxnId.isNotEmpty) t.splitAccountId,
    for (final c in t.charges)
      if (c.txnId.isNotEmpty) c.accountId,
  ];

  /// Removes what [t] recorded (before saving it again or deleting it).
  Future<void> unrecordTrip(Trip t) async {
    await toPersonalSpace();
    if (t.splitTxnId.isNotEmpty) {
      if (txns.any((x) => x.id == t.splitTxnId)) await deleteTxn(t.splitTxnId);
      t.splitTxnId = '';
    }
    for (final c in t.charges.where((c) => c.txnId.isNotEmpty)) {
      if (txns.any((x) => x.id == c.txnId)) await deleteTxn(c.txnId);
      c.txnId = '';
    }
    if (t.fin.isEmpty) return;
    await deleteFreelance(t.fin);
  }
}

/// The freelance income of a period, as the app's reports count it.
/// [trips]: recorded from trips; [others]: receipts and incomes without a trip.
typedef FreelanceIncomeSum = ({int trips, int others});

extension TripIncome on AppState {
  /// Income dated from the day of [from] to the day before [to].
  FreelanceIncomeSum freelanceIncomeIn(DateTime from, DateTime to) {
    final a = DateTime(from.year, from.month, from.day), b = DateTime(to.year, to.month, to.day);
    var trips = 0, others = 0;
    for (final t in freelanceIncome) {
      if (t.date.isBefore(a) || !t.date.isBefore(b)) continue;
      t.id.startsWith('fl-') && t.note.startsWith(tripNotePrefix) ? trips += t.amount : others += t.amount;
    }
    return (trips: trips, others: others);
  }
}

/// Checks each finished trip against what is in the freelance records.
extension TripCheck on AppState {
  /// Trips of [list] whose freelance record is gone or no longer matches, with why.
  List<(Trip, String)> tripMismatches(Iterable<Trip> list) {
    final byId = {for (final r in freelanceReceipts) r.id: r};
    final out = <(Trip, String)>[];
    for (final t in list) {
      if (!t.done || t.fin.isEmpty) continue;
      final r = byId[t.fin];
      if (r == null) {
        out.add((t, 'سجلّه في العمل الحر محذوف'));
      } else if (r.mine != t.fees + t.rates.bonus) {
        out.add((t, 'دخلك المسجّل ${formatMoney(r.mine)} بدل ${formatMoney(t.fees + t.rates.bonus)}'));
      } else if (r.secondPart != t.paidNow) {
        out.add((t, 'المدفوع للمختصين المسجّل ${formatMoney(r.secondPart)} بدل ${formatMoney(t.paidNow)}'));
      } else if (t.owed >= 0 && r.firstPart != t.owed) {
        out.add((t, 'المضاف للعمل الحر ${formatMoney(r.firstPart)} بدل ${formatMoney(t.owed)}'));
      }
    }
    return out;
  }
}

/// One week's account with the weekly party (see [TripMoney.weekAccount]).
class WeekAccount {
  final int fromTrips, fromOthers, byMe, byHim, mine, his, specialists, costs;
  final int sessions, withBonus, bonus;

  /// What the week owes him after expenses and the fixed extras (as in «تمام الأسبوع»).
  final int due;

  /// Paid for this week, and paid this week for the weeks before.
  final int paid, paidArrears;
  const WeekAccount({
    required this.fromTrips,
    required this.fromOthers,
    required this.byMe,
    required this.byHim,
    required this.mine,
    required this.his,
    required this.specialists,
    required this.costs,
    required this.sessions,
    required this.withBonus,
    required this.bonus,
    required this.due,
    required this.paid,
    required this.paidArrears,
  });

  int get received => fromTrips + fromOthers;
  int get left => due - paid;
}
