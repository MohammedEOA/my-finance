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
}
