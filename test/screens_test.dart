import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:my_finance/data/db.dart';
import 'package:my_finance/data/models.dart';
import 'package:my_finance/state/app_state.dart';
import 'package:my_finance/state/freelance.dart';
import 'package:my_finance/ui/change_log_screen.dart';
import 'package:my_finance/ui/search_box.dart';
import 'package:my_finance/ui/freelance_screen.dart';
import 'package:my_finance/ui/reports_screen.dart';
import 'package:my_finance/ui/txns_screen.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// The main screens build without layout errors on a phone-sized screen.
void main() {
  sqfliteFfiInit();
  setUpAll(() => initializeDateFormatting('ar'));

  Future<AppState> seeded() async {
    await databaseFactoryFfi.deleteDatabase(inMemoryDatabasePath);
    final db = await AppDatabase.open(factory: databaseFactoryFfi, path: inMemoryDatabasePath);
    final s = AppState(db);
    await s.load();
    final acc = s.accounts.first.id;
    final now = DateTime.now();
    final exp = s.categoriesOf(TxnKind.expense).first.id;
    await s.saveTxn(Txn(id: 'e1', kind: TxnKind.expense, amount: 5000, accountId: acc, categoryId: exp, date: now));
    await s.saveDebt(
      Debt(id: 'd1', direction: DebtDirection.iOwe, person: 'سعد', amount: 90000, mode: DebtMode.free, startDate: now),
      const [],
      accountId: acc,
    );
    await s.addPayment(s.debt('d1')!, 10000, acc, now, '');
    await s.saveFreelance(
      total: 100000,
      accountId: acc,
      incomeCategoryId: s.freelanceIncomeCategory!,
      date: now,
      first: 30000,
      firstName: 'المكتب',
      second: 20000,
      secondName: 'خالد',
    );
    await s.saveTxn(Txn(id: 'e1', kind: TxnKind.expense, amount: 6000, accountId: acc, categoryId: exp, date: now));
    await s.deleteTxn('e1');
    return s;
  }

  Future<void> show(WidgetTester tester, AppState s, Widget page) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ChangeNotifierProvider.value(
        value: s,
        child: MaterialApp(
          locale: const Locale('ar'),
          supportedLocales: const [Locale('ar')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          home: page,
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 500));
    expect(tester.takeException(), isNull);
  }

  testWidgets('reports', (tester) async {
    final s = await tester.runAsync(seeded);
    await show(tester, s!, const ReportsScreen());
    await tester.tap(find.textContaining('عرض التفاصيل').first);
    await tester.pump(const Duration(milliseconds: 500));
    // All debt repayments are one line.
    expect(find.text('سداد الديون'), findsWidgets);
    expect(find.textContaining('سداد: '), findsNothing);
    await tester.scrollUntilVisible(find.text('الدخل حسب التصنيف'), 300, scrollable: find.byType(Scrollable).first);
    expect(tester.takeException(), isNull);
    await tester.scrollUntilVisible(find.text('إجمالي الديون'), 300, scrollable: find.byType(Scrollable).first);
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -300));
    await tester.pump();
    await tester.tap(find.text('المدة كاملة').first);
    await tester.pump();
    expect(tester.takeException(), isNull);
  });

  testWidgets('freelance', (tester) async {
    final s = await tester.runAsync(seeded);
    await show(tester, s!, const FreelanceScreen());
    expect(find.textContaining('خالد'), findsWidgets);
  });

  testWidgets('search finds older transfers by destination and Arabic amount prefix', (tester) async {
    final s = (await tester.runAsync(seeded))!;
    await tester.runAsync(() async {
      await s.saveAccount(const Account(id: 'destination', name: 'المحفظة', type: AccountType.bank, openingBalance: 0, color: 0));
      final now = DateTime.now();
      await s.saveTxn(
        Txn(
          id: 'old-transfer',
          kind: TxnKind.transfer,
          amount: 12345,
          accountId: s.accounts.firstWhere((a) => a.id != 'destination').id,
          toAccountId: 'destination',
          note: 'تحويل قديم',
          date: DateTime(now.year, now.month - 2, 10),
        ),
      );
    });
    await show(tester, s, const TxnsScreen());
    final field = find.descendant(of: find.byType(SearchBox), matching: find.byType(TextField));
    await tester.enterText(field, 'المحفظة');
    await tester.pump();
    expect(find.text('1 نتيجة في كل الشهور'), findsOneWidget);
    expect(find.textContaining('تحويل قديم'), findsOneWidget);

    await tester.enterText(field, '١٢');
    await tester.pump();
    expect(find.text('1 نتيجة في كل الشهور'), findsOneWidget);
    expect(find.textContaining('تحويل قديم'), findsOneWidget);

    await tester.tap(find.byTooltip('مسح البحث والفلاتر'));
    await tester.pump();
    expect(find.textContaining('تحويل قديم'), findsNothing);
  });

  testWidgets('transactions and change log', (tester) async {
    final s = await tester.runAsync(seeded);
    await show(tester, s!, const TxnsScreen());
    await tester.runAsync(() => s.db.txnChanges());
    await show(tester, s, const ChangeLogScreen());
  });
}
