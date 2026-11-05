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
    final today = DateTime.now();

    await s.saveTxn(Txn(id: newId(), kind: TxnKind.income, amount: 500000, accountId: bank.id, categoryId: inc, date: today));
    await s.saveTxn(Txn(id: newId(), kind: TxnKind.expense, amount: 12050, accountId: cash.id, categoryId: exp, date: today));
    final transfer = Txn(id: newId(), kind: TxnKind.transfer, amount: 30000, accountId: bank.id, toAccountId: cash.id, date: today);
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
    final t = Txn(id: newId(), kind: TxnKind.expense, amount: 1000, accountId: cash.id, categoryId: exp, date: DateTime.now());
    await s.saveTxn(t);
    await s.saveTxn(Txn(id: t.id, kind: TxnKind.expense, amount: 2500, accountId: cash.id, categoryId: exp, date: DateTime.now()));
    expect(s.txns, hasLength(1));
    expect(s.balanceOf(cash.id), -2500);
  });
}
