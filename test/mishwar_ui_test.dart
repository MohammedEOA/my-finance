import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:my_finance/data/db.dart';
import 'package:my_finance/data/models.dart';
import 'package:my_finance/main.dart' show appTheme;
import 'package:my_finance/mishwar/geo.dart';
import 'package:my_finance/mishwar/english.dart' show specialistMessage;
import 'package:my_finance/mishwar/models.dart';
import 'package:my_finance/mishwar/parser.dart' show districtAt;
import 'package:my_finance/mishwar/smart.dart' show SmartEngine;
import 'package:my_finance/mishwar/store.dart';
import 'package:my_finance/mishwar/finance.dart';
import 'package:my_finance/mishwar/ui/history_screen.dart';
import 'package:my_finance/mishwar/ui/lessons_screen.dart';
import 'package:my_finance/mishwar/ui/lists_screen.dart';
import 'package:my_finance/mishwar/ui/report_screen.dart';
import 'package:my_finance/mishwar/ui/widgets.dart';
import 'package:my_finance/mishwar/ui/trip_screen.dart';
import 'package:my_finance/state/app_state.dart';
import 'package:my_finance/util/format.dart' show formatMoney;
import 'package:my_finance/state/freelance.dart';
import 'package:my_finance/state/forecast.dart';
import 'package:my_finance/state/prefs.dart';
import 'package:my_finance/state/reports.dart';
import 'package:my_finance/ui/budgets_screen.dart';
import 'package:my_finance/ui/feedback.dart';
import 'package:my_finance/ui/freelance_screen.dart';
import 'package:my_finance/ui/reports_screen.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// The trips inside «العمل الحر», pressed through like a person would.
/// With SHOTS=1 and --update-goldens the pages are saved in test/shots/.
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

  Future<(AppState, MishwarStore)> seeded({String user = 'mohammedeoa'}) async {
    await databaseFactoryFfi.deleteDatabase(inMemoryDatabasePath);
    final db = await AppDatabase.open(factory: databaseFactoryFfi, path: inMemoryDatabasePath);
    final s = AppState(db)..whoAmI = () => user;
    await s.load();
    final m = MishwarStore(db);
    await m.load();
    m.specialists.addAll([
      Specialist(id: 'a', name: 'سارة', fee: 15000, loc: const LatLng(24.70, 46.60)),
      Specialist(id: 'b', name: 'نورة', fee: 15000, loc: const LatLng(24.80, 46.70)),
      Specialist(id: 'c', name: 'أحمد', male: true, fee: 10000),
    ]);
    m.districts.add(
      District(id: 'd1', name: 'الملقا', price: 3000, polyText: '24.80,46.55\n24.80,46.65\n24.75,46.65\n24.75,46.55'),
    );
    await m.save(now: true);
    return (s, m);
  }

  Future<void> settle(WidgetTester tester) async {
    await tester.pump();
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  Future<void> show(WidgetTester tester, AppState s, MishwarStore m, Widget page) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      MultiProvider(
        providers: [
          ChangeNotifierProvider<AppState>.value(value: s),
          ChangeNotifierProvider<MishwarStore>.value(value: m),
        ],
        child: MaterialApp(
          key: UniqueKey(),
          debugShowCheckedModeBanner: false,
          scaffoldMessengerKey: messengerKey,
          locale: const Locale('ar'),
          supportedLocales: const [Locale('ar')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          theme: appTheme(Brightness.light),
          home: page,
        ),
      ),
    );
    await settle(tester);
  }

  /// The page's own list (the open trips' chips scroll sideways above it).
  final vscroll = find.byWidgetPredicate((w) => w is Scrollable && w.axisDirection == AxisDirection.down).first;

  Future<void> shot(WidgetTester tester, String name) async {
    if (shots) await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/$name.png'));
  }

  testWidgets('the open session refreshes elapsed minutes while visible', (tester) async {
    final (s, m) = (await tester.runAsync(seeded))!;
    final start = DateTime.now().subtract(const Duration(minutes: 2, seconds: 10));
    final t = Trip(id: 'session', no: 1, createdAt: start, done: true, doneAt: start);
    m.trips.add(t);
    await show(
      tester,
      s,
      m,
      Scaffold(
        body: SingleChildScrollView(child: SessionCard(trip: t)),
      ),
    );
    expect(find.text('الجلسة الجارية'), findsOneWidget);
    expect(find.textContaining('مضى 2'), findsOneWidget);

    t.doneAt = start.subtract(const Duration(minutes: 2));
    await tester.pump(const Duration(seconds: 1));
    expect(find.textContaining('مضى 4'), findsOneWidget);
    final open = find.text('افتح الجلسة');
    await tester.ensureVisible(open);
    await tester.tap(open);
    await settle(tester);
    // The page transition is longer than one settle: the card under it is then offstage.
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(TripDetailScreen), findsOneWidget);
    expect(find.text('افتح الجلسة'), findsNothing);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('the way back to a session opens the link of an approximate customer', (tester) async {
    final (s, m) = (await tester.runAsync(seeded))!;
    final opened = <String>[];
    const channel = MethodChannel('plugins.flutter.io/url_launcher');
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, (call) async {
      opened.add('${(call.arguments as Map)['url']}');
      return true;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(channel, null));
    const link = 'https://maps.app.goo.gl/xEiHs4E4Ri2R37Z6A';
    final now = DateTime.now();
    final t = Trip(
      id: 'approx',
      no: 1,
      createdAt: now,
      done: true,
      doneAt: now,
      dests: [Dest(id: 'd', locRaw: link, loc: const LatLng(21.4966, 39.2505, approx: true))],
    );
    m.trips.add(t);
    await show(
      tester,
      s,
      m,
      Scaffold(
        body: SingleChildScrollView(child: SessionCard(trip: t)),
      ),
    );
    await tester.tap(find.byTooltip('الطريق إلى موقع الجلسة'));
    await settle(tester);
    expect(opened, [link]);
    await tester.pumpWidget(const SizedBox.shrink());
  });

  testWidgets('late reasons: set up once, picked for a late trip, changed from its page', (tester) async {
    final (s, m) = (await tester.runAsync(seeded))!;
    m.addExcuse(arrive: true);
    m.editExcuse(m.excuses.last, 'زحمة طريق غير متوقعة');
    m.addExcuse(arrive: true);
    m.editExcuse(m.excuses.last, 'العميل غيّر الموقع');
    m.addExcuse(arrive: false);
    m.editExcuse(m.excuses.last, 'العميل طلب وقتاً إضافياً');
    final due = DateTime(2026, 11, 26, 18);
    final t = Trip(
      id: 'late',
      no: 3,
      createdAt: due.subtract(const Duration(hours: 1)),
      done: true,
      dueAt: due,
      doneAt: due.add(const Duration(minutes: 25)),
      sessionEnd: due.add(const Duration(minutes: 25 + 90)),
      specs: [TripSpec(sid: 'a', name: 'سارة')],
      dests: [Dest(id: 'd', amount: 50000, hours: 1)],
    );
    m.trips.add(t);
    await show(tester, s, m, const TripListsScreen());
    await tester.scrollUntilVisible(find.text('عذر للمدة'), 300, scrollable: vscroll);
    await tester.ensureVisible(find.text('أعذار التأخير'));
    await settle(tester);
    await tester.drag(vscroll, const Offset(0, 200));
    await settle(tester);
    await shot(tester, 'excuses-settings');

    await show(tester, s, m, TripDetailScreen(tripId: t.id));
    expect(find.text('بلا عذر (يُحسب)'), findsNWidgets(2));
    await tester.tap(find.text('عذر التأخر في الوصول'));
    await settle(tester);
    await shot(tester, 'excuses-pick');
    await tester.tap(find.text('زحمة طريق غير متوقعة'));
    await settle(tester);
    expect((t.excuseArrive, t.excuseArriveText, t.arriveCounted), (true, 'زحمة طريق غير متوقعة', 0));
    await tester.tap(find.text('عذر زيادة المدة'));
    await settle(tester);
    await tester.tap(find.text('العميل طلب وقتاً إضافياً'));
    await settle(tester);
    expect((t.excuseSession, t.sessionLate), (true, 0));
    await shot(tester, 'excuses-trip');
    // Back to counted.
    await tester.tap(find.text('عذر التأخر في الوصول'));
    await settle(tester);
    await tester.tap(find.text('لا يوجد عذر (يُحسب تأخيراً)'));
    await settle(tester);
    expect((t.excuseArrive, t.arriveCounted), (false, 25));
  });

  testWidgets('session fees: set up once, ticked on a trip with its amount and account', (tester) async {
    final (s, m) = (await tester.runAsync(seeded))!;
    m.addSessionFee('رسوم المنصة', 2000);
    await show(tester, s, m, const TripListsScreen());
    await tester.scrollUntilVisible(find.text('رسوم جديدة'), 300, scrollable: vscroll);
    await tester.ensureVisible(find.text('رسوم الجلسات'));
    await settle(tester);
    await tester.drag(vscroll, const Offset(0, 300));
    await settle(tester);
    await shot(tester, 'fees-settings');

    await show(tester, s, m, const FreelanceScreen());
    await tester.tap(find.text('إضافة مشوار'));
    await settle(tester);
    await tester.enterText(
      find.widgetWithText(TextField, 'رسالة الطلب'),
      '0551234567\nمساج علاجي\n500 ريال\nسارة ونورة\nالساعة 6 مساء\nحي الملقا',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'موقع العميل (رابط قوقل ماب أو لوكيشن واتساب)'),
      'https://maps.google.com/?q=24.77,46.60',
    );
    await tester.tap(find.text('اقرأ الطلب وابدأ'));
    await settle(tester);
    await tester.ensureVisible(find.text('صحيح، ابدأ المشوار'));
    await settle(tester);
    await tester.tap(find.text('صحيح، ابدأ المشوار'));
    await settle(tester);
    final t = m.active!;
    final fee = find.text('رسوم المنصة');
    await tester.scrollUntilVisible(fee, 300, scrollable: vscroll);
    await settle(tester);
    await tester.tap(fee);
    await settle(tester);
    expect(t.charges.single.amount, 2000);
    await tester.tap(find.text('صُرفت من حساب'));
    await settle(tester);
    await tester.tap(find.text(s.accounts.first.name).last);
    await settle(tester);
    expect(t.charges.single.accountId, s.accounts.first.id);
    await tester.drag(vscroll, const Offset(0, -200));
    await settle(tester);
    expect(find.text(formatMoney(t.remaining - 2000)), findsWidgets);
    await shot(tester, 'fees-trip');
  });

  testWidgets('a whole trip: paste, read, pay on account, arrive, reopen', (tester) async {
    final (s, m) = (await tester.runAsync(seeded))!;
    await show(tester, s, m, const FreelanceScreen());
    expect(find.text('إضافة مشوار'), findsOneWidget);
    await tester.tap(find.text('إضافة مشوار'));
    await settle(tester);
    expect(find.text('مشوار جديد'), findsOneWidget);
    await shot(tester, 'trips-new');

    // Paste the order and the place, then read it.
    await tester.enterText(
      find.widgetWithText(TextField, 'رسالة الطلب'),
      '0551234567\nمساج علاجي\n500 ريال\nسارة ونورة وأحمد\nالساعة 6 مساء\nحي الملقا',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'موقع العميل (رابط قوقل ماب أو لوكيشن واتساب)'),
      'https://maps.google.com/?q=24.77,46.60',
    );
    await tester.tap(find.text('اقرأ الطلب وابدأ'));
    await settle(tester);
    expect(find.text('هذا ما فهمته من الرسالة'), findsOneWidget);
    expect(m.active, isNull, reason: 'nothing starts before it is checked');
    await tester.ensureVisible(find.text('رجوع للرسالة'));
    await settle(tester);
    await tester.tap(find.text('صحيح، ابدأ المشوار'));
    await settle(tester);
    final t = m.active!;
    expect(find.text('المشاوير المفتوحة'), findsOneWidget);
    expect(t.specs.map((x) => x.name).toSet(), {'سارة', 'نورة', 'أحمد'});
    expect(t.dests.single.amount, 50000);
    expect(t.dests.single.fee, 3000, reason: 'from the district');
    expect(t.dests.single.loc, isNotNull);
    expect(find.text('احسب الوصول من الطريق'), findsOneWidget);
    await shot(tester, 'trip-open');
    final appt = find.text('بالإنجليزي');
    await tester.scrollUntilVisible(appt, 300, scrollable: vscroll);
    await tester.drag(vscroll, const Offset(0, -250));
    await settle(tester);
    expect(find.text('وصلت (للعميل)'), findsOneWidget);
    await shot(tester, 'trip-customer-buttons');
    await tester.drag(vscroll, const Offset(0, 20000));
    await settle(tester);

    // Ahmad is paid later: «على الحساب» on his own row.
    final i = t.specs.indexWhere((x) => x.name == 'أحمد');
    final seg = find.text('على الحساب').at(i);
    await tester.ensureVisible(seg);
    await tester.pump();
    await tester.tap(seg);
    await settle(tester);
    expect(t.specs[i].paidNow, isFalse);
    expect(t.remaining, 50000 - 30000 - 3000);

    // «وصلت»: the account must be picked by hand.
    await tester.runAsync(
      () => s.saveAccount(
        Account(id: 'bk9', name: 'بنك التجربة', type: AccountType.bank, openingBalance: 100000, color: 0xFF1E88E5),
      ),
    );
    final arrive = find.text('وصلت — جهّز رسالة المجموعة');
    await tester.scrollUntilVisible(arrive, 300, scrollable: vscroll);
    await tester.pump();
    await tester.tap(arrive);
    await settle(tester);
    // What looks wrong is shown first: here the service read is not a registered one.
    expect(find.text('راجع قبل التسجيل'), findsOneWidget);
    expect(find.text('الخدمة غير مسجلة في قائمة الخدمات.'), findsOneWidget);
    await shot(tester, 'trip-issues');
    await tester.tap(find.text('سجّل على أي حال'));
    await settle(tester);
    final record = find.text('سجّل وجهّز رسالة المجموعة');
    expect(
      tester.widget<FilledButton>(find.ancestor(of: record, matching: find.byType(FilledButton))).onPressed,
      isNull,
    );
    await shot(tester, 'trip-arrive');
    await tester.tap(find.text(s.accounts.first.name).first);
    await tester.pump();
    expect(find.textContaining('ومن أي حساب دفعت للمختصين'), findsOneWidget, reason: 'often cash, not the same');
    expect(
      tester.widget<FilledButton>(find.ancestor(of: record, matching: find.byType(FilledButton))).onPressed,
      isNull,
      reason: 'both picked by hand',
    );
    final second = find.text(s.accounts.first.name).last;
    await tester.ensureVisible(second);
    await tester.pump();
    await tester.tap(second);
    await tester.pump();
    // Part of it by transfer: an amount less than all of it, from a bank picked by hand.
    bool ready() =>
        tester.widget<FilledButton>(find.ancestor(of: record, matching: find.byType(FilledButton))).onPressed != null;
    expect(ready(), isTrue);
    final part = find.text('جزء منه تحويل');
    await tester.ensureVisible(part);
    await tester.pump();
    await tester.tap(part);
    await tester.pump();
    expect(ready(), isFalse);
    final amount = find.descendant(
      of: find.byKey(ValueKey('sent-${t.specs.firstWhere((x) => x.nowPart > 0).sid}')),
      matching: find.byType(TextField),
    );
    await tester.enterText(amount, '40');
    await tester.pump();
    expect(ready(), isFalse, reason: 'no account chosen yet');
    await tester.ensureVisible(find.text('بنك التجربة').last);
    await tester.pump();
    await tester.tap(find.text('بنك التجربة').last);
    await tester.pump();
    expect(ready(), isTrue);
    await settle(tester);
    await shot(tester, 'trip-arrive-sent');
    await tester.ensureVisible(record);
    await tester.pump();
    await tester.tap(record);
    for (var k = 0; k < 20 && !t.done; k++) {
      await settle(tester);
    }
    await settle(tester);
    expect(t.done, isTrue);
    expect(find.text('رسالة المجموعة — مشوار 1'), findsOneWidget);
    expect(s.balanceOf('bk9'), 100000 - 4000 - 58);
    expect(t.groupMsg, 'كاش 500\n${t.specs.map((x) => '${x.name} ${x.amount ~/ 100}').join('\n')}\nمندوب 30\nتمام 70');
    expect(t.weekMsg, 'الأسبوع الجديد = 170');
    expect(find.text('الرسالة الثانية (الأسبوع)'), findsOneWidget);
    expect(s.freelanceOwed, 17000);
    final r = s.freelanceReceipts.single;
    expect((r.mine, r.firstPart, r.secondPart), (3000, 17000, 30000));
    await shot(tester, 'trip-arrived');

    // Early in the morning a 6 PM order is nearest to yesterday's: late, so the
    // excuse sheet opens. It is closed here; the test does not depend on the hour.
    final excuse = find.textContaining('عذر تأخرك في الوصول');
    if (excuse.evaluate().isNotEmpty) {
      Navigator.of(tester.element(excuse)).pop();
      await settle(tester);
    }

    // History: reopen takes the records back.
    Navigator.of(tester.element(find.byType(TripScreen))).pop();
    await settle(tester);
    // The freelance page lists the trip with what of it is for the freelance party.
    await tester.scrollUntilVisible(find.text('مشوار 1 — الملقا'), 300, scrollable: find.byType(Scrollable).first);
    expect(find.text('مشوار 1 — الملقا'), findsOneWidget);
    expect(find.text('للعمل الحر'), findsWidgets);
    await tester.tap(find.byTooltip('سجل المشاوير'));
    await settle(tester);
    // Search: a word not in any trip, then the district.
    await tester.enterText(find.byType(TextField).last, 'لاشيء');
    await settle(tester);
    expect(find.text('لا مشاوير بهذا البحث.'), findsOneWidget);
    await tester.enterText(find.byType(TextField).last, 'الملقا');
    await settle(tester);
    expect(find.text('النتائج: 1 مشوار'), findsOneWidget);
    await tester.tap(find.text('مشوار 1 — الملقا').last);
    await settle(tester);
    expect(find.text('للعمل الحر'), findsWidgets);
    await shot(tester, 'trips-history');
    await tester.scrollUntilVisible(
      find.text('إعادة فتح للتعديل'),
      300,
      scrollable: find.descendant(of: find.byType(TripDetailScreen), matching: find.byType(Scrollable)).first,
    );
    // A toast may still cover the bottom of the page: the button is pressed directly.
    tester
        .widget<ButtonStyleButton>(
          find.ancestor(
            of: find.text('إعادة فتح للتعديل'),
            matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
          ),
        )
        .onPressed!();
    await settle(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'إعادة فتح'));
    for (var k = 0; k < 20 && t.done; k++) {
      await settle(tester);
    }
    await settle(tester);
    expect(t.done, isFalse);
    // Reopened for editing: its records stay until it is saved again.
    expect(s.freelanceReceipts, hasLength(1));
    expect(s.freelanceOwed, 17000);
    expect(find.text('المشاوير المفتوحة'), findsOneWidget);
    // Its actual times and the account are corrected at the top.
    expect(find.text('تعديل المشوار 1'), findsOneWidget);
    expect(find.text('وقت الوصول الفعلي'), findsOneWidget);
    expect(find.text('وقت انتهاء الجلسة الفعلي'), findsOneWidget);
    expect(find.text('الحساب الذي استلمت فيه المبلغ'), findsOneWidget);
    expect(find.text('سجّل وصولًا جديدًا'), findsNothing);
    await shot(tester, 'trip-reopened-top');
    await tester.scrollUntilVisible(find.text('خروج بدون تعديل'), 300, scrollable: vscroll);
    expect(find.text('حفظ التعديلات'), findsOneWidget);
    await tester.drag(vscroll, const Offset(0, -400));
    await settle(tester);
    await shot(tester, 'trip-reopened-bottom');
    // Deleted: the trip and what it recorded go.
    await tester.scrollUntilVisible(find.text('حذف وإلغاء المشوار'), 300, scrollable: vscroll);
    tester
        .widget<ButtonStyleButton>(
          find.ancestor(
            of: find.text('حذف وإلغاء المشوار').first,
            matching: find.byWidgetPredicate((w) => w is ButtonStyleButton),
          ),
        )
        .onPressed!();
    await settle(tester);
    await tester.tap(find.widgetWithText(FilledButton, 'حذف وإلغاء'));
    for (var k = 0; k < 20 && s.freelanceReceipts.isNotEmpty; k++) {
      await settle(tester);
    }
    expect(s.freelanceReceipts, isEmpty);
    expect(s.freelanceOwed, 0);
  });

  testWidgets('trips history: one specialist\'s trips warn that some sessions were shared', (tester) async {
    final (s, m) = (await tester.runAsync(seeded))!;
    final now = DateTime.now();
    Trip trip(int no, List<String> ids, int amount, int hoursAgo) => Trip(
      id: 'h$no',
      no: no,
      createdAt: now.subtract(Duration(hours: hoursAgo)),
      done: true,
      doneAt: now.subtract(Duration(hours: hoursAgo)),
      specs: [for (final id in ids) TripSpec(sid: id, name: m.specialist(id)!.name, amount: 10000)],
      dests: [Dest(id: 'd$no', time: '9 م', amount: amount, districtId: 'd1')],
    );
    m.trips.addAll([
      trip(1, ['a'], 30000, 3),
      trip(2, ['a', 'b'], 50000, 2),
      trip(3, ['b'], 30000, 1),
    ]);
    await show(tester, s, m, const TripHistoryScreen());
    // Typing part of a name offers the specialist to pick (an exact filter, not letters anywhere).
    await tester.enterText(find.byType(TextField).first, 'سا');
    await settle(tester);
    await tester.tap(find.widgetWithText(ActionChip, 'سارة'));
    await settle(tester);
    expect(find.text('النتائج: 2 مشوار'), findsOneWidget);
    expect(find.textContaining('1 من هذه المشاوير مشتركة مع مختصين آخرين'), findsOneWidget);
    expect(find.text('مشتركة · 2 مختصين'), findsOneWidget);
    await shot(tester, 'history-shared');
  });

  testWidgets('a place shared from Maps goes to the customer who has none', (tester) async {
    final (s, m) = (await tester.runAsync(seeded))!;
    await show(tester, s, m, const TripScreen());
    await tester.runAsync(() => m.addOrder('0551234567\nمساج\n300 ريال\nسارة', ''));
    await tester.pump();
    final ctx = tester.element(find.byType(TripScreen));
    takeShared(ctx, 'https://www.google.com/maps/@24.77,46.60,17z');
    await settle(tester);
    final d = m.active!.dests.single;
    expect(d.loc, const LatLng(24.77, 46.60));
    expect(d.districtId, 'd1');
    // A message (not only a place) waits in the order fields.
    takeShared(ctx, 'رقم 0559876543\nبدكير ومنكير\n200 ريال');
    expect(OrderDraft.message.text, contains('بدكير'));
    // Copied out of a WhatsApp chat: without who sent it and when, shared or pasted in any field.
    takeShared(ctx, '[٣٠/١٢، ٢٠:٤٢] فلان: بدكير ومنكير\n[٣٠/١٢، ٢٠:٤٣] فلان: 200 ريال');
    expect(OrderDraft.message.text.split(RegExp(r'\n+')), ['بدكير ومنكير', '200 ريال']);
    OrderDraft.message.clear();
    var typed = '';
    await show(
      tester,
      s,
      m,
      Scaffold(
        body: FieldText(value: '', label: 'العنوان', onChanged: (v) => typed = v),
      ),
    );
    await tester.enterText(find.byType(TextField), '[٣٠/١٢، ٢٠:٤٣] فلان: فيلا 12');
    expect(typed, 'فيلا 12');
    expect(find.text('فيلا 12'), findsOneWidget);
  });

  testWidgets('a place shared while a trip is open opens a new trip with the link in it', (tester) async {
    final (s, m) = (await tester.runAsync(seeded))!;
    const link = 'https://www.google.com/maps/@24.77,46.60,17z';
    await tester.runAsync(() => m.addOrder('0551234567\nمساج\n300 ريال\nسارة', link));
    expect(m.openTrips, hasLength(1));
    await show(tester, s, m, const Scaffold(body: SizedBox(key: ValueKey('home'))));
    final home = tester.element(find.byKey(const ValueKey('home')));

    Future<void> shareAndCheck() async {
      openShared(home, link);
      await settle(tester);
      await settle(tester);
      expect(find.text('إضافة مشوار'), findsOneWidget);
      expect(find.text('المشاوير المفتوحة'), findsNothing);
      expect(find.widgetWithText(TextField, link), findsOneWidget);
      expect(m.openTrips, hasLength(1), reason: 'the open trip stays as it was');
    }

    // From another page of the app.
    await shareAndCheck();
    await shot(tester, 'share-new-trip');

    // Back, then with the open trips on screen (it must not return to them).
    Navigator.of(home).popUntil((r) => r.isFirst);
    await settle(tester);
    OrderDraft.location.clear();
    Navigator.of(home).push(MaterialPageRoute<void>(builder: (_) => const TripScreen()));
    await settle(tester);
    await settle(tester);
    expect(find.text('المشاوير المفتوحة'), findsOneWidget);
    expect(m.active, isNotNull);
    await shareAndCheck();
    OrderDraft.location.clear();
  });

  test('only the owner sees «العمل الحر», even empty', () async {
    var (s, _) = await seeded(user: 'sara');
    expect(s.showFreelance, isFalse);
    expect(s.navTabs, isNot(contains(NavTab.freelance)));
    expect(s.allowedTabs, isNot(contains(NavTab.freelance)));
    expect(s.categoriesOf(TxnKind.income).any((c) => c.icon == 'freelance'), isFalse);
    expect(s.freelanceIncomeCategory, isNotNull, reason: 'records still find it');

    (s, _) = await seeded();
    expect(s.showFreelance, isTrue);
    expect(s.navTabs, contains(NavTab.freelance));
    expect(s.categoriesOf(TxnKind.income).any((c) => c.icon == 'freelance'), isTrue);

    // A phone that already has freelance records keeps it, whatever the account.
    (s, _) = await seeded(user: '');
    expect(s.showFreelance, isFalse);
    await s.saveFreelance(
      total: 10000,
      accountId: s.accounts.first.id,
      incomeCategoryId: s.freelanceIncomeCategory!,
      date: DateTime.now(),
    );
    await s.keepFreelanceIfUsed();
    expect(s.showFreelance, isTrue);
  });

  test('trips go into the backup file and come back to an empty phone', () async {
    final (s, m) = await seeded();
    await m.addOrder('0551234567\nمساج\n300 ريال', '');
    final dump = await s.db.dumpAll();
    expect(dump['mishwar'], isA<Map>());
    await s.db.setMeta('mishwar', null);
    await s.db.restoreDump(Map<String, dynamic>.from(dump));
    final again = MishwarStore(s.db);
    await again.load();
    expect(again.trips.single.dests.single.amount, 30000);
    expect(again.specialists, hasLength(3));
  });

  testWidgets('a specialist is set once: paid later, and what they get per service', (tester) async {
    final (s, m) = (await tester.runAsync(seeded))!;
    m.services.add(Service(id: 's1', name: 'مساج علاجي'));
    await show(tester, s, m, const TripListsScreen());
    await tester.tap(find.text('المختصون'));
    await settle(tester);
    // A table of them; Sara is free (paid on the spot) until set.
    expect(find.text('حر'), findsWidgets);
    await tester.tap(find.byTooltip('تعديل سارة'));
    await settle(tester);
    await tester.tap(find.text('راتب: على الحساب'));
    await settle(tester);
    expect(m.specialists.first.later, isTrue);
    await tester.tap(find.text('مساج علاجي').first);
    await settle(tester);
    expect(m.specialists.first.prices, {'s1': 15000}, reason: 'starts at her usual amount');
    await tester.enterText(find.widgetWithText(TextField, 'مبلغه').first, '120');
    await settle(tester);
    expect(m.specialists.first.prices['s1'], 12000);
    await shot(tester, 'trip-specialist');
  });

  testWidgets('driver prices, copying a specialist\'s prices, hours and the time buttons', (tester) async {
    final (s, m) = (await tester.runAsync(seeded))!;
    m.services.add(Service(id: 's1', name: 'مساج علاجي'));
    m.specialists.first.prices['s1'] = 12000;
    await show(tester, s, m, const TripListsScreen());
    await tester.enterText(find.widgetWithText(TextField, 'زيادة كل ساعة بعد الأولى (ساعة ونص = ساعتين)'), '20');
    await tester.enterText(find.widgetWithText(TextField, 'زيادة كل مختص بعد الأول'), '15');
    await tester.enterText(find.widgetWithText(TextField, 'مبلغك الإضافي الثابت في كل مشوار'), '10');
    await settle(tester);
    expect((m.rates.extraHour, m.rates.extraSpec, m.rates.bonus), (2000, 1500, 1000));
    await shot(tester, 'trip-rates');

    // Sara's prices to every other woman.
    await tester.dragUntilVisible(find.text('المختصون'), find.byType(ListView).first, const Offset(0, 300));
    await settle(tester);
    await tester.tap(find.text('المختصون'));
    await settle(tester);
    await tester.tap(find.byTooltip('تعديل سارة'));
    await settle(tester);
    await tester.ensureVisible(find.byTooltip('انسخ أسعاره أو خدماته وأسعاره لمختصين آخرين').first);
    await settle(tester);
    await tester.tap(find.byTooltip('انسخ أسعاره أو خدماته وأسعاره لمختصين آخرين').first);
    await settle(tester);
    await tester.tap(find.text('كل النساء'));
    await tester.pump();
    await shot(tester, 'trip-copy');
    await tester.tap(find.text('انسخ (1)'));
    await settle(tester);
    expect(m.specialists[1].prices, {'s1': 12000}, reason: 'Noura');
    expect(m.specialists[2].prices, isEmpty, reason: 'Ahmad is a man');

    // A two-hour order: specialists ×2, the driver gets the extra hour and the extra specialist.
    await tester.runAsync(() => m.addOrder('0551234567\nمساج علاجي ساعتين\n600 ريال\nسارة ونورة\nحي الملقا', ''));
    final t = m.active!;
    expect(t.dests.single.hours, 2);
    expect(t.specs.map((x) => x.amount), [24000, 24000]);
    expect(t.fees, 3000 + 2000 + 1500);
    expect(t.owed, t.remaining - 1000);
    await show(tester, s, m, const TripScreen());
    final hours = find.widgetWithText(TextField, 'مدة الجلسة');
    await tester.scrollUntilVisible(hours, 300, scrollable: vscroll);
    await tester.enterText(hours, '1');
    await settle(tester);
    expect(t.specs.map((x) => x.amount), [12000, 12000], reason: 'one hour');
    await tester.enterText(hours, '1.5');
    await settle(tester);
    expect(t.specs.map((x) => x.amount), [18000, 18000], reason: 'an hour and a half: 1.5 times');
    expect(t.fees, 3000 + 2000 + 1500, reason: 'the driver: 1.5 hours count as two');
    await tester.enterText(hours, '2');
    await settle(tester);
    expect(t.specs.map((x) => x.amount), [24000, 24000]);
    // Time from the drive, then a press on +5.
    m.setEta(t.dests.single, DateTime(2026, 11, 20, 18, 33));
    await settle(tester);
    expect(t.dests.single.time, '6:35 مساءً');
    // The arrival time sits at the top of the trip: back up to it.
    await tester.drag(vscroll, const Offset(0, 3000));
    await settle(tester);
    await tester.tap(find.byTooltip('أبعد 5 دقائق').first);
    await settle(tester);
    expect(t.dests.single.time, '6:40 مساءً');
    await shot(tester, 'trip-hours');
  });

  testWidgets('district categories, nationality, and the check after reading with no specialist named', (tester) async {
    final (s, m) = (await tester.runAsync(seeded))!;
    m.specialists.add(Specialist(id: 'f', name: 'ماريا', nationality: 'فلبينية', fee: 14000));
    m.specialists[1].later = true;
    await show(tester, s, m, const TripListsScreen());
    // Prices by how far the district is.
    await tester.enterText(find.widgetWithText(TextField, 'حي قريبة'), '30');
    await tester.enterText(find.widgetWithText(TextField, 'حي متوسطة'), '40');
    await tester.enterText(find.widgetWithText(TextField, 'حي بعيدة'), '50');
    await settle(tester);
    expect(m.tierPrices, [3000, 4000, 5000]);
    await shot(tester, 'trip-rates');
    await tester.tap(find.text('الأحياء'));
    await settle(tester);
    await tester.tap(find.textContaining('بعيدة · '));
    await settle(tester);
    expect(m.districts.single.tier, 2);
    await shot(tester, 'trip-district');
    await show(tester, s, m, const TripListsScreen());

    // Her nationality, written once.
    await tester.tap(find.text('المختصون'));
    await settle(tester);
    expect(find.text('فلبينية'), findsOneWidget, reason: 'in the table');
    await tester.tap(find.byTooltip('تعديل ماريا'));
    await settle(tester);
    expect(find.text('الجنسية'), findsWidgets);

    // An order with no name, asking for a Filipina, arriving at 10:30.
    await show(tester, s, m, const TripScreen(add: true));
    await tester.enterText(
      find.widgetWithText(TextField, 'رسالة الطلب'),
      '0551234567\nمساج ساعة ونص\nمختصة فلبينية\n10:30\n450 ريال\nحي الملقا',
    );
    await tester.tap(find.text('اقرأ الطلب وابدأ'));
    await settle(tester);
    expect(find.text('هذا ما فهمته من الرسالة'), findsOneWidget);
    expect(find.text('10:30 مساءً'), findsOneWidget, reason: 'a bare time is the evening');
    expect(find.text('1.5'), findsOneWidget);
    expect(find.textContaining('لم يُذكر مختص في الرسالة: اختر بنفسك'), findsOneWidget);
    expect(find.textContaining('المطلوب: امرأة · فلبينية'), findsOneWidget);
    final names = tester.widgetList<Checkbox>(find.byType(Checkbox)).length;
    expect(names, greaterThanOrEqualTo(4));
    final first = find.text('ماريا');
    final sara = find.text('سارة');
    expect(tester.getTopLeft(first).dy, lessThan(tester.getTopLeft(sara).dy), reason: 'the asked nationality first');
    expect(find.text('متاح؟'), findsWidgets);
    final order = m.suggested(m.parse('مساج', '')).map((x) => x.name).toList();
    expect(order.last, 'نورة', reason: 'paid later (the centre\'s own): after the others');
    await shot(tester, 'trip-review');
    // Picked from a search: the search empties and the whole list is back (not one name under an empty box).
    final search = find.widgetWithText(TextField, 'ابحث باسم المختص أو جنسيته');
    await tester.ensureVisible(search);
    await tester.enterText(search, 'فلب');
    await tester.pump();
    expect(find.text('سارة'), findsNothing);
    await tester.tap(find.text('ماريا'));
    await tester.pump();
    expect(tester.widget<TextField>(search).controller!.text, isEmpty);
    expect(find.text('سارة'), findsOneWidget);
    // Correct the amount before starting.
    await tester.enterText(find.widgetWithText(TextField, 'المبلغ (ريال)').last, '500');
    await tester.pump();
    // No place yet: it can start, with a warning.
    expect(find.textContaining('بدون موقع: يمكنك البدء'), findsOneWidget);
    final go = find.text('صحيح، ابدأ المشوار');
    expect(find.textContaining('ينقص قبل البدء'), findsNothing);
    final loc = find.widgetWithText(TextField, 'رابط الموقع (قوقل ماب أو لوكيشن واتساب)');
    await tester.ensureVisible(loc);
    await tester.enterText(loc, '24.77,46.60');
    await tester.pump();
    expect(find.textContaining('ينقص قبل البدء'), findsNothing);
    await tester.ensureVisible(find.text('رجوع للرسالة'));
    await settle(tester);
    await tester.tap(go);
    await settle(tester);
    final t = m.active!;
    expect(t.specs.single.name, 'ماريا');
    expect(t.specs.single.amount, 21000, reason: '140 × 1.5');
    expect(t.dests.single.amount, 50000);
    expect(t.dests.single.time, '10:30 مساءً');
    expect(t.dests.single.fee, 5000, reason: 'a far district');
    await shot(tester, 'trip-nationality');
  });

  testWidgets('a draft until the specialist is known, then the specialist message with the pickup time', (
    tester,
  ) async {
    final (s, m) = (await tester.runAsync(seeded))!;
    m.specialists.first
      ..phone = '0501112222'
      ..loc = const LatLng(24.70, 46.60);
    await show(tester, s, m, const TripScreen(add: true));
    await tester.enterText(
      find.widgetWithText(TextField, 'رسالة الطلب'),
      '0551234567\nمساج علاجي ساعة\n400 ريال\nالساعة 10:30\nحي الملقا',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'موقع العميل (رابط قوقل ماب أو لوكيشن واتساب)'),
      'https://maps.google.com/?q=24.77,46.60',
    );
    await tester.tap(find.text('اقرأ الطلب وابدأ'));
    await settle(tester);
    final draft = find.text('احفظ كمسودة وأكمل لاحقاً');
    await tester.ensureVisible(draft);
    await tester.pump();
    await tester.tap(draft);
    await settle(tester);
    expect(m.active, isNull);
    expect(m.drafts.single.order.time, '10:30 مساءً');
    expect(find.text('المسودات (1)'), findsOneWidget);
    expect(find.textContaining('المختص لم يُحدَّد'), findsOneWidget);
    await shot(tester, 'trip-drafts');

    // Later: open it, pick Sara, start.
    await tester.tap(find.text('أكمل'));
    await settle(tester);
    await tester.ensureVisible(find.text('سارة'));
    await tester.pump();
    await tester.tap(find.text('سارة'));
    await tester.pump();
    final go = find.text('صحيح، ابدأ المشوار');
    await tester.ensureVisible(go);
    await tester.pump();
    await tester.tap(go);
    await settle(tester);
    final t = m.active!;
    expect(m.drafts, isEmpty);
    expect(t.specs.single.name, 'سارة');

    // Back from 10:30 pm: a 22-minute drive → 25 + 5 = 30 minutes before.
    final n = (await tester.runAsync(
      () => m.setPickups(t, now: DateTime(2026, 11, 20, 19), drive: (pts) async => 22),
    ))!;
    await settle(tester);
    expect(n, 1);
    expect(t.specs.single.pickup, DateTime(2026, 11, 20, 22, 0));
    expect(find.text('أمرّ عليه: 10:00 مساءً'), findsOneWidget);
    expect(m.specialistMsg(t, t.specs.single), "Therapeutic massage (1 hour)\nI'll come at 10:00 pm");
    // The specialist's pickup buttons come after the arrival time's (at the top).
    await tester.tap(find.byTooltip('أبكر 5 دقائق').last);
    await settle(tester);
    expect(t.specs.single.pickup, DateTime(2026, 11, 20, 21, 55));
    await tester.scrollUntilVisible(find.text('رسالة الخدمة'), -200, scrollable: vscroll);
    expect(find.byTooltip('اتصل بالمختص'), findsWidgets);
    expect(find.text('رسالة الوصول'), findsOneWidget);
    await shot(tester, 'trip-pickup');
    // She is with me: off the route, no pickup time.
    await tester.tap(find.byTooltip('معي: لا أمرّ عليه').first);
    await settle(tester);
    expect(t.specs.single.withMe, isTrue);
    expect(t.specs.single.pickup, isNull);
    expect(find.text('معك', skipOffstage: false), findsOneWidget);
    await tester.scrollUntilVisible(find.text('افتح المسار في خرائط قوقل'), -300, scrollable: vscroll);
    await tester.scrollUntilVisible(find.text('المسار'), -300, scrollable: vscroll);
    await shot(tester, 'trip-with-me');
    final back = find.byTooltip('ليس معي: أمرّ عليه', skipOffstage: false).first;
    await tester.ensureVisible(back);
    await settle(tester);
    await tester.tap(back);
    await settle(tester);
    expect(t.specs.single.withMe, isFalse);
  });

  testWidgets('Jeddah\'s districts come ready, set by category, and the service has its English', (tester) async {
    final (s, m) = (await tester.runAsync(seeded))!;
    m.districts.clear();
    final items = (await tester.runAsync(
      () async => jsonDecode(File('assets/jeddah_districts.json').readAsStringSync()),
    )) as List<dynamic>;
    expect(items.length, greaterThan(150));
    m.importDistricts(items);
    expect(m.importDistricts(items), 0, reason: 'not added twice');
    final rawda = m.districts.firstWhere((d) => d.name == 'الروضة');
    final poly = rawda.polygon;
    final mid = LatLng(
      poly.map((p) => p.lat).reduce((a, b) => a + b) / poly.length,
      poly.map((p) => p.lng).reduce((a, b) => a + b) / poly.length,
    );
    expect(districtAt(mid, m.districts)?.name, 'الروضة');
    m.tierPrices = [3000, 4000, 5000];
    await show(tester, s, m, const DistrictsScreen());
    await tester.enterText(find.widgetWithText(TextField, 'ابحث عن حي'), 'الروضة');
    await settle(tester);
    await tester.tap(find.textContaining('متوسطة · ').first);
    await settle(tester);
    expect(rawda.tier, 1);
    expect(m.districtPrice(rawda), 4000);
    await shot(tester, 'trip-jeddah');

    m.services.add(Service(id: 'x', name: 'مساج علاجي'));
    await show(tester, s, m, const ServicesScreen());
    expect(find.text('Therapeutic massage'), findsOneWidget, reason: 'the title only');
    expect(find.widgetWithText(TextField, 'بالإنجليزي (لرسالة المختص)'), findsNothing);
    await tester.tap(find.text('مساج علاجي'));
    await settle(tester);
    final en = find.widgetWithText(TextField, 'بالإنجليزي (لرسالة المختص)');
    await tester.enterText(en, 'Medical massage');
    await settle(tester);
    expect(m.services.single.en, 'Medical massage');
    // Emptying it keeps the same box (it used to jump to another).
    await tester.enterText(en, '');
    await settle(tester);
    expect(m.services.single.en, '');
    expect(tester.widget<TextField>(en).focusNode?.hasFocus, isTrue);
    // A section for it.
    await tester.tap(find.text('اختر القسم'));
    await settle(tester);
    await tester.enterText(find.widgetWithText(TextField, 'قسم جديد'), 'مساج');
    await tester.tap(find.text('أضف'));
    await settle(tester);
    expect(m.services.single.category, 'مساج');
    await shot(tester, 'trip-services');
    // Sections: renamed from their own sheet.
    await tester.tap(find.byTooltip('الأقسام: تعديل وترتيب'));
    await settle(tester);
    await shot(tester, 'trip-sections');
    await tester.tap(find.byTooltip('تغيير الاسم'));
    await settle(tester);
    await tester.enterText(find.widgetWithText(TextField, 'مساج'), 'المساج');
    await tester.tap(find.text('حفظ'));
    await settle(tester);
    expect(m.services.single.category, 'المساج');
  });

  testWidgets('sorting districts by ticking them under a category', (tester) async {
    final (s, m) = (await tester.runAsync(seeded))!;
    m.districts
      ..clear()
      ..addAll([
        District(id: 'a', name: 'الروضة'),
        District(id: 'b', name: 'الصفا'),
        District(id: 'c', name: 'النعيم'),
      ]);
    m.tierPrices = [3000, 4000, 5000];
    await show(tester, s, m, const DistrictSortScreen());
    expect(find.text('غير مصنّفة (3)'), findsOneWidget);
    // Near: tick Al-Rawdah and Al-Safa.
    await tester.tap(find.text('الروضة'));
    await tester.tap(find.text('الصفا'));
    await settle(tester);
    expect(m.districts.map((d) => d.tier), [0, 0, -1]);
    // Middle: Al-Safa shows it is «قريبة»; a tap moves it.
    await tester.tap(find.text('متوسطة (0)'));
    await settle(tester);
    expect(find.text('قريبة'), findsNWidgets(2));
    await shot(tester, 'trip-sort');
    await tester.tap(find.widgetWithText(ActionChip, 'قريبة').last);
    await settle(tester);
    await tester.tap(find.widgetWithText(ListTile, 'متوسطة'));
    await settle(tester);
    expect(m.districts[1].tier, 1, reason: 'Al-Safa moved');
    // The unsorted: one button per category.
    await tester.tap(find.text('غير مصنّفة (1)'));
    await settle(tester);
    await tester.tap(find.widgetWithText(ActionChip, 'سعر خاص'));
    await settle(tester);
    expect(m.districts[2].special, isTrue);
    expect(find.text('غير مصنّفة (0)'), findsOneWidget);
  });

  testWidgets('back from «هذا ما فهمته» to the message: asks first, keeps a draft', (tester) async {
    final (s, m) = (await tester.runAsync(seeded))!;
    await show(tester, s, m, const TripScreen(add: true));
    await tester.enterText(find.widgetWithText(TextField, 'رسالة الطلب'), '0551234567\nمساج\n300 ريال\nسارة\nالساعة 9');
    await tester.enterText(
      find.widgetWithText(TextField, 'موقع العميل (رابط قوقل ماب أو لوكيشن واتساب)'),
      '24.77,46.60',
    );
    await tester.pump();
    expect(find.byTooltip('امسح الرسالة والموقع'), findsOneWidget);
    await tester.tap(find.text('اقرأ الطلب وابدأ'));
    await settle(tester);
    // One service in the same boxes as several.
    expect(find.text('الخدمة 1'), findsOneWidget);
    await shot(tester, 'trip-review-top');
    // Unchanged: straight back.
    await tester.tap(find.widgetWithText(TextButton, 'رسالة الطلب'));
    await settle(tester);
    expect(find.text('هذا ما فهمته من الرسالة'), findsNothing);
    await tester.tap(find.text('اقرأ الطلب وابدأ'));
    await settle(tester);
    await tester.enterText(find.widgetWithText(TextField, 'جوال العميل'), '0559990000');
    await tester.pump();
    await tester.tap(find.widgetWithText(TextButton, 'رسالة الطلب'));
    await settle(tester);
    expect(find.text('الرجوع إلى رسالة الطلب؟'), findsOneWidget);
    await tester.tap(find.text('احفظ كمسودة'));
    await settle(tester);
    expect(m.drafts.single.order.phone, '0559990000');
    expect(OrderDraft.message.text, contains('مساج'), reason: 'the message is back in its box');
    expect(OrderDraft.draftId, m.drafts.single.id);
    // One press empties both boxes.
    await tester.tap(find.byTooltip('امسح الرسالة والموقع'));
    await tester.pump();
    expect(OrderDraft.message.text, isEmpty);
    expect(OrderDraft.location.text, isEmpty);
  });

  testWidgets('a known customer\'s places, the end of the session, kilometres and the report', (tester) async {
    final (s, m) = (await tester.runAsync(seeded))!;
    // A trip last week to this customer, in Al-Malqa.
    final old = Trip(
      id: 'old',
      no: 1,
      createdAt: DateTime.now().subtract(const Duration(days: 9)),
      done: true,
      doneAt: DateTime.now().subtract(const Duration(days: 9)),
      dests: [
        Dest(id: 'x', phone: '966551234567', districtId: 'd1', address: 'فيلا 12', loc: const LatLng(24.77, 46.60)),
      ],
    );
    m.trips.add(old);
    await show(tester, s, m, const TripScreen(add: true));
    await tester.enterText(find.widgetWithText(TextField, 'رسالة الطلب'), '0551234567\nمساج\n300 ريال\nسارة\nالساعة 9');
    await tester.tap(find.text('اقرأ الطلب وابدأ'));
    await settle(tester);
    expect(find.textContaining('عميل سابق'), findsOneWidget);
    await tester.ensureVisible(find.textContaining('حي الملقا · فيلا 12 · آخر مرة'));
    await settle(tester);
    await tester.tap(find.textContaining('حي الملقا · فيلا 12 · آخر مرة'));
    await settle(tester);
    final go = find.text('صحيح، ابدأ المشوار');
    await tester.ensureVisible(go);
    await settle(tester);
    await tester.tap(go);
    await settle(tester);
    final t = m.active!;
    expect(t.dests.single.loc, const LatLng(24.77, 46.60));
    expect(OrderDraft.message.text, isEmpty, reason: 'the fields empty for the next order');
    expect(t.dests.single.address, 'فيلا 12');
    expect(t.dests.single.old, isTrue);

    // Recorded at «وصلت» 70 minutes ago; kilometres measured.
    final key = (await tester.runAsync(() => s.recordTrip(t, s.accounts.first.id)))!;
    await tester.runAsync(
      () => m.finish(t, weekOf: (d) => DateTime(d.year, d.month, d.day), fin: key, accountId: s.accounts.first.id),
    );
    t
      ..startLoc = const LatLng(24.60, 46.60)
      ..doneAt = DateTime.now().subtract(const Duration(minutes: 70));
    await tester.runAsync(() => m.measure(t, drive: (pts) async => (minutes: 10, km: pts.length * 5.0)));
    expect((t.kmSpecs, t.kmCustomers), (10.0, 10.0));
    // Measured again with one leg failing: not whole, and what it had stays.
    final whole = await tester.runAsync(
      () => m.measure(t, drive: (pts) async => pts.first == t.startLoc ? null : (minutes: 10, km: 3.0)),
    );
    expect((whole, t.kmSpecs, t.kmCustomers), (false, 10.0, 3.0));
    expect(MishwarStore.lacksDistance(t), isTrue, reason: 'partly measured stays in the missing list');
    // A customer with no place: measured without it, still partial until its place is added.
    final place = t.dests.single.loc;
    t.dests.single.loc = null;
    expect(await tester.runAsync(() => m.measure(t, drive: (pts) async => (minutes: 10, km: 5.0))), isFalse);
    expect((t.kmSpecs > 0, t.kmCustomers > 0, MishwarStore.lacksDistance(t)), (true, true, true));
    t.dests.single.loc = place;
    expect(await tester.runAsync(() => m.measure(t, drive: (pts) async => (minutes: 10, km: 5.0))), isTrue);
    expect(MishwarStore.lacksDistance(t), isFalse);
    t
      ..kmSpecs = 10.0
      ..kmCustomers = 10.0;
    await show(tester, s, m, const TripScreen());
    expect(find.text('جلسة مشوار ${t.no}'), findsOneWidget);
    expect(find.byTooltip('الطريق إلى موقع الجلسة'), findsOneWidget, reason: 'a way back to the session place');
    await shot(tester, 'trip-session');
    // Times by hand (a button pressed late or forgotten).
    await tester.tap(find.text('تصحيح الأوقات يدوياً'));
    await settle(tester);
    expect(find.text('بدأت الجلسة (الوصول)'), findsOneWidget);
    expect(find.text('لم تنتهِ'), findsOneWidget);
    await tester.tap(find.text('بدأت الجلسة (الوصول)'));
    await settle(tester);
    expect(find.text('اعتماد الوقت'), findsOneWidget);
    expect(find.text('حفظ أوقات الجلسة').hitTestable(), findsNothing);
    await tester.tapAt(const Offset(8, 8));
    await settle(tester);
    expect(find.text('اعتماد الوقت'), findsOneWidget);
    await tester.tap(find.text('إلغاء').last);
    await settle(tester);
    // The day too (a session saved on the wrong day).
    await tester.tap(find.text('تاريخ الجلسة'));
    await settle(tester);
    expect(find.text('اعتماد'), findsOneWidget);
    await tester.tap(find.text('إلغاء').last);
    await settle(tester);
    await tester.tap(find.text('حفظ أوقات الجلسة'));
    await settle(tester);
    expect(t.sessionEnd, isNull);
    final start = t.doneAt!;
    await tester.runAsync(() => m.setSessionTimes(t, start.subtract(const Duration(minutes: 5)), null));
    expect(t.actualMinutes, isNull);
    expect(t.doneAt, start.subtract(const Duration(minutes: 5)));
    await tester.runAsync(() => m.setSessionTimes(t, start, null));
    await tester.tap(find.text('انتهت الجلسة'));
    await settle(tester);
    expect(find.text('أرجع المختصين لمواقعهم'), findsOneWidget);
    await tester.tap(find.text('إنهاء فقط'));
    await settle(tester);
    expect(t.actualMinutes, inInclusiveRange(69, 71));
    expect(find.text('جلسة مشوار ${t.no}'), findsNothing);
    await tester.runAsync(
      () => m.endSession(t, back: true, at: t.sessionEnd, drive: (pts) async => (minutes: 9, km: 7.5)),
    );
    expect(t.kmReturn, 7.5);

    await show(tester, s, m, const TripReportScreen());
    expect(find.text('مطابق'), findsOneWidget);
    expect(find.text('27.5 كم'), findsOneWidget);
    await shot(tester, 'trip-report');
    // 70 minutes of a set hour: within the 10 minutes allowed, not late.
    await tester.scrollUntilVisible(
      find.text('التزام المختصين بمدة الجلسة'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    expect(find.text('100% (1 من 1)'), findsWidgets);
    await shot(tester, 'trip-report-timing');
    await tester.scrollUntilVisible(find.text('أطول من المحدد'), 300, scrollable: find.byType(Scrollable).first);
    expect(find.text('أطول من المحدد'), findsOneWidget);
    // A trip with no distance: the line opens it, its places are shown, measured again.
    t
      ..kmSpecs = 0
      ..kmCustomers = 0;
    await show(tester, s, m, const TripReportScreen());
    await tester.scrollUntilVisible(
      find.textContaining('اضغط لمراجعتها'),
      300,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.ensureVisible(find.textContaining('اضغط لمراجعتها'));
    await settle(tester);
    await tester.tap(find.textContaining('اضغط لمراجعتها'));
    await settle(tester);
    expect(find.text('مشاوير بلا مسافة'), findsOneWidget);
    expect(find.text('مكان الانطلاق'), findsOneWidget);
    expect(find.text('احسب المسافة'), findsOneWidget);
    expect(await tester.runAsync(() => m.remeasure(t, drive: (pts) async => (minutes: 10, km: 4.0))), isTrue);
    expect(t.kmSpecs + t.kmCustomers, 8.0);
    // The freelance record is removed by hand: the report and the trips page say so.
    await tester.runAsync(() => s.deleteFreelance(key));
    await show(tester, s, m, const TripReportScreen());
    expect(find.text('1 غير مطابق'), findsOneWidget);
    expect(find.textContaining('سجلّه في العمل الحر محذوف'), findsOneWidget);
  });

  testWidgets('a new specialist on their own page, another place this time, clearing a search, report periods', (
    tester,
  ) async {
    final (s, m) = (await tester.runAsync(seeded))!;
    await show(tester, s, m, const SpecialistsScreen());
    await tester.tap(find.text('مختص جديد'));
    await settle(tester);
    await tester.tap(find.text('حفظ'));
    await settle(tester);
    expect(m.specialists, hasLength(3), reason: 'no name: not saved');
    expect(find.text('اكتب اسم المختص'), findsOneWidget);
    messengerKey.currentState?.removeCurrentSnackBar();
    await settle(tester);
    await tester.enterText(find.widgetWithText(TextField, 'الاسم'), 'ليلى');
    await tester.tap(find.text('اختر الجنسية'));
    await settle(tester);
    await tester.enterText(find.widgetWithText(TextField, 'اكتب للبحث'), 'مغربية');
    await settle(tester);
    await tester.tap(find.text('«مغربية»'));
    await settle(tester);
    await tester.tap(find.text('راتب: على الحساب'));
    await settle(tester);
    await shot(tester, 'trip-specialist-new');
    await tester.tap(find.text('حفظ'));
    await settle(tester);
    expect(m.specialists.first.name, 'ليلى');
    expect(m.specialists.first.later, isTrue);
    await tester.pump(const Duration(seconds: 1));
    expect(find.byType(SpecialistEditScreen), findsNothing);
    expect(find.text('ليلى'), findsOneWidget, reason: 'back on the table');
    expect(find.text('راتب'), findsOneWidget);
    await shot(tester, 'trip-specialists');

    // Sara is somewhere else this time, and goes back to her usual place.
    await tester.runAsync(() => m.addOrder('0551234567\nمساج ساعة\n300 ريال\nسارة\nحي الملقا', ''));
    final t = m.active!;
    final sp = t.specs.single;
    await show(tester, s, m, const TripScreen());
    final other = find.text('موقع آخر؟');
    await tester.ensureVisible(other);
    await tester.pump();
    await tester.tap(other);
    await settle(tester);
    expect(find.text('أين سارة هذه المرة؟'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, 'رابط الموقع الجديد'), '24.75,46.62');
    await tester.tap(find.text('استخدم هذا الرابط'));
    await settle(tester);
    expect(sp.from, const LatLng(24.75, 46.62));
    expect(m.pickLoc(sp), const LatLng(24.75, 46.62));
    expect(m.backLoc(sp), const LatLng(24.75, 46.62), reason: 'back to the same place by default');
    expect(m.specialist('a')!.otherLocs.single.loc, const LatLng(24.75, 46.62), reason: 'remembered');
    expect(m.specialist('a')!.loc, const LatLng(24.70, 46.60), reason: 'her usual place stays');
    await tester.tap(find.text('لموقعه المعتاد'));
    await settle(tester);
    expect(m.backLoc(sp), const LatLng(24.70, 46.60));
    await shot(tester, 'trip-other-place');
    // Next time: the recent place is offered, and the usual one again.
    await tester.tap(find.text('موقع آخر؟'));
    await settle(tester);
    expect(find.text('موقع سابق'), findsOneWidget);
    await tester.tap(find.text('موقعه المعتاد'));
    await settle(tester);
    expect(sp.from, isNull);
    expect(m.pickLoc(sp), const LatLng(24.70, 46.60));

    // The × clears a search.
    await show(tester, s, m, const DistrictsScreen());
    await tester.enterText(find.widgetWithText(TextField, 'ابحث عن حي'), 'زز');
    await settle(tester);
    expect(find.byTooltip('مسح'), findsOneWidget);
    await tester.tap(find.byTooltip('مسح'));
    await settle(tester);
    expect(find.byTooltip('مسح'), findsNothing);
    expect(find.text('زز'), findsNothing);

    // The report: this week, this month, a chosen range, or all.
    await show(tester, s, m, const TripReportScreen());
    for (final x in ['الأسبوع', 'الشهر', 'مخصص', 'الكل']) {
      expect(find.text(x), findsOneWidget);
    }
    await tester.tap(find.text('الكل'));
    await settle(tester);
    await tester.tap(find.text('مخصص'));
    await settle(tester);
    expect(find.byType(DateRangePickerDialog), findsOneWidget);
    await shot(tester, 'trip-report-range');
  });

  testWidgets('the model on the phone: its settings, and an order the rules could not fully read', (tester) async {
    final (s, m) = (await tester.runAsync(seeded))!;
    await show(tester, s, m, const TripListsScreen());
    final card = find.text('القراءة الذكية (بدون إنترنت)');
    await tester.scrollUntilVisible(card, 300, scrollable: vscroll);
    await settle(tester);
    expect(find.text('غير مفعّلة'), findsOneWidget);
    expect(find.text('حمّل (0.6 غيغا)'), findsOneWidget);
    expect(find.text('حمّل (2.4 غيغا)'), findsOneWidget);
    await tester.ensureVisible(find.text('حمّل (2.4 غيغا)'));
    await tester.pump();
    await shot(tester, 'trip-smart');

    m.smartModel = 'fast';
    MishwarStore.smartEngine = _FakeEngine(
      '{"amount": 350, "service": "مساج", "hours": 1, "time": "21:00", "district": "الملقا", '
      '"address": "", "specialists": [], "gender": "", "nationality": "", "prepaid": false}',
    );
    addTearDown(() => MishwarStore.smartEngine = null);
    await show(tester, s, m, const TripScreen(add: true));
    await tester.enterText(
      find.widgetWithText(TextField, 'رسالة الطلب'),
      '0551234567\nمساج\nالفلوس ثلاث مية وخمسين\nبعد صلاة العشاء\nسارة\nحي الملقا',
    );
    await tester.tap(find.text('اقرأ الطلب وابدأ'));
    await settle(tester);
    await settle(tester);
    expect(find.text('هذا ما فهمته من الرسالة'), findsOneWidget);
    expect(find.text('9:00 مساءً'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'المبلغ (ريال)'), findsWidgets);
    expect(find.textContaining('فهم النموذج'), findsOneWidget);
    await shot(tester, 'trip-smart-read');
  });
  testWidgets('several services with their specialists, two trips open, and the specialists in his order', (
    tester,
  ) async {
    final (s, m) = (await tester.runAsync(seeded))!;
    m.specialists.addAll([
      Specialist(id: 'f', name: 'ماريا', nationality: 'فلبينية'),
      Specialist(id: 'i', name: 'دوي', nationality: 'اندونيسية'),
      Specialist(id: 'r', name: 'رضا', male: true, nationality: 'فلبيني', later: true),
    ]);
    // Free before salaried, men before women, Indonesian before Filipino.
    expect(m.specialistsInOrder.map((x) => x.name).take(4), ['أحمد', 'دوي', 'ماريا', 'سارة']);
    expect(m.specialistsInOrder.last.name, 'رضا');
    await show(tester, s, m, const SpecialistsScreen());
    await tester.tap(find.text('الاسم'));
    await tester.pump();
    final ys = [
      for (final x in ['أحمد', 'دوي', 'رضا', 'سارة']) tester.getTopLeft(find.text(x)).dy,
    ];
    expect(ys, [...ys]..sort(), reason: 'A to Z after a tap on the title');
    await shot(tester, 'trip-specialists-sorted');

    await show(tester, s, m, const TripScreen(add: true));
    await tester.enterText(
      find.widgetWithText(TextField, 'رسالة الطلب'),
      '0551234567\nمساج لشخصين\n١مساج كبار سن +حمام مغربي\n١مساج تايلندي\nسارة ونورة\n600 ريال\nالساعة 10',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'موقع العميل (رابط قوقل ماب أو لوكيشن واتساب)'),
      '24.77,46.60',
    );
    await tester.tap(find.text('اقرأ الطلب وابدأ'));
    await settle(tester);
    expect(find.text('الخدمة 3'), findsOneWidget);
    expect(find.widgetWithText(TextField, 'مدة الجلسة (ساعات)'), findsNothing, reason: 'each service has its hours');
    await shot(tester, 'trip-jobs-review');
    final go = find.text('صحيح، ابدأ المشوار');
    await tester.ensureVisible(go);
    await tester.pump();
    await tester.tap(go);
    await settle(tester);
    final t = m.active!;
    final d = t.dests.single;
    expect(d.jobs, hasLength(3));
    expect(d.hours, 2);
    final noura = m.specialistMsg(t, t.specs.firstWhere((x) => x.sid == 'b'));
    expect(noura, startsWith('Thai massage (1 hour)'));
    expect(noura, isNot(contains('Moroccan')));
    final sara = m.specialistMsg(t, t.specs.firstWhere((x) => x.sid == 'a'));
    expect(sara, contains('Moroccan bath (1 hour)'));
    expect(m.customerMsg(d), isNot(contains('سارة')), reason: 'the customer is not told who gives what');
    await tester.scrollUntilVisible(find.text('الخدمة 1'), 300, scrollable: vscroll);
    await settle(tester);
    await shot(tester, 'trip-jobs');

    // Decorating: 10 more minutes, and the specialists are told.
    await tester.scrollUntilVisible(find.text('تحتاج ديكور وتزيين'), 300, scrollable: vscroll);
    await tester.scrollUntilVisible(find.text('مدفوع مسبقاً'), 300, scrollable: vscroll);
    await settle(tester);
    await tester.tap(find.text('تحتاج ديكور وتزيين'));
    await settle(tester);
    expect(t.decor, isTrue);
    expect(t.plannedMinutes, 140, reason: 'سارة: 2 hours for two services + 10 for the second + 10 decorating');
    expect(t.plannedFor('b'), 70, reason: 'نورة: one service of an hour + 10 decorating');
    expect(specialistMessage(t, t.specs.first, m.services), contains('with decoration'));
    await shot(tester, 'trip-decor');

    // Two specialists: in the best order by themselves; an arrow keeps the hand order.
    await tester.scrollUntilVisible(find.textContaining('مرتّبون تلقائياً'), -300, scrollable: vscroll);
    await settle(tester);
    await shot(tester, 'trip-route-auto');
    final firstName = t.specs.first.name;
    await tester.tap(find.byTooltip('أسفل').first);
    await settle(tester);
    expect(t.manualOrder, isTrue);
    expect(t.specs.last.name, firstName);
    expect(find.text('رتّبتهم يدوياً'), findsOneWidget);
    await tester.tap(find.text('أفضل مسار'));
    await settle(tester);
    expect(t.manualOrder, isFalse);

    // A second trip while this one is open.
    m.startNewTrip();
    await show(tester, s, m, const TripScreen(add: true));
    expect(m.active, isNull);
    await tester.enterText(
      find.widgetWithText(TextField, 'رسالة الطلب'),
      '0559998888\nبدكير\nأحمد\n200 ريال\nالساعة 11',
    );
    await tester.enterText(
      find.widgetWithText(TextField, 'موقع العميل (رابط قوقل ماب أو لوكيشن واتساب)'),
      '24.70,46.70',
    );
    await tester.tap(find.text('اقرأ الطلب وابدأ'));
    await settle(tester);
    final go2 = find.text('صحيح، ابدأ المشوار');
    await tester.ensureVisible(go2);
    await tester.pump();
    await tester.tap(go2);
    await settle(tester);
    expect(m.openTrips, hasLength(2));
    expect(m.active!.specs.single.name, 'أحمد');
    final first = find.textContaining('مشوار ${t.no} ·');
    await tester.scrollUntilVisible(first, -300, scrollable: vscroll);
    final chip = tester.widget<Text>(first).data!;
    expect(chip, allOf(contains('سارة'), contains('نورة')), reason: 'each trip shows its own specialists');
    await shot(tester, 'trip-two-open');
    await tester.tap(first);
    await settle(tester);
    expect(m.active, t);
  });
  testWidgets('التصحيحات التلقائية: learnt words and corrected messages, turned off and edited', (tester) async {
    final (s, m) = (await tester.runAsync(seeded))!;
    m.rules.add(LabelRule(id: 'r1', label: 'زمن الوصول', field: 'time', used: 3));
    m.examples.add(
      ReadExample(
        id: 'e1',
        message: 'مساج سويدي ساعة\nزمن الوصول 9\n300',
        answer: {'amount': '300', 'service': 'مساج سويدي', 'hours': '1', 'time': '21:00'},
      ),
    );
    await show(tester, s, m, const LessonsScreen());
    expect(find.text('«زمن الوصول» ← الوقت'), findsOneWidget);
    expect(find.text('استُخدمت 3 مرة'), findsOneWidget);
    await shot(tester, 'trip-lessons');
    await tester.tap(find.byType(Switch).first);
    await settle(tester);
    expect(m.rules.single.on, isFalse);
    await tester.tap(find.text('«زمن الوصول» ← الوقت'));
    await settle(tester);
    await tester.enterText(find.widgetWithText(TextField, 'زمن الوصول'), 'موعد الحضور');
    await tester.tap(find.text('حفظ'));
    await settle(tester);
    expect(m.rules.single.label, 'موعد الحضور');
    await tester.tap(find.byTooltip('حذف الرسالة'));
    await settle(tester);
    expect(m.examples, isEmpty);
  });
  testWidgets('the budget: this month and the next, hints, a limit with one tap', (tester) async {
    final (s, m) = (await tester.runAsync(seeded))!;
    await tester.runAsync(() async {
      final n = DateTime.now();
      final acc = s.accounts.first.id;
      final food = s.categoriesOf(TxnKind.expense).first.id;
      for (var k = 1; k <= 3; k++) {
        await s.saveTxn(
          Txn(
            id: 'bf$k',
            kind: TxnKind.expense,
            amount: 120000,
            accountId: acc,
            categoryId: food,
            date: DateTime(n.year, n.month - k, 8),
          ),
        );
      }
      final last = DateTime(n.year, n.month + 1, 0);
      await s.saveRecurring(
        Recurring(
          id: 'sal',
          kind: TxnKind.income,
          amount: 900000,
          accountId: acc,
          categoryId: s.categoriesOf(TxnKind.income).first.id,
          frequency: Frequency.monthly,
          startDate: last,
          nextDate: last,
          note: 'الراتب',
        ),
      );
    });
    await show(tester, s, m, const BudgetsScreen());
    expect(find.textContaining('الموازنة المتوقعة'), findsOneWidget);
    await shot(tester, 'budget');
    await tester.drag(find.byType(ListView).last, const Offset(0, -900));
    await settle(tester);
    expect(find.text('مؤشرات لتحسين ميزانيتك'), findsOneWidget);
    await tester.drag(find.byType(ListView).last, const Offset(0, 900));
    await settle(tester);
    // Finished months come first; «هذا الشهر» after them.
    final past = find.text('منتهٍ').evaluate().length;
    await tester.tap(find.byType(ChoiceChip).at(past + 1));
    await settle(tester);
    expect(find.textContaining('الرصيد أول الشهر'), findsOneWidget);
    await tester.tap(find.byType(ChoiceChip).at(past));
    await settle(tester);
    await tester.drag(find.byType(ListView).last, const Offset(0, -900));
    await settle(tester);
    final apply = find.textContaining('اعتمد الحد').first;
    await tester.ensureVisible(apply);
    await settle(tester);
    await tester.tap(apply);
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await settle(tester);
    expect(s.budgets, hasLength(1));

    // Every category on one page, written and saved at once.
    messengerKey.currentState?.clearSnackBars();
    await tester.tap(find.byTooltip('عدّل المتوقع لكل التصنيفات'));
    await settle(tester);
    expect(find.text('الدخل المتوقع'), findsOneWidget);
    await tester.pump(const Duration(seconds: 1));
    await shot(tester, 'budget-edit-all');
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), '9500');
    await tester.enterText(fields.at(2), '300');
    await tester.pump();
    expect(find.text('حفظ (2)'), findsOneWidget);
    await tester.tap(find.text('حفظ (2)'));
    await settle(tester);
    final n = DateTime.now();
    expect(s.planFixed('r:sal', DateTime(n.year, n.month + 3)), 950000, reason: 'and every month after');
    expect(s.planFixed('r:sal', DateTime(n.year, n.month - 1)), isNull, reason: 'not the months before');
    expect(find.text('الميزانية'), findsOneWidget);
  });

  testWidgets('week card example: receipts, shares, then due / paid / left, and the copied text', (tester) async {
    final (s, m) = (await tester.runAsync(seeded))!;
    final cash = s.accounts.first.id;
    final now = DateTime.now();
    final week = freelanceWeekOf(freelanceWorkDay(now));
    await tester.runAsync(() async {
      Future<void> arrive(Trip t, DateTime at) async {
        m.trips.add(t);
        final key = await s.recordTrip(t, cash, at: at);
        await m.finish(t, weekOf: TripMoney.weekOfMoment, fin: key, accountId: cash, costs: 0, at: at);
      }

      // The week before: 200 still owed.
      await arrive(
        Trip(id: 't0', no: 9, createdAt: week.subtract(const Duration(days: 2)))
          ..specs = [TripSpec(sid: 'a', name: 'سارة', amount: 5000)]
          ..dests = [Dest(id: 'd0', amount: 30000, fee: 5000)],
        week.subtract(const Duration(days: 2)),
      );
      final at = week.add(const Duration(hours: 5));
      await arrive(
        Trip(id: 't1', no: 1, createdAt: at)
          ..specs = [TripSpec(sid: 'a', name: 'سارة', amount: 15000)]
          ..dests = [Dest(id: 'd1', amount: 50000, fee: 5000)],
        at,
      );
      await arrive(
        Trip(id: 't2', no: 2, createdAt: at.add(const Duration(hours: 2)), rates: const TripRates(bonus: 1000))
          ..specs = [TripSpec(sid: 'b', name: 'نورة', amount: 12000, paidNow: false)]
          ..dests = [Dest(id: 'd2', amount: 40000, fee: 4000)],
        at.add(const Duration(hours: 2)),
      );
      await arrive(
        Trip(id: 't3', no: 3, createdAt: at.add(const Duration(hours: 4)))
          ..specs = [TripSpec(sid: 'c', name: 'أحمد', amount: 10000)]
          ..dests = [Dest(id: 'd3', amount: 30000, prepaid: true, fee: 3000)],
        at.add(const Duration(hours: 4)),
      );
      await s.saveFreelance(
        total: 20000,
        accountId: cash,
        incomeCategoryId: s.categories.firstWhere((c) => c.kind == TxnKind.income).id,
        date: at.add(const Duration(hours: 5)),
        first: 15000,
        firstName: s.tripWeeklyName,
      );
      await s.addFreelanceCost('أكياس', 2000, cash, at.add(const Duration(hours: 6)));
      await s.payFreelanceWeek(50000, cash, at.add(const Duration(hours: 7)), week: week);
    });
    final a = s.weekAccount(m, week);
    expect((a.received, a.byMe, a.byHim), (140000, 110000, 30000));
    expect((a.mine, a.his, a.specialists, a.costs), (17000, 98000, 25000, 2000));
    expect((a.due, a.paid, a.left), (65000, 50000, 15000));
    await show(tester, s, m, const FreelanceScreen());
    await tester.scrollUntilVisible(find.text('الحساب مع ${s.freelanceWeekly}'), 300, scrollable: vscroll);
    await tester.drag(vscroll, const Offset(0, -150));
    await settle(tester);
    await shot(tester, 'week-card-1');
    await tester.scrollUntilVisible(find.textContaining('النص الذي يُنسخ'), 300, scrollable: vscroll);
    await tester.tap(find.textContaining('النص الذي يُنسخ'));
    await settle(tester);
    await tester.drag(vscroll, const Offset(0, -250));
    await settle(tester);
    expect(find.textContaining('تمام الاسبوع: 160-(10×1)= 150'), findsOneWidget);
    expect(find.textContaining('150+200=350'), findsOneWidget);
    await shot(tester, 'week-card-2');
  });

  testWidgets('trip report: my income adds up to the freelance income of the app reports', (tester) async {
    final (s, m) = (await tester.runAsync(seeded))!;
    final now = DateTime.now();
    final first = DateTime(now.year, now.month - 1); // last month
    late final int recorded;
    await tester.runAsync(() async {
      final acc = s.accounts.first.id;
      Future<void> add(String id, int no, int fee, DateTime at) async {
        final t = Trip(
          id: id,
          no: no,
          createdAt: at,
          dests: [Dest(id: 'd$id', amount: 50000, fee: fee)],
        );
        t.fin = await s.recordTrip(t, acc, at: at);
        t
          ..done = true
          ..doneAt = at;
        m.trips.add(t);
      }

      await add('r1', 91, 10000, DateTime(first.year, first.month, 10, 20));
      // One in the morning of the 1st: still the work day (and the month) before, in both.
      await add('r2', 92, 7000, DateTime(first.year, first.month, 1, 1));
      await add('r3', 93, 4000, DateTime(first.year, first.month + 1, 1, 1));
      await s.saveFreelance(
        total: 5000,
        accountId: acc,
        incomeCategoryId: s.categoriesOf(TxnKind.income).last.id, // not the usual category
        date: DateTime(first.year, first.month, 12, 18),
      );
      recorded = s.freelanceIncome.where((t) => t.month == first).fold(0, (a, t) => a + t.amount);
    });
    expect(recorded, 19000);
    await show(tester, s, m, const TripReportScreen());
    await tester.tap(find.text('الشهر'));
    await settle(tester);
    await tester.tap(find.byTooltip('الشهر السابق'));
    await settle(tester);
    await tester.scrollUntilVisible(
      find.text('مجموع دخل العمل الحر (كما في التقارير)'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
    await settle(tester);
    Finder row(String label, int v) => find.descendant(
      of: find.ancestor(of: find.text(label), matching: find.byType(Row)).first,
      matching: find.text(formatMoney(v)),
    );
    expect(row('دخلك من المشاوير (مندوب + الإضافي)', 14000), findsOneWidget);
    expect(row('دخل عمل حر مسجّل بلا مشوار', 5000), findsOneWidget);
    expect(row('مجموع دخل العمل الحر (كما في التقارير)', 19000), findsOneWidget);
    expect(find.text('فرق المسجّل في العمل الحر'), findsNothing);
    await shot(tester, 'trip-report-income');

    // The app's reports: the same total, and the money handed to them apart from the debts.
    final repaid = s.debtRepaid(s.txnsInMonth(now));
    await tester.runAsync(() => s.payFreelanceWeek(20000, s.accounts.first.id, now));
    await show(tester, s, m, const ReportsScreen());
    expect(find.text('سُلّم للعمل الحر'), findsOneWidget);
    expect(s.debtRepaid(s.txnsInMonth(now)), repaid, reason: 'their money is not a debt paid');
    await shot(tester, 'reports-handed');
    await tester.tap(find.byIcon(Icons.chevron_right).first);
    await settle(tester);
    await tester.scrollUntilVisible(find.textContaining('في يوم العمل'), 300, scrollable: vscroll);
    expect(find.textContaining(formatMoney(19000)), findsWidgets);
    await shot(tester, 'reports-freelance');
    await tester.tap(find.text('المدة كاملة').first);
    await settle(tester);
    // Everything recorded is in the points, the last one today.
    final total = s.freelanceIncome.where((x) => !x.date.isAfter(now)).fold(0, (a, x) => a + x.amount);
    expect(find.textContaining('المجموع ${formatMoney(total)}'), findsOneWidget);
    await shot(tester, 'reports-freelance-all');
  });
}

class _FakeEngine implements SmartEngine {
  final String reply;
  _FakeEngine(this.reply);
  @override
  Future<String?> ask(String system, String prompt) async => reply;
}
