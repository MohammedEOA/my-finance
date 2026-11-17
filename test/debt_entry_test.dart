import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:my_finance/data/db.dart';
import 'package:my_finance/data/models.dart';
import 'package:my_finance/state/app_state.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  setUpAll(() => initializeDateFormatting('ar'));

  test('each part of a debt is changed on its own', () async {
    await databaseFactoryFfi.deleteDatabase(inMemoryDatabasePath);
    final db = await AppDatabase.open(factory: databaseFactoryFfi, path: inMemoryDatabasePath);
    final s = AppState(db);
    await s.load();
    final bank = s.accounts.first.id;
    final balance = s.totalBalance;
    final d = Debt(
      id: 'd1',
      direction: DebtDirection.owedToMe,
      person: 'سعد',
      amount: 10000,
      mode: DebtMode.lump,
      startDate: DateTime(2026, 11, 1),
    );
    await s.saveDebt(d, const [], accountId: bank);
    await s.addToDebt(s.debt('d1')!, 5000, bank, DateTime(2026, 11, 10), 'دين جديد');
    expect(s.debt('d1')!.amount, 15000);

    final added = s.increasesOf(s.debt('d1')!).single;
    await s.editDebtEntry(s.debt('d1')!, added, 7000, bank, DateTime(2026, 11, 11), 'دين جديد');
    expect(s.debt('d1')!.amount, 17000);
    expect(s.openingTxnOf(s.debt('d1')!)!.amount, 10000, reason: 'the first debt is untouched');
    expect(s.increasesOf(s.debt('d1')!).single.amount, 7000);
    expect(s.totalBalance, balance - 17000);

    final opening = s.openingTxnOf(s.debt('d1')!)!;
    await s.editDebtEntry(s.debt('d1')!, opening, 8000, bank, DateTime(2026, 11, 2), '');
    expect(s.debt('d1')!.amount, 15000);
    expect(s.debt('d1')!.startDate, DateTime(2026, 11, 2));
    expect(s.increasesOf(s.debt('d1')!).single.amount, 7000, reason: 'the addition is untouched');
  });
  test('a bank transfer fee goes with an expense or a debt payment', () async {
    await databaseFactoryFfi.deleteDatabase(inMemoryDatabasePath);
    final db = await AppDatabase.open(factory: databaseFactoryFfi, path: inMemoryDatabasePath);
    final s = AppState(db);
    await s.load();
    await s.saveAccount(Account(id: 'b', name: 'الراجحي', type: AccountType.bank, openingBalance: 100000, color: 0));
    final cat = s.categories.firstWhere((c) => c.kind == TxnKind.expense);
    final t = Txn(
      id: 'e1',
      kind: TxnKind.expense,
      amount: 30000,
      accountId: 'b',
      categoryId: cat.id,
      date: DateTime(2026, 11, 17),
    );
    await s.saveTxn(t, fee: true);
    expect(s.feeOf('e1'), 58);
    expect(s.txns.firstWhere((x) => x.id == 'fee-e1').categoryId, cat.id, reason: 'counted in the same category');
    await s.saveTxn(t);
    expect(s.feeOf('e1'), 58, reason: 'kept when not asked');
    await s.saveTxn(t, fee: false);
    expect(s.feeOf('e1'), isNull);

    final d = Debt(
      id: 'd2',
      direction: DebtDirection.iOwe,
      person: 'خالد',
      amount: 50000,
      mode: DebtMode.lump,
      startDate: DateTime(2026, 11, 1),
    );
    await s.saveDebt(d, const []);
    await s.addPayment(d, 20000, 'b', DateTime(2026, 11, 17), '', fee: true);
    final pay = s.paymentsOf(d).single;
    expect(s.feeOf(pay.id), 58);
    expect(s.category(s.txns.firstWhere((x) => x.id == 'fee-${pay.id}').categoryId)?.name, 'رسوم بنكية');
    expect(s.remainingOf(s.debt('d2')!), 30000, reason: 'the fee is not part of the debt');
  });
  test('a payment spread over all debts of a person has one fee, by the whole amount', () async {
    await databaseFactoryFfi.deleteDatabase(inMemoryDatabasePath);
    final db = await AppDatabase.open(factory: databaseFactoryFfi, path: inMemoryDatabasePath);
    final s = AppState(db);
    await s.load();
    await s.saveAccount(Account(id: 'b', name: 'الراجحي', type: AccountType.bank, openingBalance: 900000, color: 0));
    for (final id in ['x1', 'x2']) {
      await s.saveDebt(
        Debt(
          id: id,
          direction: DebtDirection.iOwe,
          person: 'سعد',
          amount: 200000,
          mode: DebtMode.lump,
          startDate: DateTime(2026, 11, 1),
        ),
        const [],
      );
    }
    await s.payPerson('سعد', DebtDirection.iOwe, 300000, 'b', DateTime(2026, 11, 17), '', fee: true);
    final fees = s.txns.where((t) => t.id.startsWith('fee-')).toList();
    expect(fees.length, 1);
    expect(fees.single.amount, 115, reason: '3,000 riyals sent at once');
  });
}
