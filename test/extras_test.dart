import 'package:excel/excel.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_finance/data/db.dart';
import 'package:my_finance/data/models.dart';
import 'package:my_finance/services/export.dart';
import 'package:my_finance/state/app_state.dart';
import 'package:my_finance/util/format.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();

  late AppState s;
  setUp(() async {
    await databaseFactoryFfi.deleteDatabase(inMemoryDatabasePath);
    final db = await AppDatabase.open(factory: databaseFactoryFfi, path: inMemoryDatabasePath);
    s = AppState(db);
    await s.load();
  });

  Txn expense(int amount, String cat, {DateTime? date}) => Txn(
    id: newId(),
    kind: TxnKind.expense,
    amount: amount,
    accountId: s.accounts.first.id,
    categoryId: cat,
    date: date ?? DateTime.now(),
  );

  test('budget alerts fire once at 80% and once at 100%', () async {
    final cat = s.categoriesOf(TxnKind.expense).first.id;
    final alerts = <String>[];
    s.onAlert = (t, _) => alerts.add(t);
    await s.saveBudget(Budget(id: newId(), categoryId: cat, amount: 100000));
    await s.saveTxn(expense(50000, cat));
    expect(alerts, isEmpty);
    await s.saveTxn(expense(35000, cat));
    expect(alerts, hasLength(1));
    expect(alerts.last, contains('اقتربت'));
    expect(s.budgetsNearLimit(), hasLength(1));
    await s.saveTxn(expense(5000, cat));
    expect(alerts, hasLength(1));
    await s.saveTxn(expense(20000, cat));
    expect(alerts, hasLength(2));
    expect(alerts.last, contains('تجاوزت'));
  });

  test('recurring creates each due occurrence once and clamps month ends', () async {
    final cat = s.categoriesOf(TxnKind.expense).first.id;
    final now = DateTime.now();
    final start = DateTime(now.year, now.month - 3, 31);
    final start31 = DateTime(start.year, start.month, 1).add(const Duration(days: 40)); // a date in the next month
    final r = Recurring(
      id: 'rent',
      kind: TxnKind.expense,
      amount: 200000,
      accountId: s.accounts.first.id,
      categoryId: cat,
      frequency: Frequency.monthly,
      startDate: DateTime(start31.year, start31.month - 1, 31),
      nextDate: DateTime(start31.year, start31.month - 1, 31),
    );
    expect(r.after(DateTime(2026, 1, 31)), DateTime(2026, 2, 28));
    expect(r.after(DateTime(2026, 2, 28)), DateTime(2026, 3, 31));

    await s.saveRecurring(r);
    final generated = s.txns.where((t) => t.id.startsWith('r-rent-')).toList();
    expect(generated, isNotEmpty);
    expect(generated.every((t) => !t.date.isAfter(now)), isTrue);
    expect(await s.runRecurring(), 0, reason: 'running again must not duplicate');
    await s.load();
    expect(s.txns.where((t) => t.id.startsWith('r-rent-')), hasLength(generated.length));
  });

  test('goal progress follows linked account or manual savings', () async {
    final acc = Account(id: newId(), name: 'ادخار', type: AccountType.bank, openingBalance: 300000, color: 0);
    await s.saveAccount(acc);
    final linked = Goal(id: newId(), name: 'سيارة', target: 1000000, accountId: acc.id, icon: 'car', color: 0);
    final manual = Goal(id: newId(), name: 'سفر', target: 500000, saved: 120000, icon: 'umbrella', color: 0);
    await s.saveGoal(linked);
    await s.saveGoal(manual);
    expect(s.goals, hasLength(2));
    expect(s.goalProgress(linked), 300000);
    expect(s.goalProgress(manual), 120000);
  });

  test('insights flag big changes from last month', () async {
    final cat = s.categoriesOf(TxnKind.expense).first.id;
    final now = DateTime.now();
    await s.saveTxn(expense(10000, cat, date: DateTime(now.year, now.month - 1, 5)));
    await s.saveTxn(expense(30000, cat, date: DateTime(now.year, now.month, 1)));
    final ins = s.monthInsights(now);
    expect(ins, hasLength(1));
    expect(ins.first.now, 30000);
    expect(ins.first.before, 10000);
  });

  test('backup dump restores into an empty phone', () async {
    final cat = s.categoriesOf(TxnKind.expense).first.id;
    await s.saveTxn(expense(4200, cat));
    final dump = await s.db.dumpAll();

    await databaseFactoryFfi.deleteDatabase(inMemoryDatabasePath);
    final db2 = await AppDatabase.open(factory: databaseFactoryFfi, path: inMemoryDatabasePath);
    final s2 = AppState(db2);
    final n = await db2.restoreDump(dump.map((k, v) => MapEntry(k, v)));
    await s2.load();
    expect(n, greaterThan(0));
    expect(s2.txns.where((t) => t.amount == 4200), hasLength(1));
    expect(await db2.restoreDump(dump.map((k, v) => MapEntry(k, v))), 0);
  });

  test('excel export has the expected sheets and rows', () async {
    final cat = s.categoriesOf(TxnKind.expense).first.id;
    await s.saveTxn(expense(4200, cat));
    final bytes = Exporter(s).buildExcel();
    final book = Excel.decodeBytes(bytes);
    expect(book.tables.keys, containsAll(['العمليات', 'الحسابات', 'حسب التصنيف', 'الديون']));
    expect(book.tables['العمليات']!.maxRows, 2);
  });

  test('confirmed bills wait for "paid", can be postponed, and keep their schedule', () async {
    final cat = s.categoriesOf(TxnKind.expense).first.id;
    final now = DateTime.now();
    final due = DateTime(now.year, now.month, now.day - 2);
    final bill = Recurring(
      id: 'net',
      kind: TxnKind.expense,
      amount: 30000,
      accountId: s.accounts.first.id,
      categoryId: cat,
      note: 'الإنترنت',
      frequency: Frequency.monthly,
      startDate: due,
      nextDate: due,
      confirm: true,
    );
    await s.saveRecurring(bill);
    expect(s.txns, isEmpty, reason: 'nothing is recorded without confirmation');
    expect(s.billsDue().map((r) => r.id), ['net']);

    final later = DateTime(now.year, now.month, now.day + 10);
    await s.postponeBill(s.billsDue().first, later);
    expect(s.billsDue(), isEmpty);
    expect(s.recurring.first.dueDate, later);

    await s.markBillPaid(s.recurring.first, amount: 31000);
    expect(s.txns.single.amount, 31000);
    expect(s.txns.single.id, 'r-net-${dayString(due)}');
    final r = s.recurring.first;
    expect(r.snoozeDate, isNull);
    expect(r.nextDate, bill.after(due), reason: 'next date follows the schedule, not the payment day');
  });
}
