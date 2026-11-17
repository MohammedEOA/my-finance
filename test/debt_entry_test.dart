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
}
