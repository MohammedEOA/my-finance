import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:my_finance/data/db.dart';
import 'package:my_finance/data/models.dart';
import 'package:my_finance/state/app_state.dart';
import 'package:my_finance/state/freelance.dart';
import 'package:my_finance/ui/freelance_screen.dart' show weekTamam;
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  setUpAll(() => initializeDateFormatting('ar'));

  late AppState s;
  late String bank, cat;
  setUp(() async {
    await databaseFactoryFfi.deleteDatabase(inMemoryDatabasePath);
    final db = await AppDatabase.open(factory: databaseFactoryFfi, path: inMemoryDatabasePath);
    s = AppState(db);
    await s.load();
    bank = s.accounts.first.id;
    cat = s.freelanceIncomeCategory!;
  });

  Future<void> receive(DateTime day, int first) => s.saveFreelance(
    total: first * 2,
    accountId: bank,
    incomeCategoryId: cat,
    date: day,
    first: first,
    firstName: 'المكتب',
  );

  test('a transfer fee for paying the specialist is not counted as paid to them', () async {
    final key = await s.saveFreelance(
      total: 50000,
      accountId: bank,
      incomeCategoryId: cat,
      date: DateTime(2026, 12, 19),
      second: 20000,
      secondName: 'أم علي',
    );
    final pay = s.txns.firstWhere((t) => t.id.startsWith('pay-') && t.id.endsWith('-fl2-$key'));
    await s.saveTxn(
      Txn(
        id: 'fee-${pay.id}',
        kind: TxnKind.expense,
        amount: 115,
        accountId: bank,
        categoryId: s.categoriesOf(TxnKind.expense).first.id,
        date: pay.date,
      ),
    );
    final r = s.freelanceReceipts.firstWhere((r) => r.id == key);
    expect(r.secondPart, 20000);
    expect(r.secondIns, hasLength(1));
  });

  test('a week runs Saturday to Thursday; Friday starts the next one', () {
    final sat = DateTime(2026, 11, 14); // Saturday
    expect(freelanceWeekOf(sat), sat);
    expect(freelanceWeekOf(DateTime(2026, 11, 19, 22)), sat, reason: 'Thursday');
    expect(freelanceWeekOf(DateTime(2026, 11, 20)), sat, reason: 'Friday');
    expect(freelanceWeekOf(DateTime(2026, 11, 21)), DateTime(2026, 11, 21), reason: 'next Saturday');
    expect(freelanceWorkDay(DateTime(2026, 11, 21, 3, 59)), DateTime(2026, 11, 20), reason: 'Saturday 3:59 am');
    expect(freelanceWorkDay(DateTime(2026, 11, 21, 4)), DateTime(2026, 11, 21), reason: 'Saturday 4 am');
    expect(freelanceWeekOf(DateTime(2026, 11, 16)), sat, reason: 'Monday');
  });

  test('each week has its own total; payments by week, arrears or amount', () async {
    final now = DateTime.now();
    final thisWeek = freelanceWeekOf(now);
    final w1 = thisWeek.subtract(const Duration(days: 14)), w2 = thisWeek.subtract(const Duration(days: 7));
    await receive(w1, 10000);
    await receive(w1.add(const Duration(days: 2)), 5000);
    await receive(w2, 20000);
    await receive(thisWeek, 30000);
    var weeks = s.freelanceWeeks();
    expect([for (final w in weeks) w.left], [15000, 20000, 30000]);
    expect(s.freelanceOwed, 65000);

    // Paying this week only touches this week.
    await s.payFreelanceWeek(30000, bank, now, week: thisWeek);
    weeks = s.freelanceWeeks();
    expect([for (final w in weeks) w.left], [15000, 20000, 0]);

    // Arrears before this week: the oldest first.
    await s.payFreelanceWeek(20000, bank, now, arrearsBefore: thisWeek);
    weeks = s.freelanceWeeks();
    expect([for (final w in weeks) w.left], [0, 15000, 0]);

    // An amount for a week that is more than the week: the rest goes to the weeks before it.
    await receive(thisWeek, 4000);
    await s.payFreelanceWeek(10000, bank, now, week: thisWeek);
    weeks = s.freelanceWeeks();
    expect([for (final w in weeks) w.left], [0, 9000, 0]);
    expect(s.freelanceOwed, 9000);
  });

  test('a loan from the same person due in a later month is not freelance money', () async {
    final now = DateTime.now();
    await s.saveDebt(
      Debt(
        id: 'loan',
        direction: DebtDirection.iOwe,
        person: 'المكتب',
        amount: 200000,
        mode: DebtMode.lump,
        startDate: now,
        dueDate: DateTime(now.year, now.month + 2, 1),
      ),
      const [],
      accountId: bank,
    );
    await receive(now, 30000);
    expect(s.debts.where((d) => d.person == 'المكتب'), hasLength(1), reason: 'held on the same debt');
    expect(s.freelanceOwed, 30000);
    final o = s.monthOutlook();
    expect(o.freelanceOut, 30000);
    expect(o.debtsOut, 0, reason: 'the loan is due later');

    // Paying the loan (not from the freelance tab) does not change the weeks.
    await s.addPayment(s.debt('loan')!, 50000, bank, now, 'قسط');
    expect(s.freelanceOwed, 30000);
    await s.payFreelanceWeekly(30000, bank, now);
    expect(s.freelanceOwed, 0);
    expect(s.nonFreelanceLeft()['loan'], 150000);
  });
  test('the part for them of an income from the add screen counts in its week', () async {
    final now = DateTime.now();
    final week = freelanceWeekOf(now);
    await receive(week, 10000);
    final d = s.debts.firstWhere((d) => d.person == 'المكتب');
    await s.addToDebt(d, 37500, bank, week.add(const Duration(days: 2)), '');
    expect(s.freelanceWeeks().last.held, 47500);
    expect(s.freelanceOwed, 47500);
    expect(s.nonFreelanceLeft()[d.id], 0);
    expect(s.freelanceHeldOutsideRecords(week), 37500);
  });
  test('money he received himself: his share is held and given back', () async {
    final week = freelanceWeekOf(DateTime.now());
    await s.saveFreelance(
      total: 45000,
      accountId: bank,
      incomeCategoryId: cat,
      date: week,
      first: 27500,
      firstName: 'المكتب',
      second: 5000,
      secondName: 'مختص',
      receivedByFirst: true,
    );
    final w = s.freelanceWeeks().last;
    final r = s.freelanceReceipts.single;
    expect(r.receivedByFirst, isTrue);
    expect(w.held - r.firstPart, 0, reason: 'nothing held from what I received');
    expect(w.settled - r.firstPart, 17500, reason: 'my share and the second party are owed to me');
    expect(w.due, -17500);
  });

  test('«تمام الأسبوع» adds what is left of the «عمل حر» debt, not the weekly money', () async {
    final now = DateTime.now();
    await receive(now, 30000);
    expect(s.freelanceOtherDebt, 0);
    await s.saveDebt(
      Debt(
        id: 'l',
        direction: DebtDirection.iOwe,
        person: 'عمل حر',
        amount: 70000,
        mode: DebtMode.free,
        startDate: now,
      ),
      const [],
      accountId: bank,
    );
    expect(s.freelanceOwed, 30000);
    expect(s.freelanceOtherDebt, 70000);
    await s.addPayment(s.debt('l')!, 20000, bank, now, 'دفعة');
    expect(s.freelanceOtherDebt, 50000);
  });

  test('a freelance expense of the week comes off what the weekly party is owed for it', () async {
    final now = DateTime.now();
    await receive(freelanceWeekOf(freelanceWorkDay(now)), 30000);
    await s.addFreelanceCost('أكياس', 5000, bank, now);
    expect(s.freelanceWeeks().last.left, 25000);
    expect(s.freelanceWeekCosts(freelanceWorkDay(now)), 5000);
    final t = s.txns.firstWhere(Freelance.isFreelanceCost);
    expect((t.amount, t.accountId, t.note), (5000, bank, 'منصرف العمل الحر · أكياس'));
    expect(s.freelanceWeekCostList(freelanceWorkDay(now)).map(Freelance.costName), ['أكياس']);
    await s.editFreelanceCost(t, 'أكياس كبيرة', 7000, bank);
    final e = s.txns.firstWhere(Freelance.isFreelanceCost);
    expect((e.id, Freelance.costName(e), e.amount), (t.id, 'أكياس كبيرة', 7000));
    expect(s.freelanceWeeks().last.left, 23000);
    // Deleted (undone): the week is owed in full again.
    await s.deleteTxn(t.id);
    expect(s.freelanceWeeks().last.left, 30000);
    expect(s.freelanceWeekCostList(freelanceWorkDay(now)), isEmpty);
  });

  test('an expense carried to a prior week is deducted once from the copied total', () async {
    final old = DateTime(2026, 11, 14);
    final current = DateTime(2026, 11, 21);
    await receive(old, 8000);
    await receive(current, 2000);
    await s.addFreelanceCost('أكياس', 5000, bank, DateTime(2026, 11, 21, 12));

    final [previous, selected] = s.freelanceWeeks();
    expect(previous.left, 5000);
    expect(previous.costCoverage[current], 3000);
    expect(selected.coveredByCost, 2000);
    expect(selected.left, 0);
    final carry = previous.left + (previous.costCoverage[current] ?? 0);
    final message = weekTamam(
      (sessions: 1, total: 2000, bonus: 0, withBonus: 1),
      carry,
      costs: s.freelanceWeekCosts(current),
    );
    expect(message, 'تمام الاسبوع: -30-(0×1)= -30\n-30+80=50');
  });

  test('the copied week has two lines and starts with the net trip total before bonuses', () {
    final trips = (sessions: 2, total: 120000, bonus: 5000, withBonus: 2);
    expect(weekTamam(trips, 30000, costs: 7500), 'تمام الاسبوع: 1125-(50×2)= 1025\n1025+300=1325');
    expect(weekTamam(trips, 30000), 'تمام الاسبوع: 1200-(50×2)= 1100\n1100+300=1400');
  });

  test('an expense on Saturday before 4 am is of the week that ends then', () async {
    final sat = DateTime(2026, 11, 21, 2); // Saturday 2 am
    await receive(DateTime(2026, 11, 14), 30000);
    await s.addFreelanceCost('بنزين', 3000, bank, sat);
    final t = s.txns.firstWhere(Freelance.isFreelanceCost);
    expect(t.date, DateTime(2026, 11, 20));
    expect(s.freelanceWeekCosts(DateTime(2026, 11, 14)), 3000);
    expect(s.freelanceWeekCosts(DateTime(2026, 11, 21)), 0);
  });

  test('a payment of arrears shows in the record of the week it was made in', () async {
    final now = DateTime.now();
    final week = freelanceWeekOf(freelanceWorkDay(now));
    await receive(week.subtract(const Duration(days: 7)), 30000);
    await s.payFreelanceWeek(10000, bank, now, arrearsBefore: week);
    final p = s.freelanceWeekPayments(week).single;
    expect((p.amount, Freelance.isArrearsPayment(p)), (10000, true));
    expect(s.freelanceWeeks().first.left, 20000);
  });

  test('an expense\'s time is set by hand and orders it among the week\'s expenses', () async {
    final w = freelanceWeekOf(freelanceWorkDay(DateTime.now()));
    await receive(w, 30000);
    await s.addFreelanceCost('أ', 1000, bank, w.add(const Duration(days: 1, hours: 20)));
    await s.addFreelanceCost('ب', 2000, bank, w.add(const Duration(days: 1, hours: 10)));
    expect(s.freelanceWeekCostList(w).map(Freelance.costName), ['ب', 'أ']);
    final b = s.freelanceWeekCostList(w).first;
    expect(s.freelanceWeekCosts(w, before: w.add(const Duration(days: 1, hours: 12))), 2000);
    await s.editFreelanceCost(b, 'ب', 2000, bank, at: w.add(const Duration(days: 2, hours: 9)));
    expect(s.freelanceWeekCostList(w).map(Freelance.costName), ['أ', 'ب']);
    expect(s.txns.firstWhere((t) => t.id == b.id).date, w.add(const Duration(days: 2)));
  });
}
