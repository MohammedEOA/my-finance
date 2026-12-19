import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:my_finance/data/db.dart';
import 'package:my_finance/data/models.dart';
import 'package:my_finance/i18n/tr.dart';
import 'package:my_finance/main.dart' show appTheme;
import 'package:my_finance/services/sync.dart';
import 'package:my_finance/state/app_state.dart';
import 'package:my_finance/state/freelance.dart';
import 'package:my_finance/ui/accounts_screen.dart';
import 'package:my_finance/ui/add_txn_screen.dart';
import 'package:my_finance/ui/budgets_screen.dart';
import 'package:my_finance/ui/debts_screen.dart';
import 'package:my_finance/ui/feedback.dart';
import 'package:my_finance/ui/freelance_screen.dart';
import 'package:my_finance/ui/home_screen.dart';
import 'package:my_finance/ui/more_screen.dart';
import 'package:my_finance/ui/purchases_screen.dart';
import 'package:my_finance/ui/recurring_screen.dart';
import 'package:my_finance/ui/reports_screen.dart';
import 'package:my_finance/ui/specs_screen.dart';
import 'package:my_finance/ui/txns_screen.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _NoSync extends SyncService {
  _NoSync(super.state);
  @override
  bool get configured => false;
  @override
  Future<void> sync({bool onlyReloadOnChange = false}) async {}
}

/// The app in English: screens build left to right with the English list, and
/// what is still Arabic on them is listed (names typed by the user aside).
void main() {
  sqfliteFfiInit();
  final shots = Platform.environment['SHOTS'] == '1';
  final missing = <String>{};

  setUpAll(() async {
    await initializeDateFormatting('ar');
    await initializeDateFormatting('en');
    Lang.loadUi(File('assets/i18n/en.json').readAsStringSync());
    Lang.onMissing = missing.add;
    Lang.set('en');
    final plex = FontLoader('Plex');
    for (final w in ['Regular', 'Medium', 'SemiBold', 'Bold']) {
      final bytes = await File('assets/fonts/IBMPlexSansArabic-$w.ttf').readAsBytes();
      plex.addFont(Future.value(ByteData.sublistView(bytes)));
    }
    await plex.load();
    final root = Platform.environment['FLUTTER_ROOT'];
    final icons = File('$root/bin/cache/artifacts/material_fonts/MaterialIcons-Regular.otf');
    if (root != null && icons.existsSync()) {
      final loader = FontLoader('MaterialIcons')..addFont(Future.value(ByteData.sublistView(icons.readAsBytesSync())));
      await loader.load();
    }
  });

  tearDownAll(() {
    Lang.set('ar');
    Lang.onMissing = null;
    if (missing.isNotEmpty) {
      File('build/i18n_missing.txt')
        ..createSync(recursive: true)
        ..writeAsStringSync((missing.toList()..sort()).join('\n'));
    }
  });

  Future<AppState> seeded() async {
    await databaseFactoryFfi.deleteDatabase(inMemoryDatabasePath);
    final db = await AppDatabase.open(factory: databaseFactoryFfi, path: inMemoryDatabasePath);
    final s = AppState(db);
    await s.load();
    final acc = s.accounts.first.id;
    final now = DateTime.now();
    final exp = s.categoriesOf(TxnKind.expense);
    final inc = s.categoriesOf(TxnKind.income).first.id;
    await s.saveTxn(Txn(id: 'i1', kind: TxnKind.income, amount: 850000, accountId: acc, categoryId: inc, date: now));
    for (var i = 0; i < 4; i++) {
      await s.saveTxn(
        Txn(
          id: 'c$i',
          kind: TxnKind.expense,
          amount: 1850,
          accountId: acc,
          categoryId: exp.first.id,
          date: now.subtract(Duration(days: i)),
          note: 'قهوة',
        ),
      );
    }
    await s.saveTxn(
      Txn(
        id: 'g1',
        kind: TxnKind.expense,
        amount: 43275,
        accountId: acc,
        categoryId: exp[1].id,
        date: now,
        note: 'بنده',
      ),
    );
    // Three quieter months, so this month's groceries stand out.
    for (var m = 1; m <= 3; m++) {
      await s.saveTxn(
        Txn(
          id: 'old$m',
          kind: TxnKind.expense,
          amount: 12000,
          accountId: acc,
          categoryId: exp[1].id,
          date: DateTime(now.year, now.month - m, 10),
        ),
      );
    }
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
      note: 'شركة النور',
      first: 30000,
      firstName: 'المكتب',
      second: 20000,
      secondName: 'خالد',
    );
    await s.saveRecurring(
      Recurring(
        id: 'r1',
        kind: TxnKind.expense,
        amount: 4500,
        accountId: acc,
        categoryId: exp.first.id,
        note: 'اشتراك',
        frequency: Frequency.monthly,
        startDate: now.add(const Duration(days: 40)),
        nextDate: now.add(const Duration(days: 40)),
      ),
    );
    return s;
  }

  Future<void> show(WidgetTester tester, AppState s, Widget page, {String? name}) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AppState>.value(value: s),
          ChangeNotifierProvider<SyncService>.value(value: _NoSync(s)),
        ],
        child: MaterialApp(
          key: UniqueKey(),
          debugShowCheckedModeBanner: false,
          scaffoldMessengerKey: messengerKey,
          locale: const Locale('en'),
          supportedLocales: const [Locale('ar'), Locale('en')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          theme: appTheme(Brightness.light),
          home: page,
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 600));
    expect(tester.takeException(), isNull);
    if (shots && name != null) {
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/en_$name.png'));
    }
  }

  Finder shown(String text) => find.byWidgetPredicate((w) => w is RichText && w.text.toPlainText() == text);

  testWidgets('the main screens in English, left to right', (tester) async {
    final s = await tester.runAsync(seeded);
    await show(tester, s!, const HomeScreen(), name: 'home');
    final dir = Directionality.of(tester.element(find.byType(Scaffold).first));
    expect(dir, TextDirection.ltr);
    await show(tester, s, const TxnsScreen(), name: 'txns');
    await show(tester, s, const AddTxnScreen(), name: 'add');
    await show(tester, s, const AccountsScreen(), name: 'accounts');
    await show(tester, s, const DebtsScreen(), name: 'debts');
    await show(tester, s, const PurchasesScreen(), name: 'purchases');
    await show(tester, s, const BudgetsScreen(), name: 'budget');
    await show(tester, s, const ReportsScreen(), name: 'reports');
    await show(tester, s, const RecurringScreen(), name: 'recurring');
    await show(tester, s, const FreelanceScreen(), name: 'freelance');
    await show(tester, s, const SpecsGuideScreen(), name: 'specs');
    await show(tester, s, const MoreScreen(), name: 'more');
    expect(shown('My tools'), findsOneWidget);
  });

  test('a text with a part that changes keeps the part', () {
    expect(tr('تجاوزت ميزانية {}'.replaceFirst('{}', 'مطاعم')), 'Over Restaurants budget');
    expect(tr('{} ساعات'.replaceFirst('{}', '3')), '3 hours');
    expect(tr('سطر أول لا يعرفه\nالعمليات'), 'سطر أول لا يعرفه\nTransactions');
  });
}
