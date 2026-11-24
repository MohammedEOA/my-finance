import 'package:flutter_test/flutter_test.dart';
import 'package:my_finance/data/db.dart';
import 'package:my_finance/data/models.dart';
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

  test('parseMoney handles Arabic digits and separators', () {
    expect(parseMoney('1,250.50'), 125050);
    expect(parseMoney('١٢٥٠٫٥'), 125050);
    expect(parseMoney('0'), isNull);
    expect(parseMoney('abc'), isNull);
  });

  test('seeds a cash account and categories', () {
    expect(s.accounts, hasLength(1));
    expect(s.categoriesOf(TxnKind.income), isNotEmpty);
    expect(s.categoriesOf(TxnKind.expense), isNotEmpty);
  });

  test('balances follow income, expense and transfers', () async {
    final cash = s.accounts.first;
    final bank = Account(id: newId(), name: 'البنك', type: AccountType.bank, openingBalance: 100000, color: 0);
    await s.saveAccount(bank);
    final inc = s.categoriesOf(TxnKind.income).first.id;
    final exp = s.categoriesOf(TxnKind.expense).first.id;
    // Mid-month: income in the last 7 days of a month counts for the next one.
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, 10);

    await s.saveTxn(
      Txn(id: newId(), kind: TxnKind.income, amount: 500000, accountId: bank.id, categoryId: inc, date: today),
    );
    await s.saveTxn(
      Txn(id: newId(), kind: TxnKind.expense, amount: 12050, accountId: cash.id, categoryId: exp, date: today),
    );
    final transfer = Txn(
      id: newId(),
      kind: TxnKind.transfer,
      amount: 30000,
      accountId: bank.id,
      toAccountId: cash.id,
      date: today,
    );
    await s.saveTxn(transfer);

    expect(s.balanceOf(bank.id), 100000 + 500000 - 30000);
    expect(s.balanceOf(cash.id), -12050 + 30000);
    expect(s.totalBalance, 100000 + 500000 - 12050);
    final month = s.txnsInMonth(today);
    expect(s.sumOf(month, TxnKind.income), 500000);
    expect(s.sumOf(month, TxnKind.expense), 12050);

    expect(await s.deleteAccount(bank.id), isFalse, reason: 'account has transactions');
    await s.deleteTxn(transfer.id);
    expect(s.balanceOf(cash.id), -12050);
  });

  test('editing a transaction replaces it', () async {
    final cash = s.accounts.first;
    final exp = s.categoriesOf(TxnKind.expense).first.id;
    final t = Txn(
      id: newId(),
      kind: TxnKind.expense,
      amount: 1000,
      accountId: cash.id,
      categoryId: exp,
      date: DateTime.now(),
    );
    await s.saveTxn(t);
    await s.saveTxn(
      Txn(id: t.id, kind: TxnKind.expense, amount: 2500, accountId: cash.id, categoryId: exp, date: DateTime.now()),
    );
    expect(s.txns, hasLength(1));
    expect(s.balanceOf(cash.id), -2500);
  });

  test('schedule splits amount and handles month ends', () {
    final sch = AppState.buildSchedule('d', 100000, 3, DateTime(2026, 1, 31));
    expect(sch.map((i) => i.amount), [33333, 33333, 33334]);
    expect(sch.map((i) => i.dueDate), [DateTime(2026, 1, 31), DateTime(2026, 2, 28), DateTime(2026, 3, 31)]);
  });

  test('lent debt moves money out, payments bring it back', () async {
    final cash = s.accounts.first;
    final d = Debt(
      id: newId(),
      direction: DebtDirection.owedToMe,
      person: 'خالد',
      amount: 300000,
      mode: DebtMode.scheduled,
      startDate: DateTime(2026, 1, 1),
    );
    await s.saveDebt(d, AppState.buildSchedule(d.id, d.amount, 3, DateTime(2026, 2, 1)), accountId: cash.id);
    expect(s.balanceOf(cash.id), -300000);
    expect(s.remainingOf(d), 300000);
    expect(s.nextDue(d), (DateTime(2026, 2, 1), 100000));

    await s.addPayment(d, 150000, cash.id, DateTime(2026, 2, 1), '');
    expect(s.balanceOf(cash.id), -150000);
    expect(s.remainingOf(d), 150000);
    final cov = s.installmentCoverage(d);
    expect(s.scheduleOf(d).map((i) => cov[i.id]), [100000, 50000, 0]);
    expect(s.nextDue(d), (DateTime(2026, 3, 1), 50000));
    expect(s.totalRemaining(DebtDirection.owedToMe), 150000);

    // Debt movements are not income or expense.
    expect(s.sumOf(s.txns, TxnKind.income), 0);
    expect(s.sumOf(s.txns, TxnKind.expense), 0);

    await s.addPayment(d, 150000, cash.id, DateTime(2026, 3, 1), '');
    expect(s.isClosed(d), isTrue);
    expect(s.nextDue(d), isNull);
    expect(s.balanceOf(cash.id), 0);

    await s.deleteDebt(d.id);
    expect(s.debts, isEmpty);
    expect(s.txns, isEmpty);
  });

  test('borrowed debt without account link leaves balance alone', () async {
    final cash = s.accounts.first;
    final d = Debt(
      id: newId(),
      direction: DebtDirection.iOwe,
      person: 'البنك',
      amount: 50000,
      mode: DebtMode.lump,
      startDate: DateTime(2026, 1, 1),
      dueDate: DateTime(2026, 6, 1),
    );
    await s.saveDebt(d, const []);
    expect(s.balanceOf(cash.id), 0);
    expect(s.nextDue(d), (DateTime(2026, 6, 1), 50000));
    await s.addPayment(d, 20000, cash.id, DateTime(2026, 2, 1), '');
    expect(s.balanceOf(cash.id), -20000);
    expect(s.totalRemaining(DebtDirection.iOwe), 30000);

    // Editing to link an account adds the opening movement once.
    await s.saveDebt(d, const [], accountId: cash.id);
    await s.saveDebt(d, const [], accountId: cash.id);
    expect(s.balanceOf(cash.id), 50000 - 20000);
  });
}
