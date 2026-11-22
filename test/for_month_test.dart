import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:my_finance/data/db.dart';
import 'package:my_finance/data/models.dart';
import 'package:my_finance/state/app_state.dart';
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

  test('a salary in the month\'s last days counts for the next month; spending stays in its own', () async {
    final acc = s.accounts.first.id;
    final salary = s.categoriesOf(TxnKind.income).firstWhere((c) => c.name.contains('راتب')).id;
    final food = s.categoriesOf(TxnKind.expense).first.id;
    final nov = DateTime(2026, 11), dec = DateTime(2026, 12);
    await s.saveTxn(
      Txn(
        id: 'sal',
        kind: TxnKind.income,
        amount: 900000,
        accountId: acc,
        categoryId: salary,
        date: DateTime(2026, 11, 27),
      ),
    );
    await s.saveTxn(
      Txn(
        id: 'eat',
        kind: TxnKind.expense,
        amount: 5000,
        accountId: acc,
        categoryId: food,
        date: DateTime(2026, 11, 28),
      ),
    );
    final sal = s.txns.firstWhere((t) => t.id == 'sal');
    expect(sal.forMonth, '2026-12');
    expect(sal.otherMonth, isTrue);
    expect(s.txnsInMonth(dec).map((t) => t.id), ['sal']);
    expect(s.txnsInMonth(nov).map((t) => t.id), ['eat']);
    // The list of transactions stays by date.
    expect(s.txnsDatedIn(nov).map((t) => t.id).toSet(), {'sal', 'eat'});

    // Put back by hand: no auto month.
    await s.saveTxn(sal.withMonth(nov), auto: false);
    expect(s.txns.firstWhere((t) => t.id == 'sal').otherMonth, isFalse);

    // An expense moved to December by hand.
    final e = s.txns.firstWhere((t) => t.id == 'eat');
    await s.saveTxn(e.withMonth(dec), auto: false);
    expect(s.txnsInMonth(dec).map((t) => t.id), ['eat']);

    // A salary mid-month stays in its month.
    await s.saveTxn(
      Txn(
        id: 'mid',
        kind: TxnKind.income,
        amount: 100,
        accountId: acc,
        categoryId: salary,
        date: DateTime(2026, 11, 15),
      ),
    );
    expect(s.txns.firstWhere((t) => t.id == 'mid').forMonth, isNull);
  });

  test('a bill paid early counts for the month it is due', () async {
    final acc = s.accounts.first.id;
    final cat = s.categoriesOf(TxnKind.expense).first.id;
    final due = DateTime(DateTime.now().year, DateTime.now().month + 1, 3);
    await s.saveRecurring(
      Recurring(
        id: 'rent',
        kind: TxnKind.expense,
        amount: 300000,
        accountId: acc,
        categoryId: cat,
        frequency: Frequency.monthly,
        startDate: due,
        nextDate: due,
        note: 'الإيجار',
      ),
    );
    final r = s.recurring.firstWhere((r) => r.id == 'rent');
    await s.markBillPaid(r, accountId: acc);
    final t = s.txns.firstWhere((t) => t.id.startsWith('r-rent'));
    expect(t.month, DateTime(due.year, due.month));
    expect(t.otherMonth, isTrue);
  });
}
