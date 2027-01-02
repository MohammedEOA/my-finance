import 'dart:async';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:my_finance/data/db.dart';
import 'package:my_finance/data/purchases.dart';
import 'package:my_finance/main.dart' show appTheme;
import 'package:my_finance/state/app_state.dart';
import 'package:my_finance/state/price_hunt.dart';
import 'package:my_finance/services/reminders.dart';
import 'package:my_finance/ui/shell.dart';
import 'package:my_finance/ui/price_hunt_screen.dart';
import 'package:my_finance/ui/shop_tab.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
// ignore: depend_on_referenced_packages
import 'package:url_launcher_platform_interface/link.dart';
// ignore: depend_on_referenced_packages
import 'package:url_launcher_platform_interface/url_launcher_platform_interface.dart';

class _Launcher extends UrlLauncherPlatform {
  final List<String> opened;
  _Launcher(this.opened);
  @override
  LinkDelegate? get linkDelegate => null;
  @override
  Future<bool> launchUrl(String url, LaunchOptions options) async {
    opened.add(url);
    return true;
  }
}

/// «قارن الأسعار» and «سلة الأسبوع» with pages faked (no web view in tests).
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

  setUp(PriceRunner.instance.reset);
  tearDown(() => PriceHunter.fake = null);

  Future<AppState> seeded() async {
    await databaseFactoryFfi.deleteDatabase(inMemoryDatabasePath);
    final db = await AppDatabase.open(factory: databaseFactoryFfi, path: inMemoryDatabasePath);
    final s = AppState(db);
    await s.load();
    await s.saveShopItem(const ShopItem(id: 'a', name: 'حليب', section: 'طعام', needed: true, stdQty: 2));
    await s.saveShopItem(const ShopItem(id: 'b', name: 'أرز', section: 'طعام', needed: true));
    await s.saveShopItem(const ShopItem(id: 'c', name: 'مناديل', section: 'منظفات', needed: true));
    await s.saveBrand(const ShopBrand(id: 'x', itemId: 'a', brand: 'المراعي', size: '1 لتر', preferred: true));
    await s.saveBrand(const ShopBrand(id: 'y', itemId: 'b', brand: 'الشعلان', size: '5 كجم', preferred: true));
    PriceMemory.instance.reset();
    await PriceMemory.instance.load(db);
    return s;
  }

  Future<void> show(WidgetTester tester, AppState s, Widget page, {String? name}) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(
      ChangeNotifierProvider<AppState>.value(
        value: s,
        child: MaterialApp(
          key: UniqueKey(),
          debugShowCheckedModeBanner: false,
          locale: const Locale('ar'),
          supportedLocales: const [Locale('ar')],
          localizationsDelegates: GlobalMaterialLocalizations.delegates,
          theme: appTheme(Brightness.light),
          home: page,
        ),
      ),
    );
    for (var i = 0; i < 12; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 30)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(tester.takeException(), isNull);
    if (shots && name != null) {
      await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/$name.png'));
    }
  }

  /// Opens «النوع والماركة والحجم».
  Future<void> narrow(WidgetTester tester) async {
    final row = find.byKey(const ValueKey('narrow'));
    await tester.scrollUntilVisible(row, 200, scrollable: find.byType(Scrollable).first);
    await tester.tap(row);
    await tester.pump();
    await tester.drag(find.byType(ListView).first, const Offset(0, -250));
    await tester.pump(const Duration(milliseconds: 400));
  }

  testWidgets('one product: offers from every store, exact matches first, auto-saved', (tester) async {
    final s = (await tester.runAsync(seeded))!;
    final db = s.db;
    final day = DateTime.now().subtract(const Duration(days: 5));
    await tester.runAsync(
      () => PriceMemory.instance.add(
        PriceMemory.shopKey('a', 'x'),
        PriceRecord('نون', 'حليب المراعي 1 لتر', 690, '', day),
      ),
    );
    PriceHunter.fake = (src, q) async => switch (src.id) {
      'google' => const [
        PriceOffer('google', 'نعناع', 'حليب المراعي طازج كامل الدسم 1 لتر', 625, 'https://a'),
        PriceOffer('google', 'الدانوب', 'حليب المراعي طازج 2 لتر', 1150, 'https://b'),
      ],
      'noon' => const [PriceOffer('noon', 'نون', 'حليب المراعي طازج 1 لتر', 650, 'https://c')],
      'carrefour' => const [PriceOffer('carrefour', 'كارفور', 'حليب نادك 1 لتر', 575, 'https://d')],
      _ => const [],
    };
    await show(tester, s, ShopItemScreen(itemId: 'a'), name: 'price_item');
    expect(find.text('قارن الأسعار في المتاجر'), findsOneWidget);
    await show(tester, s, PriceHuntScreen(want: wantOfShop(s, s.shopItem('a')!)), name: 'price_hunt');
    expect(find.textContaining('نعناع'), findsWidgets);
    final best = PriceMemory.instance.best(PriceMemory.shopKey('a', 'x'))!;
    expect(best.store, 'نعناع');
    expect(best.price, 625);
    // Nadec is another brand: never saved on its own.
    expect(
      PriceMemory.instance.latestByStore(PriceMemory.shopKey('a', 'x')).map((r) => r.store),
      isNot(contains('كارفور')),
    );
    expect(identical(db, s.db), isTrue);
  });

  testWidgets('no size: sizes offered, prices kept only for the one picked', (tester) async {
    final s = (await tester.runAsync(seeded))!;
    await tester.runAsync(() async {
      await s.saveShopItem(const ShopItem(id: 'z', name: 'زبادي', section: 'طعام', needed: true));
      await s.saveBrand(const ShopBrand(id: 'sz', itemId: 'z', brand: 'الصافي', preferred: true));
    });
    final key = PriceMemory.shopKey('z', 'sz');
    PriceHunter.fake = (src, q) async => src.id != 'google'
        ? const []
        : const [
            PriceOffer('google', 'Dukan | الدكان', 'زبادي الصافي كامل الدسم 120 غرام', 130, 'https://a'),
            PriceOffer('google', 'أمازون', 'زبادي طازج كامل الدسم من الصافي، 120 جم', 150, 'https://b'),
            PriceOffer('google', 'كارفور', 'الصافي زبادي كامل الدسم 170 جم', 200, 'https://c'),
            PriceOffer('google', 'كارفور', 'الصافي زبادي كامل الدسم 1 كجم', 850, 'https://d'),
            PriceOffer('google', 'citymarkets.store', 'زبادي الصافي 1 كيلو', 825, 'https://e'),
            PriceOffer('google', 'نون', 'زبادي الصافي 170 جم، عبوة من 6', 863, 'https://f'),
          ];
    await show(tester, s, PriceHuntScreen(want: wantOfShop(s, s.shopItem('z')!)), name: 'price_sizes');
    // Best value by itself: a kilo at 8.25, not the small pot at 1.30.
    expect(PriceMemory.instance.best(key)!.price, 825);
    await narrow(tester);
    await tester.tap(find.widgetWithText(FilterChip, '1 كجم'));
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    if (shots) await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/price_size_picked.png'));
    expect(PriceMemory.instance.latestByStore(key).map((r) => r.price), [825, 850]);
    // The basket and the next search know the size.
    expect(wantOfShop(s, s.shopItem('z')!).size, '1 كجم');
    // A second size: best value first, with the price of a kilo.
    await tester.tap(find.widgetWithText(FilterChip, '6 × 170 جم'));
    for (var i = 0; i < 5; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.text('الأفضل قيمة'), findsOneWidget);
    await tester.drag(find.byType(ListView), const Offset(0, -300));
    await tester.pump();
    expect(find.textContaining('للكيلو'), findsWidgets);
    if (shots) await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/price_value.png'));
  });

  testWidgets('kind, then brands, then size; a result ruled out by a word', (tester) async {
    final s = (await tester.runAsync(seeded))!;
    await tester.runAsync(() async {
      await s.saveShopItem(const ShopItem(id: 'q', name: 'قشطة', section: 'طعام', needed: true));
      await s.saveBrand(const ShopBrand(id: 'sq', itemId: 'q', brand: '', size: '80 جم', preferred: true));
    });
    final key = wantOfShop(s, s.shopItem('q')!).key;
    PriceHunter.fake = (src, q) async => switch (src.id) {
      'google' => const [PriceOffer('google', 'سوق', 'Whipped topping 200ml', 900, '')],
      'pricena' => const [
        PriceOffer('pricena', 'اي باي', 'قشطة بوك 80 جم', 146200, ''),
        PriceOffer('pricena', 'نون', 'بسبوسة قشطة 80 جم', 200, ''),
        PriceOffer('pricena', 'نون', 'قشطة بوك 80 جم', 450, ''),
        PriceOffer('pricena', 'كارفور', 'قشطة المراعي 80 جم', 400, ''),
        PriceOffer('pricena', 'لولو', 'قشطة نادك بالعسل 80 جم', 350, ''),
        PriceOffer('pricena', 'بنده', 'قشطة بوك 170 جم', 800, ''),
      ],
      _ => const [],
    };
    Future<void> settle() async {
      for (var i = 0; i < 6; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    List<int> kept() => PriceMemory.instance.latestByStore(key).map((r) => r.price).toList();
    await show(tester, s, PriceHuntScreen(want: wantOfShop(s, s.shopItem('q')!)), name: 'price_kinds');
    expect(kept(), [350, 400, 450]);
    expect(find.text('قوقل للتسوق 0 من 1'), findsOneWidget);
    // Some brands.
    await narrow(tester);
    await tester.tap(find.widgetWithText(FilterChip, 'بوك'));
    await settle();
    await tester.tap(find.widgetWithText(FilterChip, 'المراعي'));
    await settle();
    expect(kept(), [400, 450]);
    if (shots) await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/price_brands.png'));
    expect(wantOfShop(s, s.shopItem('q')!).brands.toSet(), {'بوك', 'المراعي'});
    // All again, then without honey.
    await tester.tap(find.widgetWithText(FilterChip, 'كل الماركات'));
    await settle();
    expect(kept(), [350, 400, 450]);
    await tester.scrollUntilVisible(find.byIcon(Icons.block).first, 200, scrollable: find.byType(Scrollable).first);
    await tester.tap(find.byIcon(Icons.block).first);
    await settle();
    await tester.tap(find.widgetWithText(FilterChip, 'بالعسل'));
    await settle();
    if (shots) await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/price_exclude.png'));
    await tester.tap(find.widgetWithText(FilledButton, 'استبعد'));
    await settle();
    expect(kept(), [400, 450]);
    await tester.scrollUntilVisible(find.text('بدون: بالعسل'), -200, scrollable: find.byType(Scrollable).first);
    expect(tester.takeException(), isNull);
  });

  testWidgets('the week basket: cheapest mix, one store, two stores', (tester) async {
    final s = (await tester.runAsync(seeded))!;
    final now = DateTime.now();
    await tester.runAsync(() async {
      final m = PriceMemory.instance;
      await m.addAll(PriceMemory.shopKey('a', 'x'), [
        PriceRecord('نعناع', 'حليب', 625, '', now),
        PriceRecord('بنده', 'حليب', 600, '', now),
      ]);
      await m.addAll(PriceMemory.shopKey('b', 'y'), [
        PriceRecord('نعناع', 'أرز', 3995, '', now),
        PriceRecord('بنده', 'أرز', 4200, '', now),
        PriceRecord('أمازون', 'أرز', 3650, '', now),
      ]);
    });
    await show(tester, s, const PriceBasketScreen(), name: 'price_basket');
    expect(find.textContaining('الأفضل لكل صنف'), findsOneWidget);
    await tester.scrollUntilVisible(find.textContaining('لا سعر بعد'), 200, scrollable: find.byType(Scrollable).first);
    await tester.drag(find.byType(ListView).first, const Offset(0, 2000));
    await tester.pump();
    await tester.tap(find.textContaining('الأفضل لكل صنف'));
    await tester.pumpAndSettle();
    if (shots) await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/price_basket_open.png'));
    // What the guide says is not bought online is not searched.
    await tester.runAsync(
      () => PriceMemory.instance.importGuide('{"kind":"mali-price-guide","items":[{"name":"مناديل","skip":true}]}'),
    );
    await tester.pumpAndSettle();
    expect(find.textContaining('بلا سعر'), findsNothing);
    await tester.scrollUntilVisible(
      find.text('لا يُبحث عنها حسب دليلك: مناديل'),
      200,
      scrollable: find.byType(Scrollable).first,
    );
  });

  testWidgets('the list search: several shops at once, goes on after leaving the page, tells at the end', (
    tester,
  ) async {
    final s = (await tester.runAsync(seeded))!;
    var open = 0, most = 0, pages = 0;
    PriceHunter.fake = (src, q) async {
      open++;
      pages++;
      if (open > most) most = open;
      await Future<void>.delayed(const Duration(milliseconds: 40));
      open--;
      return q.startsWith('حليب') ? [PriceOffer(src.id, src.name, 'حليب المراعي 1 لتر', 600, '')] : const [];
    };
    final told = <String>[];
    s.onAlert = (title, body, [payload]) => told.add('$title: $body');
    await show(tester, s, const PriceBasketScreen(), name: 'price_basket_empty');
    await tester.tap(find.text('بحث شامل'));
    await tester.pump();
    await tester.tap(find.textContaining('بلا سعر (~'));
    await tester.pump();
    if (shots) await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/price_basket_running.png'));
    // Another screen: the search is not tied to the page that started it.
    await tester.pumpWidget(const SizedBox());
    for (var i = 0; i < 100 && PriceRunner.instance.busy; i++) {
      await tester.pump(const Duration(milliseconds: 40));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5))); // saving
    }
    expect(most, PriceRunner.lanes);
    expect(pages, 3 * 9);
    expect(PriceMemory.instance.best(PriceMemory.shopKey('a', 'x'))!.price, 600);
    expect(told, ['انتهت مقارنة أسعار القائمة: 3 صنف، منها 2 تحتاج اختيارك']);
  });

  testWidgets('the list: best value on its own, and big stores for what the first sites lack', (tester) async {
    final s = (await tester.runAsync(seeded))!;
    await tester.runAsync(() async {
      for (final id in ['a', 'b', 'c']) {
        await s.saveShopItem(s.shopItem(id)!.copyWith(needed: false));
      }
      await s.saveShopItem(const ShopItem(id: 'o', name: 'زيت الذرة', section: 'طعام', needed: true));
      await s.saveShopItem(
        const ShopItem(id: 'f', name: 'فاصوليا', section: 'طعام', subsection: 'الحبوب، البقوليات', needed: true),
      );
    });
    final asked = <String>[];
    PriceHunter.fake = (src, q) async {
      asked.add('${src.id}:$q');
      if (q.startsWith('فاصوليا')) {
        return src.id != 'panda'
            ? const []
            : const [
                PriceOffer('google', 'أمازون', 'فاصوليا حمراء من هالي، 400 غرام', 199, ''),
                PriceOffer('google', 'نون', 'المهباج فاصوليا بيضاء 1 كجم', 1100, ''),
                PriceOffer('google', 'لولو', 'فاصوليا حمراء 500 جم', 700, ''),
              ];
      }
      return src.id == 'lulu' ? const [PriceOffer('lulu', 'لولو', 'عافية زيت ذرة 1.5 لتر', 1895, '')] : const [];
    };
    final told = <String>[];
    s.onAlert = (title, body, [payload]) => told.add(body);
    await show(tester, s, const PriceBasketScreen());
    await tester.tap(find.textContaining('بلا سعر (~'));
    for (var i = 0; i < 60; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
      await tester.pump(const Duration(milliseconds: 40));
    }
    PriceRecord? best(String id) => PriceMemory.instance.best(PriceMemory.shopKey(id, null));
    expect(best('f')!.price, 1100);
    expect(best('o')!.store, 'لولو');
    expect(asked, contains('google:زيت الذرة'));
    expect(asked, isNot(contains('google:فاصوليا حبوب')));
    expect(asked, isNot(contains('lulu:فاصوليا')));
    expect(told, ['وُجدت أسعار 2 صنف']);
    if (shots) await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/price_auto.png'));
    await show(tester, s, PriceHuntScreen(want: wantOfShop(s, s.shopItem('f')!)), name: 'price_beans');
    await narrow(tester);
    expect(find.widgetWithText(FilterChip, 'معلب'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilterChip, 'معلب'));
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(wantOfShop(s, s.shopItem('f')!).types.toSet(), {'f:dry', 'f:canned'});
  });

  test('stopping leaves nothing waiting and tells nothing', () async {
    PriceMemory.instance.reset();
    PriceHunter.fake = (src, q) => Future.delayed(const Duration(milliseconds: 20), () => const []);
    final r = PriceRunner.instance;
    var told = 0;
    r.onFinished = (_, _) => told++;
    r.huntAll(const [PriceWant('k1', 'سكر'), PriceWant('k2', 'ملح')], PriceSource.defaults);
    r.stop();
    await Future<void>.delayed(const Duration(milliseconds: 80));
    expect(r.busy, isFalse);
    expect(r.busyFor('k1') || r.busyFor('k2'), isFalse);
    expect(told, 0);
  });

  testWidgets('a result with no link: its page is looked for at the store and kept', (tester) async {
    final s = (await tester.runAsync(seeded))!;
    final opened = <String>[];
    UrlLauncherPlatform.instance = _Launcher(opened);
    PriceHunter.fake = (src, q) async =>
        src.id == 'google' ? const [PriceOffer('google', 'بنده', 'حليب المراعي 1 لتر', 600, '')] : const [];
    final looked = <String>[];
    PriceHunter.fakePage = (store, title) async {
      looked.add('$store: $title');
      return 'https://panda.sa/ar/p/7';
    };
    addTearDown(() => PriceHunter.fakePage = null);
    await show(tester, s, PriceHuntScreen(want: wantOfShop(s, s.shopItem('a')!)));
    for (var i = 0; i < 20; i++) {
      await tester.pump(const Duration(milliseconds: 40));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
    }
    await tester.tap(find.widgetWithText(ListTile, 'حليب المراعي 1 لتر').last);
    for (var i = 0; i < 12; i++) {
      await tester.pump(const Duration(milliseconds: 100));
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 5)));
    }
    expect(looked, ['بنده: حليب المراعي 1 لتر']);
    expect(opened, ['https://panda.sa/ar/p/7']);
    expect(find.byType(AlertDialog), findsNothing);
    expect(PriceMemory.instance.best(PriceMemory.shopKey('a', 'x'))!.url, 'https://panda.sa/ar/p/7');
  });

  testWidgets('a store hidden for good, and a word corrected from brand to kind', (tester) async {
    final s = (await tester.runAsync(seeded))!;
    await tester.runAsync(() => s.saveShopItem(const ShopItem(id: 'q', name: 'زبادي', section: 'طعام', needed: true)));
    final key = wantOfShop(s, s.shopItem('q')!).key;
    PriceHunter.fake = (src, q) async => src.id != 'google'
        ? const []
        : const [
            PriceOffer('google', 'متجر بعيد', 'يوناني زبادي نادك 1 كجم', 300, 'https://a.sa/1'),
            PriceOffer('google', 'نون', 'يوناني زبادي المراعي 1 كجم', 900, 'https://b.sa/1'),
            PriceOffer('google', 'كارفور', 'يوناني زبادي ندى 1 كجم', 950, 'https://d.sa/1'),
            PriceOffer('google', 'لولو', 'زبادي المراعي 1 كجم', 800, 'https://c.sa/1'),
          ];
    Future<void> settle() async {
      for (var i = 0; i < 8; i++) {
        await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
        await tester.pump(const Duration(milliseconds: 100));
      }
    }

    List<String> stores() => PriceMemory.instance.latestByStore(key).map((r) => r.store).toList();
    await show(tester, s, PriceHuntScreen(want: wantOfShop(s, s.shopItem('q')!)));
    await settle();
    expect(stores(), contains('متجر بعيد'));
    await tester.scrollUntilVisible(find.byIcon(Icons.block).first, 200, scrollable: find.byType(Scrollable).first);
    await tester.tap(find.byIcon(Icons.block).first);
    await settle();
    if (shots) await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/price_block.png'));
    await tester.tap(find.text('لا أريد متجر متجر بعيد في أي صنف'));
    await settle();
    expect(stores(), isNot(contains('متجر بعيد')));
    expect(find.widgetWithText(Card, 'متجر بعيد'), findsNothing);
    // «يوناني» was taken for a brand.
    await tester.drag(find.byType(Scrollable).first, const Offset(0, 2000));
    await settle();
    await narrow(tester);
    expect(find.widgetWithText(FilterChip, 'يوناني'), findsOneWidget);
    await tester.tap(find.text('صحّح النوع والماركة'));
    await settle();
    if (shots) await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/price_roles.png'));
    final row = find.byKey(const ValueKey('role-يوناني'));
    await tester.tap(find.descendant(of: row, matching: find.text('نوع')));
    await settle();
    // A brand no result has: added, and offered at once.
    await tester.enterText(find.widgetWithText(TextField, 'أضف ماركة أو كلمة'), 'الربيع');
    await tester.tap(find.text('تم'));
    await settle();
    expect(find.widgetWithText(FilterChip, 'الربيع'), findsOneWidget);
    if (shots) await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/price_narrow.png'));
    expect(find.text('أي نوع تريد؟'), findsOneWidget);
    await tester.tap(find.widgetWithText(FilterChip, 'يوناني'));
    await settle();
    expect(wantOfShop(s, s.shopItem('q')!).types, ['w:يوناني']);
    expect(stores(), ['نون', 'كارفور']);
    // Both are remembered.
    final db = s.db;
    PriceMemory.instance.reset();
    await tester.runAsync(() => PriceMemory.instance.load(db));
    expect(PriceMemory.instance.blocked, contains('متجر بعيد'));
    expect(
      brandsIn(['يوناني زبادي نادك', 'يوناني زبادي المراعي'], want: const PriceWant('k', 'زبادي')),
      isNot(contains('يوناني')),
    );
    await show(tester, s, const PriceSourcesScreen());
    await tester.scrollUntilVisible(find.text('أظهره من جديد'), 200, scrollable: find.byType(Scrollable).first);
    await tester.drag(find.byType(Scrollable).first, const Offset(0, -600));
    await settle();
    if (shots) await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/price_blocked_list.png'));
    await tester.tap(find.text('أظهره من جديد'));
    await settle();
    expect(PriceMemory.instance.blocked, isEmpty);
  });

  testWidgets('results of an earlier day are shown at once, without a search', (tester) async {
    final s = (await tester.runAsync(seeded))!;
    final want = wantOfShop(s, s.shopItem('a')!);
    await tester.runAsync(
      () => PriceMemory.instance.setFound(want, const [
        PriceOffer('panda', 'بنده', 'حليب المراعي 1 لتر', 600, 'https://panda.sa/ar/p/7', image: 'https://x/y.jpg'),
      ]),
    );
    var asked = 0;
    PriceHunter.fake = (src, q) async {
      asked++;
      return const [];
    };
    await show(tester, s, PriceHuntScreen(want: want));
    expect(asked, 0);
    expect(find.textContaining('هذه نتائج'), findsOneWidget);
    expect(find.textContaining('حليب المراعي 1 لتر'), findsWidgets);
  });

  test('a shop that never answers does not hold the search up', () async {
    PriceMemory.instance.reset();
    final was = PriceRunner.pageLimit;
    PriceRunner.pageLimit = const Duration(milliseconds: 30);
    addTearDown(() => PriceRunner.pageLimit = was);
    PriceHunter.fake = (src, q) => src.id == 'lulu' ? Completer<List<PriceOffer>>().future : Future.value(const []);
    final r = PriceRunner.instance;
    final told = <String>[];
    r.onFinished = (_, body) => told.add(body);
    r.huntAll(const [PriceWant('k1', 'سكر'), PriceWant('k2', 'ملح')], PriceSource.defaults);
    await Future<void>.delayed(const Duration(milliseconds: 250));
    expect(r.busy, isFalse);
    expect(told, hasLength(1));
  });

  testWidgets('a tapped notification of the search opens the prices found', (tester) async {
    final m = tester.binding.defaultBinaryMessenger;
    for (final c in const ['home_widget', 'home_widget/updates']) {
      m.setMockMethodCallHandler(MethodChannel(c), (_) async => null);
      addTearDown(() => m.setMockMethodCallHandler(MethodChannel(c), null));
    }
    final s = (await tester.runAsync(seeded))!;
    await show(tester, s, const Shell());
    expect(find.byType(PriceBasketScreen), findsNothing);
    Reminders.tapped.value = 'prices:${s.listSpaceId}';
    for (var i = 0; i < 6; i++) {
      await tester.runAsync(() => Future<void>.delayed(const Duration(milliseconds: 20)));
      await tester.pump(const Duration(milliseconds: 100));
    }
    expect(find.byType(PriceBasketScreen), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('the basket: every product with its stores side by side', (tester) async {
    final s = (await tester.runAsync(seeded))!;
    final now = DateTime.now(), old = now.subtract(const Duration(days: 40));
    await tester.runAsync(() async {
      final m = PriceMemory.instance;
      await m.addAll(PriceMemory.shopKey('a', 'x'), [
        PriceRecord('بنده', 'المراعي حليب طازج كامل الدسم 1 لتر', 600, 'https://panda.sa/ar/p/1', now),
        PriceRecord('الدانوب', 'المراعي حليب كامل الدسم 1 لتر', 625, '', now),
        PriceRecord('التميمي', 'Almarai Fresh Milk Full Fat 1L', 500, '', old),
      ]);
      await m.addAll(PriceMemory.shopKey('b', 'y'), [
        PriceRecord('الدانوب', 'الشعلان أرز بسمتي 5 كجم', 4250, '', now),
        PriceRecord('التميمي', 'Al Shalan Basmati Rice 5kg', 4400, '', now),
      ]);
      await m.addAll(PriceMemory.shopKey('c', null), [
        PriceRecord('بنده', 'فاين مناديل وجه 10 × 150 منديل', 2150, '', now),
        PriceRecord('الدانوب', 'سمايل مناديل وجه 5 × 200 منديل', 1650, '', now),
      ]);
    });
    await show(tester, s, const PriceBasketScreen(), name: 'price_cards_top');
    expect(find.textContaining('لديه'), findsWidgets);
    await tester.drag(find.byType(ListView).first, const Offset(0, -520));
    await tester.pump(const Duration(milliseconds: 600));
    if (shots) await expectLater(find.byType(MaterialApp), matchesGoldenFile('shots/price_cards.png'));
    expect(find.byType(PriceCompareCard), findsWidgets);
    // A price of 40 days ago is still shown, after the new ones.
    expect(PriceMemory.instance.latestByStore(PriceMemory.shopKey('a', 'x')).map((r) => r.price), [600, 625, 500]);
  });

  testWidgets('two stores with the same lowest price are both marked and both named', (tester) async {
    final s = (await tester.runAsync(seeded))!;
    final now = DateTime.now();
    final key = PriceMemory.shopKey('a', 'x');
    await tester.runAsync(() async {
      for (final (store, price, days) in [('بنده', 625, 0), ('الدانوب', 625, 0), ('نون', 690, 0), ('لولو', 625, 40)]) {
        await PriceMemory.instance.add(
          key,
          PriceRecord(store, 'حليب المراعي 1 لتر', price, '', now.subtract(Duration(days: days))),
        );
      }
    });
    final mem = PriceMemory.instance;
    expect(mem.ties(key, mem.latestByStore(key)).map((r) => r.store).toSet(), {'بنده', 'الدانوب'});
    PriceHunter.fake = (src, q) async => const [];
    await show(tester, s, PriceHuntScreen(want: wantOfShop(s, s.shopItem('a')!)), name: 'price_ties');
    final c = Theme.of(tester.element(find.byType(PriceCompareCard))).colorScheme.primaryContainer;
    expect(
      find.descendant(
        of: find.byType(PriceCompareCard),
        matching: find.byWidgetPredicate((w) => w is Material && w.color == c),
      ),
      findsNWidgets(2),
    );
    expect(
      find.textContaining('بنده والدانوب').evaluate().length + find.textContaining('الدانوب وبنده').evaluate().length,
      1,
    );
  });

  testWidgets('store list', (tester) async {
    final s = (await tester.runAsync(seeded))!;
    await show(tester, s, const PriceSourcesScreen(), name: 'price_sources');
    expect(find.text('قوقل للتسوق'), findsOneWidget);
  });
}
