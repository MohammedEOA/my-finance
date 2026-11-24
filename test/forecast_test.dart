import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:my_finance/data/db.dart';
import 'package:my_finance/data/models.dart';
import 'package:my_finance/state/app_state.dart';
import 'package:my_finance/state/forecast.dart';
import 'package:my_finance/state/runway.dart';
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
    // Its next time next month: the whole bill.
    expect(s.planFor(DateTime(n.year, n.month + 1)).expenses.firstWhere((l) => l.categoryId == cat).expected, 100000);
  });

  test(
    'runway: the lowest balance before the salary, from the payments with a day, the usual spending apart',
    () async {
      final n = DateTime.now();
      final today = DateTime(n.year, n.month, n.day);
      DateTime inDays(int k) => DateTime(n.year, n.month, n.day + k);
      final acc = s.accounts.first.id;
      final food = s.categoriesOf(TxnKind.expense).first;
      final salaryCat = s.categoriesOf(TxnKind.income).first.id;
      for (var k = 1; k <= 3; k++) {
        await s.saveTxn(
          Txn(
            id: 'f$k',
            kind: TxnKind.expense,
            amount: 310000,
            accountId: acc,
            categoryId: food.id,
            date: DateTime(n.year, n.month - k, 10),
          ),
        );
      }
      await s.saveTxn(
        Txn(id: 'in', kind: TxnKind.income, amount: 500000, accountId: acc, categoryId: salaryCat, date: n),
      );
      Recurring rec(String id, TxnKind kind, int amount, DateTime at, String note) => Recurring(
        id: id,
        kind: kind,
        amount: amount,
        accountId: acc,
        categoryId: kind == TxnKind.income ? salaryCat : null,
        frequency: Frequency.monthly,
        startDate: at,
        nextDate: at,
        confirm: kind == TxnKind.expense,
        note: note,
      );
      await s.saveRecurring(rec('sal', TxnKind.income, 1000000, inDays(10), 'الراتب'));
      await s.saveRecurring(rec('rent', TxnKind.expense, 250000, inDays(3), 'الإيجار'));
      await s.saveRecurring(rec('net', TxnKind.expense, 30000, inDays(12), 'الإنترنت')); // after the salary
      await s.saveDebt(
        Debt(
          id: 'loan',
          direction: DebtDirection.iOwe,
          person: 'خالد',
          amount: 100000,
          mode: DebtMode.lump,
          startDate: n,
          dueDate: inDays(5),
        ),
        const [],
        accountId: acc,
      );
      final start = s.totalBalance;
      final r = s.runway();
      expect((r.until, r.untilName, r.days), (inDays(10), 'الراتب', 10));
      expect(r.items.map((i) => (i.name, i.amount)), [('الإيجار', -250000), ('دين خالد', -100000)]);
      expect((r.knownOut, r.endKnown), (350000, start - 350000));
      expect((r.lowest, r.lowestDay, r.cause?.name), (start - 350000, inDays(5), 'دين خالد'));
      // The usual food spending (3100 a month) for 10 days, kept apart.
      expect(r.estimate, greaterThan(0));
      expect(r.end, r.endKnown - r.estimate);
      expect(r.enough, r.lowestAll >= 0);
      expect(r.today, today);

      // An overdue bill counts today, as late.
      await s.saveRecurring(rec('water', TxnKind.expense, 5000, inDays(-2), 'الماء'));
      final late = s.runway().items.firstWhere((i) => i.name == 'الماء');
      expect((late.day, late.late), (today, true));
    },
  );
}
