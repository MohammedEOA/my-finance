import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:my_finance/data/db.dart';
import 'package:my_finance/data/models.dart';
import 'package:my_finance/state/app_state.dart';
import 'package:my_finance/state/forecast.dart';
import 'package:my_finance/state/insights.dart';
import 'package:my_finance/state/month_close.dart';
import 'package:my_finance/state/reports.dart';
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

  test('a month reconciled is settled, closed, archived and opened again one month at a time', () async {
    final n = DateTime.now();
    await s.saveAccount(
      const Account(id: 'bank', name: 'الإنماء', type: AccountType.bank, openingBalance: 0, color: 0),
    );
    final cat = s.categoriesOf(TxnKind.expense).first.id;
    final two = DateTime(n.year, n.month - 2, 10), one = DateTime(n.year, n.month - 1, 10);
    await s.saveTxn(Txn(id: 'a', kind: TxnKind.expense, amount: 10000, accountId: 'bank', categoryId: cat, date: two));
    await s.saveTxn(Txn(id: 'b', kind: TxnKind.expense, amount: 20000, accountId: 'bank', categoryId: cat, date: one));
    await s.setPref('recon_bank_checked', 'a,b');

    expect(s.nextToClose('bank'), DateTime(two.year, two.month), reason: 'its first month with operations');
    expect(s.monthsToClose().map((e) => e.$1.id), contains('bank'));

    // The bank had 50 less at the end of that month: a settlement on its last day.
    final last = DateTime(two.year, two.month + 1, 0);
    await s.adjustBalance('bank', -15000, DateTime(last.year, last.month, last.day, 23, 59), atDate: true);
    expect(s.accountBalanceAt('bank', last), -15000);
    final adj = s.txns.singleWhere((t) => s.isAdjustment(t));
    expect(adj.id, startsWith('adj-'));
    expect(adj.amount, 5000);
    final month = DateTime(two.year, two.month);
    final ledger = s.txnsInMonth(month);
    expect(s.sumOf(ledger, TxnKind.expense), 10000);
    expect(s.byCategory(ledger, TxnKind.expense).map((line) => line.value), [10000]);
    expect(s.biggestExpenses(ledger).map((t) => t.id), ['a']);
    expect(s.spentIn(adj.categoryId!, month), 0);
    await s.adjustBalance('bank', -12000, last, atDate: true);
    expect(s.accountBalanceAt('bank', last), -12000);
    expect(s.sumOf(s.txnsInMonth(month), TxnKind.income), 0);
    expect(s.averageOf(adj.categoryId!, TxnKind.expense), 0, reason: 'the settlement is out of the averages');
    expect(
      s.planFor(DateTime(n.year, n.month)).expenses.where((l) => l.name == AppState.adjustmentName),
      isEmpty,
      reason: 'and out of the budget',
    );

    await s.closeMonth('bank', DateTime(two.year, two.month));
    expect(s.isClosedOn('bank', two), isTrue);
    expect(s.isClosedOn('bank', one), isFalse);
    expect(s.lockOf(s.txns.firstWhere((t) => t.id == 'a'))?.id, 'bank');
    expect(s.lockOf(s.txns.firstWhere((t) => t.id == 'b')), isNull);
    expect(s.firstOpenDay('bank'), DateTime(two.year, two.month + 1));
    expect(s.prefs['recon_bank_checked'], 'b', reason: 'the closed month\'s ticks are archived');
    expect(s.nextToClose('bank'), DateTime(one.year, one.month));
    expect(s.closedMonths('bank'), [DateTime(two.year, two.month)]);

    await s.closeMonth('bank', DateTime(one.year, one.month));
    expect(s.nextToClose('bank'), isNull, reason: 'this month has not ended');
    expect(s.monthsToClose().where((e) => e.$1.id == 'bank'), isEmpty);
    expect(s.closedMonths('bank').length, 2);

    await s.reopenMonth('bank');
    expect(s.closedThrough('bank'), DateTime(two.year, two.month), reason: 'one month opened at a time');
    await s.reopenMonth('bank');
    expect(s.closedThrough('bank'), isNull);
  });

  test('a transfer is closed when either of its accounts is', () async {
    final n = DateTime.now();
    await s.saveAccount(const Account(id: 'b1', name: 'أ', type: AccountType.bank, openingBalance: 0, color: 0));
    await s.saveAccount(const Account(id: 'b2', name: 'ب', type: AccountType.bank, openingBalance: 0, color: 0));
    final d = DateTime(n.year, n.month - 1, 5);
    final t = Txn(id: 't', kind: TxnKind.transfer, amount: 100, accountId: 'b1', toAccountId: 'b2', date: d);
    await s.saveTxn(t);
    await s.closeMonth('b2', DateTime(d.year, d.month));
    expect(s.lockOf(t)?.id, 'b2');
    expect(s.closedAccountFor(['b1'], d), isNull);
  });
}
