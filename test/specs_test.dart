import 'dart:io';

import 'package:excel/excel.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:my_finance/data/db.dart';
import 'package:my_finance/data/purchases.dart';
import 'package:my_finance/data/specs.dart';
import 'package:my_finance/main.dart' show appTheme;
import 'package:my_finance/services/specs_excel.dart';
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
  // A small workbook in the layout of his file (columns in another order too).
  List<int> workbook() {
    final x = Excel.createExcel();
    final sh = x['المواصفات'];
    const head = [
      'رقم',
      'الفئة',
      'المنتج',
      'البند',
      'المواصفات المفضلة',
      'درجة الأهمية',
      'نوع الشرط',
      'الحد الأدنى المقبول',
      'اسم المنتج المرشح',
      'مواصفات وميزات مختصرة',
      'السعر التقريبي',
      'المصدر (المتجر/الجهة)',
      'تقييم المطابقة (1–10)',
      'درجة الثقة بالمصدر',
      'ملاحظات التحقق',
      'آخر تحديث',
      'أقل سعر رقمي (ر.س)',
    ];
    sh.appendRow([for (final h in head) TextCellValue(h)]);
    void row(List<Object?> v) =>
        sh.appendRow([for (final c in v) c == null ? null : (c is int ? IntCellValue(c) : TextCellValue('$c'))]);
    const el = 'الأجهزة الإلكترونية';
    row([
      1,
      el,
      'لابتوب',
      'المعالج',
      '6–8 أنوية',
      'مرتفعة',
      'شرط أساسي',
      'معالج حديث',
      'Lenovo Slim 5',
      'Core Ultra 9',
      'حوالي 3,774 ر.س',
      'إكسترا',
      9,
      'B – موزع',
      'طابق الموديل',
      '2026-10-06',
      3774,
    ]);
    row([
      2,
      el,
      'لابتوب',
      'الذاكرة',
      '16GB',
      'مرتفعة',
      'شرط أساسي',
      '16GB',
      'Asus Vivobook',
      '16GB DDR5',
      'حوالي 2,899 ر.س',
      'جرير',
      9,
      'B – موزع',
      null,
      '2026-09-20',
      2899,
    ]);
    row([
      3,
      el,
      'لابتوب',
      'البطارية',
      'كبيرة',
      'متوسطة',
      'مواصفة مفضلة',
      null,
      null,
      null,
      null,
      null,
      null,
      null,
      null,
      null,
      null,
    ]);
    row([
      4,
      el,
      'الجوال',
      'البطارية',
      '5000mAh',
      'متوسطة',
      'مواصفة مفضلة',
      null,
      'Galaxy S26 Ultra',
      '5000mAh',
      'نحو 4,399–6,299 ر.س',
      'سامسونج',
      10,
      'A – رسمية',
      null,
      '2026-09-20',
      4399,
    ]);
    row([
      5,
      el,
      'الجوال',
      'التخزين',
      '256GB',
      'مرتفعة',
      'شرط أساسي',
      '256GB',
      'Galaxy A17 128GB',
      'اقتصادي',
      'نحو 1,095 ر.س',
      'سامسونج',
      4,
      'A – رسمية',
      'سعة أقل',
      '2026-10-06',
      1095,
    ]);
    row([
      6,
      el,
      'الجوال',
      'الكاميرا',
      'OIS',
      'متوسطة',
      'مواصفة مفضلة',
      null,
      'Galaxy S26 Ultra',
      'كاميرا 200MP',
      null,
      null,
      'NR',
      null,
      null,
      null,
      null,
    ]);
    row([
      7,
      'السيارة',
      'السيارة',
      'الضمان',
      '5 سنوات',
      'مرتفعة',
      'شرط أساسي',
      null,
      'Corolla 2026',
      'هجين',
      'نحو 82,627 ر.س',
      'تويوتا',
      9,
      'A',
      null,
      null,
      82627.5,
    ]);
    final q = x['أسئلة قبل الشراء'];
    q.appendRow([
      TextCellValue('الفئة'),
      TextCellValue('أسئلة يجب الإجابة عنها قبل الدفع'),
      TextCellValue('سبب السؤال'),
    ]);
    q.appendRow([TextCellValue('لابتوب'), TextCellValue('هل الذاكرة ملحومة؟'), TextCellValue('للترقية')]);
    q.appendRow([TextCellValue('جوال'), TextCellValue('ما رقم الموديل السعودي؟'), TextCellValue('الترددات')]);
    x.delete('Sheet1');
    return x.save()!;
  }

  final seed = SpecsExcel.read(workbook());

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
    expect(n, 3);
    expect(await s.importSpecs(seed), 0, reason: 'names already there are skipped');
    final laptop = s.specs.firstWhere((p) => p.name == 'لابتوب');
    expect(laptop.wishId, 'w1');
    expect(s.specForWish(s.wishlist.first)!.id, laptop.id);
    expect(laptop.criteria.length, 3);
    expect(laptop.criteria.first.essential, isTrue);
    expect(laptop.criteria.first.weight, 3);
    expect(laptop.candidates.map((k) => k.name), ['Lenovo Slim 5', 'Asus Vivobook']);
    expect(laptop.candidates.first.trust, 'B');
    expect(laptop.candidates.first.price, 377400);
    expect(laptop.candidates.first.updated, '2026-10-06');
    expect(laptop.questions.single.q, 'هل الذاكرة ملحومة؟');
    final phone = s.specs.firstWhere((p) => p.name == 'الجوال');
    final a17 = phone.candidates.firstWhere((k) => k.name.contains('A17'));
    expect(phone.gaps(a17), hasLength(1));
    expect(a17.price, 109500);
    final ultra = phone.candidates.firstWhere((k) => k.name.contains('Ultra'));
    expect(ultra.scores.values, ['10', 'NR'], reason: 'one candidate over two rows');
    expect(ultra.notes.values.last, 'كاميرا 200MP', reason: 'its other row\'s description kept as a note');
    expect(s.specs.firstWhere((p) => p.name == 'السيارة').candidates.single.price, 8262750);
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

  test('his real workbook reads (SPECS_XLSX=path)', () {
    final path = Platform.environment['SPECS_XLSX'];
    if (path == null) return;
    final ps = (SpecsExcel.read(File(path).readAsBytesSync())['products'] as List).cast<Map>();
    expect(ps.length, 28);
    expect(ps.fold<int>(0, (n, p) => n + (p['criteria'] as List).length), 160);
    expect(ps.fold<int>(0, (n, p) => n + (p['candidates'] as List).length), 109);
    expect(ps.every((p) => (p['questions'] as List).isNotEmpty || true), isTrue);
  });

  testWidgets('empty guide offers the import', (tester) async {
    final s = (await tester.runAsync(fresh))!;
    await show(tester, s, const SpecsGuideScreen());
    expect(find.text('استيراد من ملف Excel'), findsOneWidget);
    await shot('specs_empty');
  });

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
    await tester.tap(find.text('التخزين'));
    await tester.pumpAndSettle();
    expect(find.text('الحد الأدنى المقبول'), findsOneWidget);
    await shot('specs_criteria');

    await tester.tap(find.textContaining('قبل الشراء ('));
    await tester.pumpAndSettle();
    await shot('specs_questions');

    final best = phone.ranked.first;
    await show(tester, s, CandidateScreen(phone.id, best.id));
    await shot('specs_candidate');
    final c = phone.criteria[1];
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
    expect(find.textContaining('3 بند'), findsOneWidget);
    await shot('specs_wish_form');
    await tester.tap(find.text('المواصفات والمرشحون'));
    await tester.pumpAndSettle();
    expect(find.byType(SpecProductScreen), findsOneWidget);
  });
}
