import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:my_finance/data/db.dart';
import 'package:my_finance/data/purchases.dart';
import 'package:my_finance/data/specs.dart';
import 'package:my_finance/main.dart' show appTheme;
import 'package:my_finance/services/sync.dart';
import 'package:my_finance/state/app_state.dart';
import 'package:my_finance/ui/feedback.dart';
import 'package:my_finance/ui/specs_screen.dart';
import 'package:my_finance/ui/wish_tab.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

class _NoSync extends SyncService {
  _NoSync(super.state);
  @override
  bool get configured => false;
  @override
  Future<void> sync({bool onlyReloadOnChange = false}) async {}
}

void main() {
  sqfliteFfiInit();
  final shots = Platform.environment['SHOTS'] == '1';
  final seed = jsonDecode(File('assets/specs_seed.json').readAsStringSync()) as Map<String, dynamic>;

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

  Future<AppState> fresh() async {
    await databaseFactoryFfi.deleteDatabase(inMemoryDatabasePath);
    final db = await AppDatabase.open(factory: databaseFactoryFfi, path: inMemoryDatabasePath);
    final s = AppState(db);
    await s.load();
    return s;
  }

  test('scores: weighted average, coverage, essential gaps, reading', () {
    const p = SpecProduct(
      id: 'p',
      name: 'لابتوب',
      criteria: [
        SpecCriterion(id: 'a', title: 'المعالج', weight: 3, essential: true),
        SpecCriterion(id: 'b', title: 'الذاكرة', weight: 3, essential: true),
        SpecCriterion(id: 'c', title: 'الوزن', weight: 2),
        SpecCriterion(id: 'd', title: 'البطارية', weight: 2),
      ],
      candidates: [
        SpecCandidate(id: 'x', name: 'X', scores: {'a': '9', 'b': '8', 'c': '6', 'd': 'NR'}, price: 300000),
        SpecCandidate(id: 'y', name: 'Y', scores: {'a': '10', 'b': '5', 'c': '9', 'd': '9'}, price: 250000),
        SpecCandidate(id: 'z', name: 'Z', scores: {'a': '9', 'd': 'N/A'}),
      ],
    );
    final x = p.candidates[0], y = p.candidates[1], z = p.candidates[2];
    expect(p.average(x), closeTo((27 + 24 + 12) / 8, 1e-9));
    expect(p.coverage(x), 0.8);
    expect(p.reading(x), SpecReading.comparable);
    expect(p.gaps(y).map((c) => c.id), ['b'], reason: 'essential below 6');
    expect(p.reading(y), SpecReading.gap);
    expect(p.reading(z), SpecReading.incomplete, reason: 'scored on 3 of 10 weight');
    expect(p.ranked.map((k) => k.id), ['x', 'z', 'y']);
    expect(p.cheapest, 250000);
    expect(SpecProduct.decode(p.encode())!.encode(), p.encode());
  });

  test('the bundled guides: import once, linked to wishes of the same name', () async {
    final s = await fresh();
    await s.saveWish(const WishItem(id: 'w1', category: 'أجهزة', name: 'لابتوب', price: 300000));
    final n = await s.importSpecs(seed);
    expect(n, 28);
    expect(await s.importSpecs(seed), 0, reason: 'names already there are skipped');
    final laptop = s.specs.firstWhere((p) => p.name == 'لابتوب');
    expect(laptop.wishId, 'w1');
    expect(s.specForWish(s.wishlist.first)!.id, laptop.id);
    expect(laptop.criteria.length, 9);
    expect(laptop.criteria.first.essential, isTrue);
    expect(laptop.questions, isNotEmpty);
    final phone = s.specs.firstWhere((p) => p.name == 'الجوال');
    final a17 = phone.candidates.firstWhere((k) => k.name.contains('A17'));
    expect(phone.gaps(a17), hasLength(1));
    expect(a17.price, 109500);
    // Added to the wishlist with the best priced candidate.
    final car = s.specs.firstWhere((p) => p.name == 'السيارة');
    await s.addSpecToWishlist(car);
    final w = s.wishlist.firstWhere((w) => w.name == 'السيارة');
    expect(s.spec(car.id)!.wishId, w.id);
    expect(w.price, isNotNull);
    final undo = await s.deleteSpec(car.id);
    expect(s.spec(car.id), isNull);
    await undo();
    expect(s.spec(car.id), isNotNull);
  });

  test('a guide goes up with the phone\'s own data and comes down on another phone', () async {
    Future<AppDatabase> phone() =>
        AppDatabase.open(factory: databaseFactoryFfi, path: '${Directory.systemTemp.createTempSync('sp').path}/p.db');
    const space = 'p-me';
    final a = await phone();
    await a.setMeta('spec:old', '{"id":"old","name":"قبل"}');
    await a.syncKv(space); // first sync: what only this phone had goes up
    await a.setMeta('spec:new', '{"id":"new","name":"بعد"}');
    final up = {for (final r in await a.dirtyRows(AppDatabase.kvTable)) r['id']: r['value']};
    expect(up.keys, containsAll(['$space|spec:old', '$space|spec:new']));
    final b = await phone();
    for (final r in await a.dirtyRows(AppDatabase.kvTable)) {
      await b.applyRemote(AppDatabase.kvTable, Map.of(r)..remove('dirty'));
    }
    expect(await b.syncKv(space), isTrue);
    expect((await b.specRows()).keys, containsAll(['spec:old', 'spec:new']));
    // Deleted on one phone, gone from the other.
    await a.setMeta('spec:old', null);
    for (final r in await a.dirtyRows(AppDatabase.kvTable)) {
      await b.applyRemote(AppDatabase.kvTable, Map.of(r)..remove('dirty'));
    }
    expect(await b.syncKv(space), isTrue);
    expect((await b.specRows()).keys, ['spec:new']);
  });

  Future<void> show(WidgetTester tester, AppState s, Widget page) async {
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
          locale: const Locale('ar'),
          supportedLocales: const [Locale('ar')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          theme: appTheme(Brightness.light),
          home: page,
        ),
      ),
    );
    await tester.pump(const Duration(milliseconds: 600));
    expect(tester.takeException(), isNull);
  }

  Future<void> shot(String name) async {
    if (shots) await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/$name.png'));
  }

  testWidgets('guide, product, candidate and score screens', (tester) async {
    final s = (await tester.runAsync(() async {
      final s = await fresh();
      await s.saveWish(const WishItem(id: 'w1', category: 'أجهزة', name: 'الجوال', price: 150000));
      await s.importSpecs(seed);
      return s;
    }))!;
    await show(tester, s, const SpecsGuideScreen());
    expect(find.text('الأجهزة الإلكترونية'), findsOneWidget);
    await shot('specs_guide');

    final phone = s.specs.firstWhere((p) => p.name == 'الجوال');
    await show(tester, s, SpecProductScreen(phone.id));
    expect(find.text('مستبعد حتى حل الفجوة'), findsOneWidget);
    expect(find.textContaining('في الرغبات'), findsOneWidget);
    await shot('specs_candidates');

    await tester.tap(find.textContaining('البنود ('));
    await tester.pumpAndSettle();
    await tester.tap(find.text('الذاكرة العشوائية والتخزين'));
    await tester.pumpAndSettle();
    expect(find.text('الحد الأدنى المقبول'), findsOneWidget);
    await shot('specs_criteria');

    await tester.tap(find.textContaining('قبل الشراء ('));
    await tester.pumpAndSettle();
    await shot('specs_questions');

    final best = phone.ranked.first;
    await show(tester, s, CandidateScreen(phone.id, best.id));
    await shot('specs_candidate');
    final c = phone.criteria[2];
    await tester.tap(find.text(c.title));
    await tester.pumpAndSettle();
    await tester.tap(find.widgetWithText(ChoiceChip, '7'));
    await tester.pump();
    await shot('specs_score');
    await tester.tap(find.text('حفظ'));
    await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 300)));
    await tester.pumpAndSettle();
    expect(s.spec(phone.id)!.candidates.firstWhere((k) => k.id == best.id).scores[c.id], '7');
  });

  testWidgets('the wish window opens its guide', (tester) async {
    final s = (await tester.runAsync(() async {
      final s = await fresh();
      await s.saveWish(const WishItem(id: 'w1', category: 'أجهزة', name: 'لابتوب', price: 300000));
      await s.importSpecs(seed);
      return s;
    }))!;
    await show(tester, s, const Scaffold(body: WishTab()));
    expect(find.text('دليل المواصفات'), findsOneWidget);
    await tester.tap(find.text('لابتوب'));
    await tester.pumpAndSettle();
    expect(find.text('المواصفات والمرشحون'), findsOneWidget);
    expect(find.textContaining('9 بند'), findsOneWidget);
    await shot('specs_wish_form');
    await tester.tap(find.text('المواصفات والمرشحون'));
    await tester.pumpAndSettle();
    expect(find.byType(SpecProductScreen), findsOneWidget);
  });
}
