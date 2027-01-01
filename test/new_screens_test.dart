import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:intl/intl.dart';
import 'package:my_finance/data/db.dart';
import 'package:my_finance/data/models.dart';
import 'package:my_finance/main.dart' show appTheme;
import 'package:my_finance/services/bank_inbox.dart';
import 'package:my_finance/services/sync.dart';
import 'package:my_finance/state/app_state.dart';
import 'package:my_finance/state/bill_messages.dart';
import 'package:my_finance/state/freelance.dart';
import 'package:my_finance/state/insights.dart';
import 'package:my_finance/state/month_close.dart';
import 'package:my_finance/state/prefs.dart';
import 'package:my_finance/state/forecast.dart';
import 'package:my_finance/state/statement.dart';
import 'package:my_finance/util/bank_statement.dart';
import 'package:my_finance/ui/accounts_screen.dart';
import 'package:my_finance/ui/budgets_screen.dart';
import 'package:my_finance/ui/plan_edit_screen.dart';
import 'package:my_finance/ui/recurring_screen.dart';
import 'package:my_finance/ui/wish_plan_screen.dart';
import 'package:my_finance/ui/wish_tab.dart';
import 'package:my_finance/ui/add_txn_screen.dart';
import 'package:my_finance/ui/change_log_screen.dart';
import 'package:my_finance/ui/debt_detail_screen.dart';
import 'package:my_finance/ui/debt_plan_screen.dart';
import 'package:my_finance/ui/feedback.dart';
import 'package:my_finance/ui/freelance_screen.dart';
import 'package:my_finance/ui/home_layout_screen.dart';
import 'package:my_finance/ui/home_screen.dart';
import 'package:my_finance/ui/more_screen.dart';
import 'package:my_finance/ui/notif_log_screen.dart';
import 'package:my_finance/ui/all_lists_screen.dart';
import 'package:my_finance/ui/requests_ui.dart';
import 'package:my_finance/state/requests.dart';
import 'package:my_finance/data/purchases.dart';
import 'package:my_finance/ui/shop_paste_screen.dart';
import 'package:my_finance/ui/reports_screen.dart';
import 'package:my_finance/ui/shop_tab.dart';
import 'package:my_finance/ui/tools_screens.dart';
import 'package:my_finance/ui/txns_screen.dart';
import 'package:my_finance/ui/widgets.dart';
import 'package:my_finance/util/bank_sms.dart';
import 'package:my_finance/util/format.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _NoSync extends SyncService {
  _NoSync(super.state);
  @override
  bool get configured => false;
  @override
  Future<void> sync({bool onlyReloadOnChange = false}) async {}
}

/// The new screens build with the real Arabic typeface on a phone-sized
/// screen. With SHOTS=1 and --update-goldens each one is also saved as a
/// picture in test/shots/ to be looked at.
void main() {
  sqfliteFfiInit();
  final shots = Platform.environment['SHOTS'] == '1';

  setUpAll(() async {
    await initializeDateFormatting('ar');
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

  Future<void> show(WidgetTester tester, AppState s, Widget page, {String? name, bool dark = false}) async {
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
          key: UniqueKey(), // a fresh navigator for each page
          debugShowCheckedModeBanner: false,
          scaffoldMessengerKey: messengerKey,
          locale: const Locale('ar'),
          supportedLocales: const [Locale('ar')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          theme: appTheme(dark ? Brightness.dark : Brightness.light),
          home: page,
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 600));
    expect(tester.takeException(), isNull);
    if (shots && name != null) {
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/$name.png'));
    }
  }

  testWidgets('home: cards, forecast, quick chips, hidden amounts', (tester) async {
    final s = await tester.runAsync(seeded);
    await show(tester, s!, const HomeScreen(), name: 'home');
    // The forecast hides itself on the month's last day (no days left).
    final now = DateTime.now();
    final lastDay = DateTime(now.year, now.month + 1, 0).day == now.day;
    expect(find.text('توقع نهاية الشهر'), lastDay ? findsNothing : findsOneWidget);
    expect(find.textContaining('قهوة'), findsWidgets);
    await tester.tap(find.byTooltip('إخفاء المبالغ'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pump(const Duration(milliseconds: 300));
    expect(amountsHidden, isTrue);
    expect(find.text('••••'), findsWidgets);
    await tester.runAsync(() => s.setHideAmounts(false));
    await tester.pump();
    await tester.runAsync(() => s.setHomeHidden({HomeCard.forecast}));
    await tester.pump();
    expect(find.text('توقع نهاية الشهر'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  test('one-off debt keeps its payment history as either screen changes the shared due date', () async {
    final s = await seeded();
    final now = DateTime.now();
    final initial = DateTime(now.year, now.month, 15);
    final later = DateTime(now.year, now.month + 1, 20);
    final bank = s.accounts.first.id;
    final debt = Debt(
      id: 'fixed-date',
      direction: DebtDirection.iOwe,
      person: 'موعد واحد',
      amount: 300000,
      mode: DebtMode.lump,
      startDate: DateTime(now.year, now.month, 1),
      dueDate: initial,
    );
    await s.saveDebt(debt, const [], accountId: bank);
    await s.addPayment(s.debt(debt.id)!, 100000, bank, debt.startDate, 'دفعة أولى');
    final opening = s.openingTxnOf(debt)?.id;
    await s.replaceDebtPlan(debt, {FinanceQueries.monthKey(initial): 200000});
    expect(await s.setFullDebtDueDate(debt, later), isFalse);
    expect(s.debt(debt.id)!.dueDate, initial);

    expect(await s.setFullDebtDueDate(debt, later, replacePlan: true), isTrue);
    final changed = s.debt(debt.id)!;
    expect(changed.dueDate, later);
    expect(changed.plan, isEmpty);
    expect(s.plannedLeft(changed, initial), 0);
    expect(s.plannedLeft(changed, later), 200000);

    // The full form also saves the due date on the debt row itself.
    await s.saveDebt(
      Debt(
        id: changed.id,
        direction: changed.direction,
        person: changed.person,
        amount: changed.amount,
        mode: changed.mode,
        startDate: changed.startDate,
        dueDate: initial,
      ),
      const [],
      accountId: bank,
    );
    final restored = s.debt(debt.id)!;
    expect(s.plannedLeft(restored, initial), 200000);
    expect(s.plannedLeft(restored, later), 0);
    expect(s.openingTxnOf(restored)?.id, opening);
    expect(s.paymentsOf(restored).single.note, 'دفعة أولى');
  });

  testWidgets('a debt due in full on a date sits with the installments of its month in the plan', (tester) async {
    final s = (await tester.runAsync(seeded))!;
    final n = DateTime.now();
    await tester.runAsync(
      () => s.saveDebt(
        Debt(
          id: 'lump1',
          direction: DebtDirection.iOwe,
          person: 'ماجد',
          amount: 70000,
          mode: DebtMode.lump,
          startDate: n,
          dueDate: DateTime(n.year, n.month + 1, 15),
        ),
        const [],
        accountId: s.accounts.first.id,
      ),
    );
    await show(tester, s, const DebtPlanScreen());
    expect(find.text('ماجد'), findsNothing, reason: 'not this month');
    await tester.tap(find.byType(ChoiceChip).at(1));
    await tester.pump(const Duration(milliseconds: 400));
    expect(find.text('أقساط مجدولة في هذا الشهر'), findsOneWidget);
    expect(find.text('ماجد'), findsOneWidget);
    expect(find.textContaining('سداد كامل · موعده'), findsOneWidget);
    // The month's budget sits beside the plan.
    expect(find.textContaining('ميزانية '), findsOneWidget);
    expect(find.text('سداد الديون'), findsOneWidget);
    if (shots) await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/debt_plan_lump.png'));
  });

  testWidgets('the freelance debt log: this week and the last one, latest first, the rest behind a button', (
    tester,
  ) async {
    final s = (await tester.runAsync(seeded))!;
    final acc = s.accounts.first.id;
    final week = freelanceWeekOf(freelanceWorkDay(DateTime.now()));
    DateTime day(int weeksAgo) => DateTime(week.year, week.month, week.day - 7 * weeksAgo);
    await tester.runAsync(() async {
      for (final ago in [5, 4, 3, 2, 1]) {
        await s.saveFreelance(
          total: 100000,
          accountId: acc,
          incomeCategoryId: s.freelanceIncomeCategory!,
          date: day(ago),
          first: 10000 + ago * 100,
          firstName: 'المكتب',
        );
        await s.payFreelanceWeek(5000 + ago * 100, acc, day(ago), week: day(ago));
      }
    });
    final d = s.debts.firstWhere((x) => x.person == 'المكتب');
    await show(tester, s, DebtDetailScreen(debtId: d.id), name: 'debt_log');
    // Additions: one this week (300) and one last week (101); paid: last week's (51).
    expect(find.text('+${formatMoney(30000)}'), findsOneWidget);
    expect(find.text('+${formatMoney(10100)}'), findsOneWidget);
    expect(find.text('+${formatMoney(10200)}'), findsNothing);
    double y(int amount) => tester.getTopLeft(find.text('+${formatMoney(amount)}')).dy;
    expect(y(30000), lessThan(y(10100)));
    expect(find.text('إظهار المزيد (4)'), findsNWidgets(2));
    expect(find.text(formatMoney(d.amount)), findsWidgets, reason: 'the total stays that of the whole debt');

    await tester.tap(find.text('إظهار المزيد (4)').first);
    await tester.pumpAndSettle();
    expect(y(10100), lessThan(y(10200)));
    expect(y(10200), lessThan(y(10500)), reason: 'the oldest is last');
    await tester.ensureVisible(find.text('عرض أقل'));
    await tester.drag(find.byType(ListView), const Offset(0, -200)); // clear of the button floating below
    await tester.pumpAndSettle();
    await tester.tap(find.text('عرض أقل'));
    await tester.pumpAndSettle();
    expect(find.text('+${formatMoney(10500)}'), findsNothing);

    // Any other debt keeps its whole log.
    await show(tester, s, const DebtDetailScreen(debtId: 'd1'));
    expect(find.textContaining('إظهار المزيد'), findsNothing);
  });

  testWidgets('home in the dark theme', (tester) async {
    final s = await tester.runAsync(seeded);
    await show(tester, s!, const HomeScreen(), name: 'home_dark', dark: true);
  });

  testWidgets('more, appearance, tabs and home layout', (tester) async {
    final s = await tester.runAsync(seeded);
    await show(tester, s!, const MoreScreen(), name: 'more');
    expect(find.text('أدواتي'), findsOneWidget);
    expect(find.text('التقارير'), findsOneWidget); // not in the bottom bar by default
    expect(find.text('العمل الحر'), findsNothing); // in the bar
    await tester.enterText(find.byType(TextField), 'بصمه');
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('قفل التطبيق بالبصمة'), findsOneWidget);
    expect(find.text('في: الأمان والنسخ'), findsOneWidget);
    if (shots) await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/more_search.png'));
    await tester.tap(find.text('قفل التطبيق بالبصمة'));
    await tester.pumpAndSettle();
    expect(find.byType(SwitchListTile), findsOneWidget);
    if (shots) await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/more_security.png'));
    await show(tester, s, const AccountsScreen(), name: 'accounts');
    await tester.tap(find.byType(CategoryAvatar).first);
    await tester.pumpAndSettle();
    expect(find.text('مطابقة رصيد الحساب'), findsOneWidget, reason: 'a cash account');
    if (shots) await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/account_actions.png'));
    await show(tester, s, const ReportsScreen(), name: 'reports_bar');
    await tester.tap(find.byTooltip('تصدير PDF أو Excel'));
    await tester.pumpAndSettle();
    expect(find.text('تقرير شهري PDF'), findsOneWidget);
    if (shots) await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/report_export.png'));
    await show(tester, s, const AppearanceScreen(), name: 'appearance');
    await show(tester, s, const TabsScreen(), name: 'tabs');
    await show(tester, s, const HomeLayoutScreen(), name: 'home_layout');
  });

  testWidgets('tools: integrity, zakat, reconcile, error log', (tester) async {
    final s = await tester.runAsync(seeded);
    await show(tester, s!, const IntegrityScreen(), name: 'integrity');
    expect(find.textContaining('كل شيء سليم'), findsOneWidget);
    await show(tester, s, const ZakatScreen(), name: 'zakat');
    await show(tester, s, const ReconcileScreen(), name: 'reconcile');
    await show(tester, s, const ErrorLogScreen());
  });

  testWidgets('a one-time purchase scheduled for later is reminded like a bill and ends after paying', (tester) async {
    final s = (await tester.runAsync(seeded))!;
    await show(tester, s, const RecurringForm());
    await tester.enterText(find.widgetWithText(TextField, 'المبلغ'), '750');
    await tester.tap(find.text('شهرياً'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('مرة واحدة (مجدولة لاحقاً)').last);
    await tester.pumpAndSettle();
    expect(find.textContaining('عدد المرات'), findsNothing);
    await tester.tap(find.byType(ChoiceChip).first);
    await tester.pump();
    await tester.tap(find.text('الحساب'));
    await tester.pumpAndSettle();
    await tester.tap(find.text(s.activeAccounts.first.name).last);
    await tester.pumpAndSettle();
    if (shots) await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/once_form.png'));
    await tester.dragUntilVisible(find.text('حفظ'), find.byType(Scrollable).first, const Offset(0, -200));
    await tester.ensureVisible(find.text('حفظ'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('حفظ'));
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump(const Duration(seconds: 1));
    }
    expect(find.textContaining("اختر"), findsNothing);
    final r = s.recurring.firstWhere((r) => r.amount == 75000);
    expect((r.once, r.confirm, r.frequencyLabel, r.timesLeft), (true, true, 'مرة واحدة', 1));
  });

  testWidgets('tapping a wishlist item in the schedule opens its own plan by month', (tester) async {
    final s = (await tester.runAsync(seeded))!;
    final now = DateTime.now();
    await tester.runAsync(() async {
      await s.saveWish(const WishItem(id: 'tv', category: 'البيت', name: 'شاشة', price: 200000));
      await s.setWishMonth('tv', DateTime(now.year, now.month + 1));
    });
    await show(tester, s, const WishPlanScreen());
    await tester.tap(find.text('شاشة'));
    await tester.pumpAndSettle();
    expect(find.text('جدولة شاشة'), findsOneWidget);
    expect(find.text(formatMonth(DateTime(now.year, now.month + 1))), findsOneWidget);
    await tester.tap(find.byTooltip('امسح جدولته'));
    await tester.pumpAndSettle();
    expect(s.wishMonth('tv'), isNull);
  });

  testWidgets('wishlist spread: months typed by hand, 37 at most', (tester) async {
    final s = (await tester.runAsync(seeded))!;
    await tester.runAsync(() => s.saveWish(const WishItem(id: 'tv', category: 'البيت', name: 'شاشة', price: 300000)));
    await show(tester, s, const WishPlanScreen());
    await tester.tap(find.text('توزيع تلقائي'));
    await tester.pumpAndSettle();
    final field = find.widgetWithText(TextField, 'خلال كم شهر');
    await tester.enterText(field, '40');
    await tester.pump();
    expect(find.text('من 1 إلى 37 شهراً'), findsOneWidget);
    expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'وزّع')).onPressed, isNull);
    await tester.enterText(field, '3');
    await tester.pump();
    await tester.tap(find.widgetWithText(FilledButton, 'وزّع'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await tester.pumpAndSettle();
    final w = s.wishlist.single;
    expect(s.wishPlan(w).values.toList(), [100000, 100000, 100000]);
    expect(s.wishAuto(w), isTrue);
  });

  testWidgets('wishlist by priority: one list across categories, the installments sheet opens', (tester) async {
    final s = (await tester.runAsync(seeded))!;
    await tester.runAsync(() async {
      await s.saveWish(const WishItem(id: 'tv', category: 'البيت', name: 'شاشة', price: 200000));
      await s.saveWish(const WishItem(id: 'pc', category: 'عمل', name: 'لابتوب', price: 400000));
      await s.setWishPriority(['pc', 'tv']);
      await s.setPref('wish_view', 'priority');
    });
    await show(tester, s, const Scaffold(body: WishTab()), name: 'wish_priority');
    expect(find.text('1. لابتوب'), findsOneWidget);
    expect(find.text('2. شاشة'), findsOneWidget);
    expect(find.byIcon(Icons.drag_indicator), findsNWidgets(2));
    await tester.tap(find.text('2. شاشة'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('بالتقسيط'));
    await tester.pumpAndSettle();
    expect(find.textContaining('ثم 3 أقساط × 500'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('wishlist items scheduled for a month are one «مقتنيات» line in that month\'s budget', (tester) async {
    final s = (await tester.runAsync(seeded))!;
    final now = DateTime.now();
    final next = DateTime(now.year, now.month + 1);
    await tester.runAsync(() async {
      await s.saveWish(const WishItem(id: 'w1', category: 'البيت', name: 'مكنسة', price: 120000));
      await s.saveWish(const WishItem(id: 'w2', category: 'البيت', name: 'ستارة', price: 30000));
      await s.saveWish(const WishItem(id: 'w3', category: 'البيت', name: 'كرسي', price: 50000));
      await s.setWishMonth('w1', next);
      await s.setWishMonth('w2', next);
      await s.setWishMonth('w3', DateTime(now.year, now.month - 1)); // missed: due now
    });
    PlanLine? line(DateTime m) => s.planFor(m).expenses.where((l) => l.key == 'w').firstOrNull;
    expect(line(next)?.expected, 150000);
    expect(line(now)?.expected, 50000);
    expect(line(DateTime(now.year, now.month + 2)), isNull);
    await show(tester, s, const WishPlanScreen(), name: 'wish_plan');
    expect(find.text('غير مجدولة'), findsNothing);
  });

  testWidgets('wishlist schedule like the debt plan: an amount per month, ⟳ until the price is covered, spread', (
    tester,
  ) async {
    final s = (await tester.runAsync(seeded))!;
    final now = DateTime.now();
    DateTime month(int k) => DateTime(now.year, now.month + k);
    WishItem w(String id) => s.wishlist.firstWhere((x) => x.id == id);
    await tester.runAsync(() async {
      await s.saveWish(const WishItem(id: 'tv', category: 'البيت', name: 'شاشة', price: 400000));
      await s.saveWish(const WishItem(id: 'sofa', category: 'البيت', name: 'كنب', price: 600000));
      await s.saveWish(const WishItem(id: 'pc', category: 'عمل', name: 'لابتوب', price: 500000));
      // An old schedule (month and installments) is read as equal parts.
      await s.setPref('wish_at_tv', '${month(1).year}-${month(1).month.toString().padLeft(2, '0')}:2');
    });
    expect(s.wishIn(w('tv'), month(1)), 200000);
    expect(s.wishIn(w('tv'), month(2)), 200000);
    expect(s.wishLeftAfterPlan(w('tv')), 0);
    await show(tester, s, const WishPlanScreen());
    // Next month: 1500 for the laptop, repeated until its 5000 are covered.
    await tester.tap(find.byType(ChoiceChip).at(1));
    await tester.pumpAndSettle();
    final row = find.ancestor(of: find.text('لابتوب'), matching: find.byType(ListTile));
    await tester.enterText(find.descendant(of: row, matching: find.byType(TextField)), '1500');
    await tester.tap(find.descendant(of: row, matching: find.byTooltip('كرر على الأشهر التالية')));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await tester.pumpAndSettle();
    expect([for (var k = 0; k < 6; k++) s.wishIn(w('pc'), month(k))], [0, 150000, 150000, 150000, 50000, 0]);
    expect(find.text('مجموع ${formatMonth(month(1))}'), findsOneWidget);
    expect(find.text(formatMoney(350000)), findsWidgets);
    if (shots) await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/wish_plan.png'));
    // The sofa spread over 6 months from next month around what was written by hand
    // (screen 2000 in months 1–2, laptop 1500/1500/1500/500): 2500 a month in all.
    await tester.runAsync(() => s.spreadWishes([w('sofa')], from: month(1), months: 6));
    expect([for (var k = 1; k <= 6; k++) s.wishIn(w('sofa'), month(k))], [0, 0, 100000, 200000, 250000, 50000]);
    // The budget line of a month: all three together.
    expect(s.planFor(month(3)).expenses.firstWhere((l) => l.key == 'w').expected, 150000 + 100000);
  });

  testWidgets('budget: this month in bars (green done, red left), spending by category, month ends as a chart', (
    tester,
  ) async {
    final s = (await tester.runAsync(seeded))!;
    final now = DateTime.now();
    await tester.runAsync(() async {
      await s.saveWish(const WishItem(id: 'tv', category: 'البيت', name: 'شاشة', price: 200000));
      await s.saveWish(const WishItem(id: 'pc', category: 'عمل', name: 'لابتوب', price: 400000));
      await s.setWishMonth('tv', DateTime(now.year, now.month));
      await s.setWishPlan(s.wishlist.firstWhere((x) => x.id == 'pc'), DateTime(now.year, now.month), 100000);
    });
    final w = s.planFor(now).expenses.firstWhere((l) => l.key == 'w');
    expect(w.expected, 300000); // both together: 2000 + a quarter of 4000
    await show(tester, s, const BudgetsScreen());
    await tester.drag(find.byType(ListView).last, const Offset(0, -330));
    await tester.pumpAndSettle();
    expect(find.text('وضعك هذا الشهر'), findsOneWidget);
    expect(find.text('أين يذهب المصروف المتوقع'), findsOneWidget);
    expect(find.byType(ProgressSplit), findsWidgets);
    if (shots) await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/budget_charts.png'));
    await tester.drag(find.byType(ListView).last, const Offset(0, -700));
    await tester.pumpAndSettle();
    await tester.tap(find.text('المصروفات حسب التصنيف'));
    await tester.pumpAndSettle();
    expect(find.textContaining('شاشة، لابتوب'), findsOneWidget);
    if (shots) await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/budget_lines.png'));
  });

  testWidgets('budget: within the month own amount nothing shows red, though above the usual limit', (tester) async {
    final s = (await tester.runAsync(seeded))!;
    final now = DateTime.now();
    final cat = s.categoriesOf(TxnKind.expense).first;
    await tester.runAsync(() async {
      await s.saveBudget(Budget(id: 'b', categoryId: cat.id, amount: 100000));
      await s.saveTxn(
        Txn(
          id: 'big',
          kind: TxnKind.expense,
          amount: 150000,
          accountId: s.accounts.first.id,
          categoryId: cat.id,
          date: now,
        ),
      );
    });
    Future<void> open(int? amount, String shot) async {
      await tester.runAsync(() => s.setPlanFixed('c:${cat.id}', amount, month: now, onlyThis: true));
      await tester.pumpWidget(const SizedBox());
      await show(tester, s, const BudgetsScreen());
      await tester.scrollUntilVisible(
        find.text('المصروفات حسب التصنيف'),
        200,
        scrollable: find.byType(Scrollable).last,
      );
      await tester.pumpAndSettle();
      await tester.tap(find.text('المصروفات حسب التصنيف'));
      await tester.pumpAndSettle();
      if (shots) await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/$shot.png'));
    }

    final red = find.byWidgetPredicate((w) => w is Container && w.color == expenseColor);
    await open(null, 'budget_over');
    expect(red, findsWidgets);
    expect(find.textContaining('تجاوزت الحد'), findsWidgets);
    await open(200000, 'budget_exception');
    expect(red, findsNothing);
    expect(find.textContaining('تجاوزت'), findsNothing);
  });

  testWidgets('expected page: each expense category has its limit beside the expected, saved together', (tester) async {
    final s = (await tester.runAsync(seeded))!;
    final cats = s.categoriesOf(TxnKind.expense);
    await show(tester, s, PlanEditScreen(month: DateTime(DateTime.now().year, DateTime.now().month)));
    final limits = find.widgetWithText(TextField, 'الحد');
    expect(limits, findsNWidgets(cats.length));
    // The first two categories: a limit each.
    await tester.enterText(limits.at(0), '500');
    await tester.enterText(limits.at(1), '300');
    await tester.pump();
    expect(find.text('حفظ (2)'), findsOneWidget);
    await tester.tap(find.text('حفظ (2)'));
    for (var i = 0; i < 10 && s.budgets.length < 2; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump();
    }
    final set = {for (final b in s.budgets) b.amount};
    expect(set, containsAll([50000, 30000]));
    expect(s.budgets.length, 2);
  });

  testWidgets('budget: a finished month shows what was expected against what happened', (tester) async {
    final s = (await tester.runAsync(seeded))!;
    final now = DateTime.now();
    final last = DateTime(now.year, now.month - 1);
    final cat = s.categoriesOf(TxnKind.expense).first;
    await tester.runAsync(
      () => s.saveTxn(
        Txn(
          id: 'past',
          kind: TxnKind.expense,
          amount: 12300,
          accountId: s.accounts.first.id,
          categoryId: cat.id,
          date: DateTime(last.year, last.month, 3),
        ),
      ),
    );
    await show(tester, s, const BudgetsScreen());
    expect(find.text('منتهٍ'), findsWidgets);
    // The newest finished month is the one just before «هذا الشهر».
    final chip = find.widgetWithText(
      ChoiceChip,
      DateFormat(last.year == now.year ? 'MMMM' : 'MMMM y', 'ar').format(last),
    );
    await tester.ensureVisible(chip.first);
    await tester.pumpAndSettle();
    await tester.tap(chip.first);
    await tester.pumpAndSettle();
    expect(find.text('ميزانية ${formatMonth(last)} (منتهٍ)'), findsOneWidget);
    expect(find.text('المتوقع'), findsWidgets);
    expect(find.text(cat.name), findsWidgets);
  });

  testWidgets('budget: the chosen month stays after scrolling down and up, months go two years ahead', (tester) async {
    final s = (await tester.runAsync(seeded))!;
    await show(tester, s, const BudgetsScreen());
    final picked = DateTime(DateTime.now().year, DateTime.now().month + 2);
    // The chip of that month (finished months come before «هذا الشهر»).
    final chip = find
        .widgetWithText(
          ChoiceChip,
          DateFormat(picked.year == DateTime.now().year ? 'MMMM' : 'MMMM y', 'ar').format(picked),
        )
        .first;
    // Bring it into the row of months (built as it scrolls).
    for (
      var i = 0;
      i < 10 &&
          find
              .widgetWithText(
                ChoiceChip,
                DateFormat(picked.year == DateTime.now().year ? 'MMMM' : 'MMMM y', 'ar').format(picked),
              )
              .evaluate()
              .isEmpty;
      i++
    ) {
      await tester.drag(find.byKey(const PageStorageKey('budget-months')), const Offset(150, 0));
      await tester.pumpAndSettle();
    }

    await tester.tap(chip);
    await tester.pumpAndSettle();
    expect(find.text('الموازنة المتوقعة لشهر ${formatMonth(picked)}'), findsOneWidget);
    await tester.drag(find.byType(ListView).last, const Offset(0, -1500));
    await tester.pumpAndSettle();
    await tester.drag(find.byType(ListView).last, const Offset(0, 3000));
    await tester.pumpAndSettle();
    expect(find.text('الموازنة المتوقعة لشهر ${formatMonth(picked)}'), findsOneWidget);
    expect(tester.widget<ChoiceChip>(chip).selected, isTrue);
    expect(tester.getRect(chip).overlaps(tester.getRect(find.byType(ListView).first)), isTrue);
    if (shots) await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/budget_months.png'));
    // Swiping moves to the next month.
    await tester.fling(find.byType(ListView).last, const Offset(400, 0), 1500);
    await tester.pumpAndSettle();
    expect(find.text('الموازنة المتوقعة لشهر ${formatMonth(DateTime(picked.year, picked.month + 1))}'), findsOneWidget);
    expect(s.plans(count: 24).length, 24);
  });

  testWidgets('reconcile: a freelance receipt split in the app is one row, one tick for all its parts', (tester) async {
    final s = (await tester.runAsync(seeded))!;
    final acc = s.txns.first.accountId;
    final parts = s.txns.where((t) => t.accountId == acc && RegExp(r'fl(r2|r|2)?-').hasMatch(t.id)).toList();
    expect(parts.length, greaterThan(1));
    await show(tester, s, ReconcileScreen(accountId: acc));
    final row = find.textContaining('يشمل ${parts.length} عمليات فرعية');
    expect(row, findsOneWidget);
    await tester.ensureVisible(row);
    await tester.tap(row);
    await tester.pump();
    if (shots) await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/reconcile_group.png'));
    final box = find.ancestor(of: row, matching: find.byType(Card)).first;
    await tester.tap(find.descendant(of: box, matching: find.byType(Checkbox)).first);
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    expect(s.prefs['recon_${acc}_checked']!.split(',').toSet().containsAll(parts.map((t) => t.id)), isTrue);
  });

  testWidgets('reconcile with a bank statement: matched by day and amount, ticked automatically, differences listed', (
    tester,
  ) async {
    final s = (await tester.runAsync(seeded))!;
    final acc = s.txns.first.accountId;
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final freelanceNet = s.txns
        .where((t) => t.accountId == acc && freelanceKeyRe.hasMatch(t.id))
        .fold(0, (a, t) => a + signedFor(t, acc));
    final exp = s.categoriesOf(TxnKind.expense).first.id;
    await tester.runAsync(() async {
      // A transfer fee in the app (0.58) is the fee and its VAT in the bank (0.50 + 0.08);
      // a 100 riyal purchase may be the 40 and 60 in the bank, or not.
      await s.saveTxn(Txn(id: 'fee1', kind: TxnKind.expense, amount: 58, accountId: acc, categoryId: exp, date: now));
      await s.saveTxn(
        Txn(id: 'p100', kind: TxnKind.expense, amount: 10000, accountId: acc, categoryId: exp, date: now),
      );
    });
    final rows = [
      StmtRow(today, 850000, balance: 1000000),
      StmtRow(today, -43275, balance: 956725),
      StmtRow(today, -50, balance: 956675),
      StmtRow(today, -8, balance: 956667),
      StmtRow(today, -4000, balance: 952667),
      StmtRow(today, -6000, balance: 946667),
      StmtRow(today, freelanceNet, balance: 1000000),
      StmtRow(today, -999, balance: 999001), // not in the app
      StmtRow(today, -100, balance: 998901),
      StmtRow(today, 100, balance: 999001), // a card check, refunded
    ];
    await tester.runAsync(() async {
      final (added, had) = await s.addStatement(acc, rows);
      expect((added, had), (10, 0));
      // The same statement again (a later one covering the same days): nothing twice.
      expect(await s.addStatement(acc, rows.sublist(1, 4)), (0, 3));
    });
    var c = s.checkStatement(acc);
    expect(c.missingInApp.map((r) => r.amount), [-999]);
    expect(c.autoTicked, containsAll(['i1', 'g1', 'fee1']));
    expect(c.autoTicked, isNot(contains('p100')), reason: '40 + 60 is only possibly the 100');
    expect(c.possible.map((p) => p.why), [contains('مجموع عمليتين'), contains('استرجاع')]);
    // Days between two statements are not "missing from the statement".
    final old = s.txns.firstWhere((t) => t.id == 'old3');
    if (old.accountId == acc) {
      // An older statement, from before the app (not compared) to three months ago.
      await tester.runAsync(
        () => s.addStatement(acc, [StmtRow(DateTime(2020, 1, 5), -5000), StmtRow(old.date, -old.amount)]),
      );
      c = s.checkStatement(acc);
      expect(c.beforeStart, 1);
      final notIn = {for (final g in c.missingInStatement) ...g.map((t) => t.id)};
      expect(notIn.intersection({'old1', 'old2', 'old3'}), isEmpty);
    }
    await show(tester, s, ReconcileScreen(accountId: acc));
    expect(find.textContaining('في الكشف وليست في التطبيق (1)'), findsOneWidget);
    if (shots) await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/reconcile_statement.png'));
    // Unticking an automatic one is kept.
    for (var i = 0; i < 20 && find.text('طوبقت آلياً مع الكشف').evaluate().isEmpty; i++) {
      await tester.drag(find.byType(Scrollable).first, const Offset(0, -300));
      await tester.pump();
    }
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -300));
    await tester.pumpAndSettle();
    if (shots) await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/reconcile_auto.png'));
    final card = find.ancestor(of: find.text('طوبقت آلياً مع الكشف').first, matching: find.byType(Card)).first;
    await tester.tapAt(tester.getCenter(find.descendant(of: card, matching: find.byType(Checkbox)).first));
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    expect(s.prefs['recon_${acc}_unauto'], isNotNull);
    // The missing one opens filled in: the account, the day and the amount.
    await tester.scrollUntilVisible(
      find.textContaining('في الكشف وليست في التطبيق'),
      -300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ListTile, formatShortDate(today)).first);
    await tester.pumpAndSettle();
    expect(find.byType(AddTxnScreen), findsOneWidget);
    expect(find.text('9.99'), findsOneWidget);
  });

  testWidgets('shopping list: the brand is written beside the product, clear to see', (tester) async {
    final s = (await tester.runAsync(seeded))!;
    await tester.runAsync(() async {
      await s.saveShopItem(const ShopItem(id: 'm', name: 'حليب', stdQty: 2, qty: 'لتر'));
      await s.saveBrand(
        const ShopBrand(id: 'mb', itemId: 'm', brand: 'المراعي', size: '2 لتر', price: 1100, preferred: true),
      );
      await s.saveShopItem(const ShopItem(id: 'b', name: 'خبز'));
      await s.setNeeded(s.shopItem('m')!, true);
      await s.setNeeded(s.shopItem('b')!, true);
    });
    await show(
      tester,
      s,
      Scaffold(body: ListView(children: [for (final i in s.shoppingList) ShopItemTile(i, inventory: false)])),
      name: 'shop_brand',
    );
    expect(find.text('حليب - المراعي 2 لتر', findRichText: true), findsOneWidget);
  });

  testWidgets('pasted shopping list: same names taken, a slip asks first, unknown can be added', (tester) async {
    final s = (await tester.runAsync(seeded))!;
    await tester.runAsync(() async {
      await s.saveShopItem(const ShopItem(id: 'm', name: 'حليب طازج'));
      await s.saveShopItem(const ShopItem(id: 'b', name: 'خبز'));
    });
    await show(tester, s, const ShopPasteScreen());
    await tester.enterText(find.byType(TextField), '2 الخبز\nحلييب طازج\nشامبو');
    await tester.tap(find.text('طابق مع أصنافي'));
    await tester.pump();
    expect(find.text('هل تقصد «حليب طازج»؟'), findsOneWidget);
    expect(find.textContaining('أكّد المقترحات'), findsOneWidget);
    await tester.tap(find.text('نعم'));
    await tester.pump();
    await tester.tap(find.text('أضفه صنفاً'));
    await tester.pump();
    await tester.tap(find.text('أضف إلى قائمة التسوق (3)'));
    for (var i = 0; i < 10; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump();
    }
    expect(s.shopItem('b')!.needed, isTrue);
    expect(s.shopItem('b')!.wantQty, 2);
    expect(s.shopItem('m')!.needed, isTrue);
    expect(s.shopItems.where((i) => i.name == 'شامبو' && i.needed), hasLength(1));
  });

  testWidgets('reconcile: ticks are kept after leaving, each row shows hour and balance, all cleared at once', (
    tester,
  ) async {
    final s = (await tester.runAsync(seeded))!;
    final acc = s.txns.first.accountId;
    await show(tester, s, ReconcileScreen(accountId: acc));
    await tester.enterText(find.byType(TextField).first, '1000');
    await tester.pump();
    // The rows are under the cards (the unreconciled-months warning, the close card).
    Future<void> toRows() async {
      for (var i = 0; i < 20 && find.byType(Checkbox).evaluate().isEmpty; i++) {
        await tester.drag(find.byType(Scrollable).first, const Offset(0, -200));
        await tester.pump();
      }
    }

    await toRows();
    final boxes = find.byType(Checkbox);
    expect(boxes, findsWidgets);
    expect(find.textContaining('الرصيد '), findsWidgets);
    // Next to the box, not on it: still ticks (below the month's close card).
    await tester.ensureVisible(boxes.first);
    await tester.pump();
    await tester.tapAt(tester.getCenter(boxes.first) + const Offset(0, 28));
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    expect(s.prefs['recon_${acc}_checked'], isNotNull);
    if (shots) await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/reconcile_rows.png'));
    // Leave and come back: the tick and the balance written are still there.
    await show(tester, s, ReconcileScreen(accountId: acc));
    expect(find.text('1000'), findsOneWidget);
    await toRows();
    expect(tester.widget<Checkbox>(find.byType(Checkbox).first).value, isTrue);
    await tester.tap(find.byTooltip('مسح كل التصحيحات'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('امسح'));
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pump();
    expect(s.prefs['recon_${acc}_checked'], isNull);
    expect(tester.widget<Checkbox>(find.byType(Checkbox).first).value, isFalse);
  });

  testWidgets('the hour of an operation can be seen and changed', (tester) async {
    final s = (await tester.runAsync(seeded))!;
    final t = s.txns.first;
    await show(tester, s, AddTxnScreen(existing: t));
    expect(find.text('الساعة'), findsOneWidget);
  });

  testWidgets('a record saved as a bill payment by mistake can be separated from the bill', (tester) async {
    final s = (await tester.runAsync(seeded))!;
    final cat = s.categoriesOf(TxnKind.expense).first.id;
    final due = DateTime.now().add(const Duration(days: 3));
    await tester.runAsync(() async {
      await s.saveRecurring(
        Recurring(
          id: 'inst',
          kind: TxnKind.expense,
          amount: 50000,
          accountId: s.accounts.first.id,
          categoryId: cat,
          frequency: Frequency.monthly,
          startDate: due,
          nextDate: due,
          confirm: true,
        ),
      );
      await s.payBillPartly(s.recurring.firstWhere((r) => r.id == 'inst'), 20000, accountId: s.accounts.first.id);
    });
    final r = s.recurring.firstWhere((r) => r.id == 'inst');
    expect(s.billPaidPart(r), 20000);
    final paid = s.txns.firstWhere((t) => t.id.startsWith('r-inst-'));
    await show(tester, s, AddTxnScreen(existing: paid));
    await tester.tap(find.text('ليست سداداً لها'));
    await tester.pump();
    expect(find.textContaining('ستُفصل عن'), findsOneWidget);
    final save = find.text('حفظ');
    await tester.scrollUntilVisible(save, 300, scrollable: find.byType(Scrollable).first);
    await tester.pump();
    await tester.tap(save);
    for (var i = 0; i < 12; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
      await tester.pump();
    }
    expect(s.txns.where((t) => t.id.startsWith('r-inst-')), isEmpty);
    expect(s.txns.where((t) => t.amount == 20000 && t.categoryId == cat), isNotEmpty, reason: 'the expense stays');
    expect(s.billLeft(s.recurring.firstWhere((r) => r.id == 'inst')), 50000);
  });

  testWidgets('add form: calculator and a quick transaction', (tester) async {
    final s = await tester.runAsync(seeded);
    final q = s!.quickTxns().first;
    await show(tester, s, AddTxnScreen(quick: q), name: 'add_quick');
    expect(find.textContaining('المعتاد'), findsOneWidget);
    await show(tester, s, const AddTxnScreen());
    await tester.enterText(find.byType(TextField).first, '35');
    await tester.tap(find.text('+'));
    await tester.pump();
    await tester.enterText(find.byType(TextField).first, '35+12.5');
    await tester.pump();
    expect(find.textContaining('47.5'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a caught ATM message becomes a transfer to cash on its date', (tester) async {
    final s = await tester.runAsync(seeded);
    final bank = s!.accounts.first;
    await tester.runAsync(() async {
      await s.saveAccount(
        Account(id: 'rajhi', name: 'الراجحي', type: AccountType.bank, openingBalance: 500000, color: 0xFF1565C0),
      );
      await s.setPref('card_4321', 'rajhi');
    });
    final when = DateTime.now().subtract(const Duration(days: 1));
    final body = 'سحب صراف آلي\nبطاقة:4321;مدى\nمبلغ:SAR 300\nفي:${dayString(when).substring(2)} 14:20';
    final msg = BankMessage('m1', 'AlRajhiBank', body, DateTime.now(), parseBankSms(body));
    await show(tester, s, AddTxnScreen(bankMessage: msg), name: 'add_sms');
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('الراجحي'), findsWidgets);
    expect(find.textContaining('من رسالة البنك'), findsOneWidget);
    expect(find.text(bank.name), findsWidgets, reason: 'the only cash account receives it');
    expect(find.text(formatShortDate(when)), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('both banks\' messages of a transfer: one row, one transfer, and nothing left to record', (tester) async {
    final s = await tester.runAsync(seeded);
    await tester.runAsync(() async {
      for (final (id, name) in [('rajhi', 'الراجحي'), ('inma', 'الإنماء')]) {
        await s!.saveAccount(
          Account(id: id, name: name, type: AccountType.bank, openingBalance: 500000, color: 0xFF1565C0),
        );
      }
      await s!.setPref('card_4321', 'inma');
      await s.setPref('sms_AlRajhi', 'rajhi');
    });
    const outText = 'حوالة صادرة\nمن:4321\nمبلغ:SAR 510\nالى:8765';
    const inText = 'حوالة محلية واردة\nمبلغ:SAR 510\nالى8765\nمن4321';
    final now = DateTime.now();
    final got = BankMessage('in', 'AlRajhi', inText, now, parseBankSms(inText));
    final msg = BankMessage('out', 'Alinma', outText, now, parseBankSms(outText), twin: got);
    expect(s!.transferInBank(got.parsed!, got.sender, now), isFalse);

    BankInbox.messages.value = [msg];
    addTearDown(() => BankInbox.messages.value = []);
    await show(tester, s, const HomeScreen(), name: 'bank_transfer');
    expect(find.textContaining('تحويل بين حساباتك'), findsOneWidget);
    expect(find.textContaining('من Alinma إلى AlRajhi'), findsOneWidget);

    await show(tester, s, AddTxnScreen(bankMessage: msg), name: 'bank_transfer_form');
    await tester.pump(const Duration(milliseconds: 300));
    final save = find.text('حفظ').last;
    await tester.ensureVisible(save);
    await tester.runAsync(() async {
      await tester.tap(save);
      await Future<void>.delayed(const Duration(milliseconds: 500));
    });
    await tester.pump();
    final t = s.txns.firstWhere((t) => t.amount == 51000);
    expect((t.kind, t.accountId, t.toAccountId), (TxnKind.transfer, 'inma', 'rajhi'));
    expect(s.prefs['card_8765'], 'rajhi');
    // Both messages were its own: the same sum again is another transfer.
    expect(s.transferInBank(got.parsed!, got.sender, now), isFalse);

    // Two messages not matched: once the first is recorded, the second goes.
    await tester.runAsync(
      () => s.saveTxn(
        Txn(id: 'by-hand', kind: TxnKind.transfer, amount: 51000, accountId: 'inma', toAccountId: 'rajhi', date: now),
      ),
    );
    s.sawBankSides('by-hand', [TxnKind.expense]);
    expect(s.transferInBank(msg.parsed!, msg.sender, now), isFalse, reason: 'sent again');
    expect(s.transferInBank(got.parsed!, got.sender, now.add(const Duration(hours: 1))), isFalse);
    expect(s.transferInBank(got.parsed!, got.sender, now), isTrue);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a purchase at a known place gets the category chosen there before', (tester) async {
    final s = await tester.runAsync(seeded);
    final cat = s!.categories.firstWhere((c) => c.kind == TxnKind.expense);
    await tester.runAsync(() => s.setPref('place_expense_${placeKey('PANDA 0231')}', cat.id));
    const body = 'شراء عبر نقاط البيع\nبطاقة:4321;مدى\nمبلغ:SAR 85.50\nلدى:PANDA 0457';
    final msg = BankMessage('m2', 'AlRajhiBank', body, DateTime.now(), parseBankSms(body));
    await show(tester, s, AddTxnScreen(bankMessage: msg));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.textContaining('حسب اختيارك السابق'), findsOneWidget);
    final chip = tester.widget<ChoiceChip>(find.widgetWithText(ChoiceChip, cat.name));
    expect(chip.selected, isTrue);
  });

  testWidgets('a bank message paying a debt: debts in the list, the matching one first', (tester) async {
    final s = await tester.runAsync(seeded);
    final d = s!.debt('d1')!;
    final left = s.remainingOf(d);
    expect(BillMessages.matchesAmount(left + 115, left), isTrue);
    expect(BillMessages.matchesAmount(left + 116, left), isFalse);
    expect(s.debtMatches(d, left + 115), isTrue);
    final body = 'حوالة صادرة\nبطاقة:4321;مدى\nمبلغ:SAR ${(left + 115) / 100}\nإلى:سعد';
    final msg = BankMessage('m3', 'AlRajhiBank', body, DateTime.now(), parseBankSms(body));
    await show(tester, s, AddTxnScreen(bankMessage: msg));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('هل هي فاتورة أو اشتراك أو دين؟'), findsOneWidget);
    expect(find.textContaining('المطابق لمبلغ الرسالة'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('family requests from every space, late ones marked; the notification log', (tester) async {
    final s = await tester.runAsync(seeded);
    await tester.runAsync(() async {
      s!.whoAmI = () => 'mohamed';
      await s.db.addSpace(const Space(id: 'f-1', name: 'بيتنا', kind: 'family'));
      await s.db.addSpace(const Space(id: 'f-2', name: 'بيت أهلي', kind: 'family'));
      await s.load();
      await s.selectListSpace('f-1');
      await s.saveShopItem(const ShopItem(id: 'r1', name: 'حليب', needed: true, requestedBy: 'sara', stdQty: 2));
      await s.saveShopItem(const ShopItem(id: 'r2', name: 'خبز', needed: true, requestedBy: 'sara'));
      for (var i = 0; i < 6; i++) {
        await s.saveShopItem(ShopItem(id: 'x$i', name: 'صنف $i', needed: true, requestedBy: 'sara'));
      }
      await s.saveShopItem(const ShopItem(id: 'mine', name: 'قهوة', needed: true));
      await s.selectListSpace('f-2');
      await s.saveShopItem(const ShopItem(id: 'r3', name: 'أرز', needed: true, requestedBy: 'ahmad'));
      await s.setPeople({'sara': 'سارة', 'ahmad': 'أحمد'});
      final old = DateTime.now().subtract(const Duration(days: 2)).toIso8601String();
      await s.db.setMeta('req_first', '{"r1":"$old","mine":"$old"}');
      await s.trackRequestTimes();
      await s.setRequestReminder(hour: 18, lateHours: 24);
      await s.logNotif('طلب سارة 2 صنف', 'حليب، خبز', 'shop');
    });
    expect(s!.allRequests.length, 9);
    expect(s.isLate(s.allRequests.firstWhere((i) => i.id == 'r1')), isTrue);
    expect(s.isLate(s.allRequests.firstWhere((i) => i.id == 'r2')), isFalse);
    await show(
      tester,
      s,
      const Scaffold(body: SingleChildScrollView(child: FamilyRequestsCard())),
      name: 'requests',
    );
    expect(find.text('بيتنا'), findsOneWidget);
    expect(find.text('بيت أهلي'), findsOneWidget);
    // Late ones in red, the owner's own items too.
    expect(s.isLate(s.familyNeeds.firstWhere((i) => i.id == 'mine')), isTrue);
    expect(find.textContaining('2 متأخر'), findsOneWidget);
    // 5 of each family first, then «رؤية الكل» shows the rest on the same page.
    expect(find.text('رؤية الكل (9)'), findsOneWidget);
    expect(find.text('صنف 5'), findsNothing);
    expect(find.text('طلبات مشتريات العائلة (10)'), findsOneWidget);
    expect(find.text('9 في القائمة · 8 من العائلة'), findsOneWidget);
    await tester.tap(find.text('رؤية الكل (9)'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('صنف 5'), findsOneWidget);
    expect(find.text('عرض أقل'), findsOneWidget);
    if (shots) await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/requests_all.png'));
    await show(tester, s, const NotifLogScreen(), name: 'notif_log');
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pump();
    expect(find.text('طلب سارة 2 صنف'), findsOneWidget);
    // On «بيت أهلي»'s list: the requests waiting in «بيتنا», a tap away.
    expect(s.listSpaceId, 'f-2');
    await show(tester, s, const Scaffold(body: OtherListsRequests()));
    expect(find.text('9 طلبات في قائمة «بيتنا»'), findsOneWidget, reason: 'my own «قهوة» counts');
    expect(find.textContaining('أنت'), findsOneWidget);
    expect(find.text('كل القوائم معاً'), findsNothing, reason: 'it is in the lists menu');
    expect(find.textContaining('أحمد'), findsNothing, reason: 'the open list is not repeated');
    await tester.tap(find.text('افتحها'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 100)));
    await tester.pump();
    expect(s.listSpaceId, 'f-1');
    expect(find.text('طلب في قائمة «بيت أهلي»'), findsOneWidget);
    // Every list together: the same product twice, each ticked and bought on its own.
    await tester.runAsync(() async {
      await s.selectListSpace('f-2');
      await s.saveShopItem(const ShopItem(id: 'r4', name: 'حليب', needed: true, requestedBy: 'ahmad'));
      await s.selectListSpace('f-1');
    });
    final all = s.allListsNeeded;
    expect(all.where((i) => i.name == 'حليب').map((i) => i.spaceId), ['f-1', 'f-2'], reason: 'side by side');
    expect(all.length, 11);
    await show(tester, s, const AllListsScreen());
    expect(find.text('بيت أهلي'), findsNWidgets(2));
    await tester.tap(find.byKey(const ValueKey('all-r4')));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pump();
    expect(s.allShopItems.firstWhere((i) => i.id == 'r4').inCart, isTrue);
    expect(s.allShopItems.firstWhere((i) => i.id == 'r1').inCart, isFalse, reason: 'the other «حليب» is apart');
    final n = await tester.runAsync(
      () => s.finishAllLists(amount: 0, accountId: '', categoryId: null, date: DateTime.now()),
    );
    expect(n, 1);
    expect(s.allShopItems.firstWhere((i) => i.id == 'r4').needed, isFalse);
    expect(s.allShopItems.firstWhere((i) => i.id == 'r4').spaceId, 'f-2');
    expect(s.listSpaceId, 'f-1', reason: 'the list on screen stays');
    expect(s.shopItems.any((i) => i.id == 'r1' && i.needed), isTrue);
  });

  testWidgets('freelance form asks before leaving with something typed', (tester) async {
    final s = await tester.runAsync(seeded);
    await show(
      tester,
      s!,
      Builder(
        builder: (c) => Scaffold(
          body: TextButton(
            onPressed: () => Navigator.of(c).push(MaterialPageRoute(builder: (_) => const FreelanceForm())),
            child: const Text('open'),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    // Nothing typed: back leaves at once.
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.text('open'), findsOneWidget);
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).first, '500');
    await tester.binding.handlePopRoute();
    await tester.pumpAndSettle();
    expect(find.byType(AlertDialog), findsOneWidget);
  });

  testWidgets('lists with the Arabic typeface', (tester) async {
    final s = await tester.runAsync(seeded);
    await show(tester, s!, const TxnsScreen(), name: 'txns');
    // Account and category are visible without scrolling past the transaction kinds.
    expect(find.text('كل الحسابات'), findsOneWidget);
    expect(find.text('كل التصنيفات'), findsOneWidget);
    expect(find.byTooltip('مسح البحث والفلاتر'), findsNothing);
    await tester.tap(find.text('مصروف').first);
    await tester.enterText(find.byType(TextField).first, 'قهوة');
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byTooltip('مسح البحث والفلاتر'), findsOneWidget);
    expect(find.text('2'), findsWidgets);
    if (shots) await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/txns_filtered.png'));
    await tester.tap(find.byTooltip('مسح البحث والفلاتر'));
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.byTooltip('مسح البحث والفلاتر'), findsNothing);
    expect(find.text('قهوة'), findsNothing);
    await show(tester, s, const FreelanceScreen(), name: 'freelance');
    expect(find.textContaining('العملاء هذا الأسبوع'), findsOneWidget);
    await show(tester, s, const ReportsScreen(), name: 'reports');
    // Income by category like the expenses, and the freelance income chart.
    await tester.scrollUntilVisible(find.text('الدخل حسب التصنيف'), 300, scrollable: find.byType(Scrollable).first);
    await tester.pump();
    if (shots) await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/reports_income.png'));
    if (s.freelanceVisible) {
      await tester.scrollUntilVisible(find.text('دخل العمل الحر'), 300, scrollable: find.byType(Scrollable).first);
      await tester.pump(const Duration(milliseconds: 600));
      if (shots) await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/reports_freelance.png'));
      await tester.tap(find.text('الشهر').first);
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 600));
      await tester.pump(const Duration(milliseconds: 600));
      expect(find.textContaining('في يوم العمل'), findsOneWidget);
      if (shots) await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/reports_freelance_month.png'));
    }
    await tester.runAsync(() => s.deleteTxn('g1'));
    await tester.runAsync(() => s.db.txnChanges());
    await show(tester, s, const ChangeLogScreen(), name: 'change_log');
  });

  test('delete can be undone; search and checks', () async {
    final s = await seeded();
    final before = s.totalBalance;
    await s.deleteTxn('g1');
    expect(s.totalBalance, before + 43275);
    await s.restoreTxn('g1');
    expect(s.totalBalance, before);
    expect(s.txns.any((t) => t.id == 'g1'), isTrue);

    await s.deleteRecurring('r1');
    expect(s.recurring, isEmpty);
    await s.restoreRow('recurring', 'r1');
    expect(s.recurring.single.id, 'r1');
    expect(s.yearlyCost(s.recurring.single), 54000);

    expect(s.checkRecords(), isEmpty);
    expect(s.unusualSpending().single.usual, 12000);
    final f = s.monthForecast();
    expect(f.endBalance, s.monthOutlook().balanceAfter - f.perDay * f.daysLeft);
    final q = s.quickTxns().first;
    expect(q.note, 'قهوة');
    expect(q.amount, 1850);
    expect(s.clientTotals(s.freelanceReceipts).first.client, 'شركة النور');
    expect(s.accountBalanceAt(s.accounts.first.id, DateTime.now()), s.balanceOf(s.accounts.first.id));

    await s.setNavTabs([NavTab.txns, NavTab.reports]);
    expect(s.navTabs, [NavTab.txns, NavTab.reports]);
    await s.load();
    expect(s.navTabs, [NavTab.txns, NavTab.reports]);
    expect(s.homeOrder.length, HomeCard.values.length);
  });

  test('a debt paid beyond its amount is reported', () async {
    final s = await seeded();
    await s.addPayment(s.debt('d1')!, 95000, s.accounts.first.id, DateTime.now(), '');
    expect(s.checkRecords().single.title, 'دين سُدد أكثر من قيمته');
  });

  testWidgets('month close: the finished month is closed from the reconcile screen, then its operations are locked', (
    tester,
  ) async {
    final s = (await tester.runAsync(seeded))!;
    final acc = s.txns.first.accountId;
    final n = DateTime.now();
    final last = DateTime(n.year, n.month - 1, 15);
    final cat = s.categoriesOf(TxnKind.expense).first.id;
    final old = Txn(id: 'old', kind: TxnKind.expense, amount: 5000, accountId: acc, categoryId: cat, date: last);
    await tester.runAsync(() async {
      // Only last month to close: nothing earlier in the account.
      for (final t in s.txns.where((t) => t.date.isBefore(DateTime(n.year, n.month - 1))).toList()) {
        await s.deleteTxn(t.id);
      }
      await s.saveTxn(old);
    });
    final month = DateTime(last.year, last.month);
    expect(s.nextToClose(acc), month);
    await show(tester, s, ReconcileScreen(accountId: acc));
    final name = formatMonth(month);
    expect(find.text('إقفال $name'), findsOneWidget);
    // The warning names the account whose finished month is not closed.
    final accName = s.account(acc)!.name;
    final warn = find.textContaining('لم يُطابَق بعد انتهاء الشهر');
    expect(warn, findsOneWidget);
    expect(find.descendant(of: find.byType(Card), matching: find.text(accName)), findsWidgets);
    // The bank's balance at the month's end, as in the app: the close button is on.
    final bal = s.accountBalanceAt(acc, DateTime(month.year, month.month + 1, 0));
    final field = find.widgetWithText(
      TextField,
      'رصيد الحساب في ${formatShortDate(DateTime(month.year, month.month + 1, 0))}',
    );
    await tester.enterText(field, (bal / 100).toStringAsFixed(2));
    await tester.pump();
    final close = find.text('أقفل $name');
    await tester.ensureVisible(close);
    await tester.pump();
    await tester.tap(close);
    await tester.pumpAndSettle();
    await tester.tap(find.text('أقفل').last);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 200)));
    await tester.pumpAndSettle();
    expect(s.closedThrough(acc), month);
    expect(find.text('أرشيف المطابقة'), findsOneWidget);
    expect(
      find.text('آخر مُقفل ${formatMonth(month)}، التالي ${formatMonth(DateTime(month.year, month.month + 1))}'),
      findsNothing,
    );
    expect(s.nextToClose(acc), isNull, reason: 'no finished month left, so not in the warning');

    // Its operation can't be changed now.
    await show(tester, s, AddTxnScreen(existing: s.txns.firstWhere((t) => t.id == 'old')));
    await tester.tap(find.byTooltip('حذف'));
    await tester.pumpAndSettle();
    expect(find.text('هذه العملية في شهر مقفل'), findsOneWidget);
    await tester.tap(find.text('حسناً'));
    await tester.pumpAndSettle();
    expect(s.txns.any((t) => t.id == 'old'), isTrue);
  });

  testWidgets('reconcile: all accounts match up to now in one step, with undo; cash says «الحساب» not «البنك»', (
    tester,
  ) async {
    final s = (await tester.runAsync(seeded))!;
    final n = DateTime.now();
    const bank = 'bank1';
    final cat = s.categoriesOf(TxnKind.expense).first.id;
    late String cash;
    await tester.runAsync(() async {
      for (final (id, name) in [(bank, 'الإنماء'), ('bank2', 'الراجحي')]) {
        await s.saveAccount(
          Account(id: id, name: name, type: AccountType.bank, openingBalance: 250000, color: 0xFF1E88E5),
        );
      }
      cash = s.activeAccounts.where((a) => a.type == AccountType.cash).firstOrNull?.id ?? 'cash1';
      if (s.account(cash) == null) {
        await s.saveAccount(
          Account(id: cash, name: 'نقدية', type: AccountType.cash, openingBalance: 10000, color: 0xFF78909C),
        );
      }
      for (final a in [bank, cash]) {
        for (final (k, d) in [('old', DateTime(n.year, n.month - 2, 15)), ('new', DateTime(n.year, n.month, 1))]) {
          await s.saveTxn(Txn(id: '$k-$a', kind: TxnKind.expense, amount: 500, accountId: a, categoryId: cat, date: d));
        }
      }
      await s.setPref('recon_${bank}_bank', '12');
    });
    final prev = DateTime(n.year, n.month - 1);
    expect(s.nextToClose(bank), isNotNull);
    expect(s.nextToClose(cash), isNotNull);

    await show(tester, s, ReconcileScreen(accountId: bank), name: 'reconcile_bank');
    expect(find.text('الرصيد في البنك'), findsOneWidget);
    await show(tester, s, ReconcileScreen(accountId: cash), name: 'reconcile_cash');
    expect(find.text('الرصيد في الحساب'), findsOneWidget);
    expect(find.textContaining('البنك'), findsNothing);

    Future<void> settle() async {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 400)));
      await tester.pumpAndSettle();
    }

    await tester.tap(find.text('كل الحسابات مطابقة حتى الآن'));
    await tester.pumpAndSettle();
    if (shots) await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/reconcile_all.png'));
    // An account that does not match is left out.
    await tester.tap(find.widgetWithText(CheckboxListTile, 'الراجحي'));
    await tester.pump();
    await tester.tap(find.text('نعم، مطابقة'));
    await settle();
    for (final a in [bank, cash]) {
      expect(s.closedThrough(a), prev);
      expect(s.nextToClose(a), isNull);
      expect(s.prefs['recon_${a}_checked'], contains('new-$a'));
      expect(s.prefs['recon_${a}_checked'], isNot(contains('old-$a')));
      expect(s.matchedAt(a)!.balance, s.accountBalanceAt(a, n));
    }
    expect(s.prefs['recon_${bank}_bank'], isNull);
    expect(s.matchedAt('bank2'), isNull);
    expect(find.textContaining('آخر تأكيد للمطابقة'), findsOneWidget);
    if (shots) await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/reconcile_all_done.png'));

    await tester.tap(find.byType(SnackBarAction));
    await settle();
    for (final a in [bank, cash]) {
      expect(s.closedThrough(a), isNull);
      expect(s.matchedAt(a), isNull);
    }
    expect(s.prefs['recon_${bank}_bank'], '12');
  });
}
