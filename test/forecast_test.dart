import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:my_finance/data/db.dart';
import 'package:my_finance/data/models.dart';
import 'package:my_finance/state/app_state.dart';
import 'package:my_finance/state/forecast.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  setUpAll(() => initializeDateFormatting('ar'));

  late AppState s;
  setUp(() async {
    await databaseFactoryFfi.deleteDatabase(inMemoryDatabasePath);
    final db = await AppDatabase.open(factory: databaseFactoryFfi, path: inMemoryDatabasePath);
    s = AppState(db);
    await s.load();
  });

  test('income above the historical or manual forecast leaves the forecast intact', () async {
    final now = DateTime(2026, 11, 15);
    final cat = s.categoriesOf(TxnKind.income).first.id;
    for (var i = 0; i <= 3; i++) {
      await s.saveTxn(
        Txn(
          id: 'income-$i',
          kind: TxnKind.income,
          amount: i == 0 ? 620000 : 500000,
          accountId: s.accounts.first.id,
          categoryId: cat,
          date: DateTime(now.year, now.month - i, 10),
        ),
        auto: false,
      );
    }
    PlanLine line() => s.planFor(now, now: now).income.singleWhere((l) => l.categoryId == cat);
    expect((line().expected, line().done, line().left, line().actual), (500000, 620000, 0, 620000));

    await s.setPlanFixed('c:$cat', 550000, month: now, onlyThis: true);
    expect((line().expected, line().done, line().left, line().actual), (550000, 620000, 0, 620000));
  });

  test('the budget of this month and the next: recurring, debts, each category\'s usual, hints', () async {
    final n = DateTime.now();
    final acc = s.accounts.first.id;
    final food = s.categoriesOf(TxnKind.expense).first;
    final salaryCat = s.categoriesOf(TxnKind.income).first.id;
    // 1000 on food in each of the last 3 months, and 200 so far this month.
    for (var k = 1; k <= 3; k++) {
      await s.saveTxn(
        Txn(
          id: 'f$k',
          kind: TxnKind.expense,
          amount: 100000,
          accountId: acc,
          categoryId: food.id,
          date: DateTime(n.year, n.month - k, 10),
        ),
      );
    }
    await s.saveTxn(
      Txn(
        id: 'f0',
        kind: TxnKind.expense,
        amount: 20000,
        accountId: acc,
        categoryId: food.id,
        date: DateTime(n.year, n.month, 1),
      ),
    );
    final last = DateTime(n.year, n.month + 1, 0);
    // On the month's last day the salary is due today: it is recorded at once and,
    // as a salary of the last week, counts for next month. The case is covered elsewhere.
    if (n.day == last.day) return;
    await s.saveRecurring(
      Recurring(
        id: 'sal',
        kind: TxnKind.income,
        amount: 1000000,
        accountId: acc,
        categoryId: salaryCat,
        frequency: Frequency.monthly,
        startDate: last,
        nextDate: last,
        note: 'الراتب',
      ),
    );
    await s.saveDebt(
      Debt(
        id: 'loan',
        direction: DebtDirection.iOwe,
        person: 'خالد',
        amount: 50000,
        mode: DebtMode.lump,
        startDate: n,
        dueDate: DateTime(n.year, n.month + 1, 10),
      ),
      const [],
      accountId: acc,
    );

    final months = s.plans(count: 3);
    final cur = months[0], next = months[1];
    final foodLine = cur.expenses.firstWhere((l) => l.categoryId == food.id);
    expect((foodLine.expected, foodLine.done, foodLine.left, foodLine.basis), (100000, 20000, 80000, 'متوسط'));
    expect(cur.income.firstWhere((l) => l.name == 'الراتب').expected, 1000000);
    expect(cur.debtsOut, isEmpty, reason: 'the loan is due next month');
    expect(cur.endBalance - cur.startBalance, 1000000 - 80000);
    expect(next.debtsOut.single.expected, 50000);
    expect(next.net, 1000000 - 100000 - 50000);
    expect(next.startBalance, cur.endBalance);

    final hints = s.budgetHints(months);
    final tip = hints.firstWhere((h) => h.setLimit != null);
    expect(tip.setLimit, (food.id, 90000), reason: 'the usual less 10%, rounded down to 50');

    // A limit set: the plan follows it.
    await s.saveBudget(Budget(id: 'b', categoryId: food.id, amount: 70000));
    final withLimit = s.planFor(n).expenses.firstWhere((l) => l.categoryId == food.id);
    expect((withLimit.expected, withLimit.basis, withLimit.limit, withLimit.average), (70000, 'حد', 70000, 100000));
  });

  test('an amount set by hand: this month only or every month, and back to the worked-out one', () async {
    final n = DateTime.now();
    final cat = s.categoriesOf(TxnKind.expense).first;
    final key = 'c:${cat.id}';
    // Nothing spent before: the category is not in the plan until set by hand.
    expect(s.planFor(n).expenses.where((l) => l.key == key), isEmpty);
    await s.setPlanFixed(key, 150000, month: n, onlyThis: true);
    final line = s.planFor(n).expenses.firstWhere((l) => l.key == key);
    expect(line.expected, 150000);
    expect(line.basis, 'يدوي');
    expect(s.planFor(DateTime(n.year, n.month + 1)).expenses.where((l) => l.key == key), isEmpty);
    await s.setPlanFixed(key, 90000, month: n);
    expect(s.planFor(DateTime(n.year, n.month + 1)).expenses.firstWhere((l) => l.key == key).expected, 90000);
    expect(
      s.planFor(n).expenses.firstWhere((l) => l.key == key).expected,
      90000,
      reason: 'from this month on replaces the one month',
    );
    // From a later month on: the months before keep theirs.
    await s.setPlanFixed(key, 50000, month: DateTime(n.year, n.month + 2));
    expect(s.planFixed(key, DateTime(n.year, n.month + 1)), 90000);
    expect(s.planFixed(key, DateTime(n.year, n.month + 3)), 50000);
    await s.setPlanFixed(key, null, month: DateTime(n.year, n.month + 2));
    expect(s.planFixed(key, DateTime(n.year, n.month + 1)), 90000);
    expect(s.planFixed(key, DateTime(n.year, n.month + 4)), isNull);
    await s.setPlanFixed(key, null, month: n);
    expect(s.planFor(n).expenses.where((l) => l.key == key), isEmpty);
    expect(s.prefs.keys.where((k) => k.startsWith('plan_')), isEmpty);
    // The end of this month: the balance now plus what is still to come.
    final p = s.planFor(n);
    expect(p.endBalance, p.startBalance + p.incomeLeft - p.expensesLeft - p.debtsOutLeft);
  });

  test('debts: what was paid this month is in the month\'s total, not in what is still to come', () async {
    final n = DateTime.now();
    final acc = s.accounts.first.id;
    await s.saveDebt(
      Debt(id: 'd1', direction: DebtDirection.iOwe, person: 'سعد', amount: 90000, mode: DebtMode.free, startDate: n),
      const [],
      accountId: acc,
    );
    final before = s.planFor(n);
    await s.addPayment(s.debt('d1')!, 10000, acc, n, '');
    final p = s.planFor(n);
    final line = p.debtsOut.firstWhere((l) => l.debtId == 'd1');
    expect(line.done, 10000);
    expect(line.expected, greaterThanOrEqualTo(10000));
    expect(p.outTotal - before.outTotal, 10000, reason: 'the month\'s total counts what was paid');
    expect(p.debtsOutLeft, before.debtsOutLeft, reason: 'paid money already left the balance');
  });

  test('a suggestion: the monthly average since the first record, and last month', () async {
    final n = DateTime(2026, 11, 23);
    final acc = s.accounts.first.id;
    final food = s.categoriesOf(TxnKind.expense).first.id;
    for (final (id, d, a) in [('a', DateTime(2026, 8, 23), 30000), ('b', DateTime(2026, 10, 5), 60000)]) {
      await s.saveTxn(Txn(id: id, kind: TxnKind.expense, amount: a, accountId: acc, categoryId: food, date: d));
    }
    final (avg, last) = s.suggestFor(food, TxnKind.expense, now: n);
    expect(last, 60000);
    expect(avg, closeTo(30000, 500), reason: '900 over 3 months');
  });

  test('a bill paid through its category: nothing left once its expenses cover it', () async {
    final n = DateTime.now();
    final acc = s.accounts.first.id;
    final cat = s.categoriesOf(TxnKind.expense)[3].id;
    // Paid the same way in the months before: the usual is the bill itself.
    for (var k = 1; k <= 3; k++) {
      await s.saveTxn(
        Txn(
          id: 'p$k',
          kind: TxnKind.expense,
          amount: 100000,
          accountId: acc,
          categoryId: cat,
          date: DateTime(n.year, n.month - k, 2),
        ),
      );
    }
    final due = DateTime(n.year, n.month, 1);
    await s.saveRecurring(
      Recurring(
        id: 'b',
        kind: TxnKind.expense,
        amount: 100000,
        accountId: acc,
        categoryId: cat,
        frequency: Frequency.monthly,
        startDate: due,
        nextDate: due,
        confirm: true,
        fromCategory: true,
        note: 'كهرباء',
      ),
    );
    PlanLine line() => s.planFor(n).expenses.firstWhere((l) => l.categoryId == cat);
    expect(line().left, 100000);
    await s.saveTxn(
      Txn(
        id: 'x1',
        kind: TxnKind.expense,
        amount: 60000,
        accountId: acc,
        categoryId: cat,
        date: DateTime(n.year, n.month, 1),
      ),
    );
    expect((line().done, line().left), (60000, 40000));
    await s.saveTxn(
      Txn(
        id: 'x2',
        kind: TxnKind.expense,
        amount: 40000,
        accountId: acc,
        categoryId: cat,
        date: DateTime(n.year, n.month, 1),
      ),
    );
    expect(line().left, 0, reason: 'the bill is paid in full by its category');
    expect(line().expected, 100000);
    // Its next time next month: the whole bill.
    expect(s.planFor(DateTime(n.year, n.month + 1)).expenses.firstWhere((l) => l.categoryId == cat).expected, 100000);
  });

  test('a limit stays the limit: spending above it is over the limit', () async {
    final n = DateTime.now();
    final acc = s.accounts.first.id;
    final food = s.categoriesOf(TxnKind.expense).first;
    await s.saveBudget(Budget(id: 'b', categoryId: food.id, amount: 10000));
    await s.saveTxn(Txn(id: 'x', kind: TxnKind.expense, amount: 15000, accountId: acc, categoryId: food.id, date: n));
    final l = s.planFor(n).expenses.firstWhere((l) => l.categoryId == food.id);
    expect((l.expected, l.done, l.over, l.actual, l.left), (10000, 15000, 5000, 15000, 0));
  });

  test('a part paid from a bill paid through its category stays in the category line', () async {
    final n = DateTime.now();
    final acc = s.accounts.first.id;
    final cat = s.categoriesOf(TxnKind.expense).first.id;
    final due = DateTime(n.year, n.month, 1);
    await s.saveRecurring(
      Recurring(
        id: 'b',
        kind: TxnKind.expense,
        amount: 100000,
        accountId: acc,
        categoryId: cat,
        frequency: Frequency.monthly,
        startDate: due,
        nextDate: due,
        confirm: true,
        fromCategory: true,
        note: 'كهرباء',
      ),
    );
    PlanLine line() => s.planFor(n).expenses.firstWhere((l) => l.categoryId == cat);
    await s.payBillPartly(s.recurring.single, 30000, paidOn: due, accountId: acc);
    expect((line().expected, line().done, line().left), (100000, 30000, 70000));
    await s.saveTxn(Txn(id: 'x', kind: TxnKind.expense, amount: 70000, accountId: acc, categoryId: cat, date: due));
    expect((line().expected, line().done, line().left), (100000, 100000, 0));
  });

  test('trust balances across accounts keep the exact remaining halalas', () async {
    final date = DateTime(2026, 11, 28);
    for (final id in ['a', 'b', 'c']) {
      await s.saveAccount(Account(id: id, name: id, type: AccountType.cash, openingBalance: 0, color: 0));
    }
    const debtId = 'split-trust';
    final debt = Debt(
      id: debtId, direction: DebtDirection.iOwe, person: 'صاحب الأمانة', amount: 2, mode: DebtMode.lump,
      startDate: date, trust: true,
    );
    await s.saveDebt(debt, const []);
    for (final id in ['a', 'b']) {
      await s.saveTxn(Txn(id: 'opening-$id', kind: debt.openingKind, amount: 1, accountId: id, debtId: debtId, date: date));
    }
    await s.addPayment(debt, 1, 'c', date, '', fee: false);
    expect(s.trustHeld(), 1);
    expect(s.trustHeld('a') + s.trustHeld('b') + s.trustHeld('c'), 1);
    expect(s.totalBalance, 1);
  });

  test('a trust (أمانة) is out of the plan; a loan received shows as money in, not income', () async {
    final n = DateTime.now();
    await s.saveAccount(const Account(id: 'cash2', name: 'نقد', type: AccountType.cash, openingBalance: 0, color: 0));
    final bank = s.accounts.firstWhere((a) => a.id != 'cash2').id, cash = 'cash2';
    final start = s.totalBalance;
    await s.saveDebt(
      Debt(
        id: 'amana',
        direction: DebtDirection.iOwe,
        person: 'أبو فهد',
        amount: 300000,
        mode: DebtMode.lump,
        startDate: n,
        dueDate: n,
        trust: true,
      ),
      const [],
      accountId: bank,
    );
    await s.saveDebt(
      Debt(
        id: 'qard',
        direction: DebtDirection.iOwe,
        person: 'خالد',
        amount: 100000,
        mode: DebtMode.lump,
        startDate: n,
      ),
      const [],
      accountId: bank,
    );
    // Half of the trust handed over from another account.
    final amana = s.debt('amana')!;
    await s.saveTxn(
      Txn(id: 'pay-amana-1', kind: amana.paymentKind, amount: 100000, accountId: cash, debtId: 'amana', date: n),
    );
    expect(s.totalBalance, start + 300000);
    expect(s.trustHeld(), 200000);
    expect(s.trustHeld(bank), 200000, reason: 'it came into the bank, less what was handed over from the cash');
    expect(s.trustHeld(cash), 0, reason: 'handed over from the cash: never below nothing');
    expect(
      s.txns.where((t) => t.debtId == 'amana').every((t) => t.kind != TxnKind.income && t.kind != TxnKind.expense),
      isTrue,
      reason: 'no income and no expense from a trust',
    );

    final plan = s.planFor(DateTime(n.year, n.month));
    expect(plan.debtsOut.where((l) => l.debtId == 'amana'), isEmpty, reason: 'the trust is not the month\'s money');
    expect(plan.debtsIn.where((l) => l.debtId == 'amana'), isEmpty);
    final loan = plan.debtsIn.singleWhere((l) => l.key == 'l:qard');
    expect((loan.expected, loan.done, loan.name), (100000, 100000, 'خالد (مستلم كدين)'));
    expect(s.debt('qard')!.trust, isFalse);
    expect(amana.trust, isTrue, reason: 'kept through the database');
    expect(s.monthOutlook().debtsOut, 0, reason: 'its due date does not count in the month');
  });
}
