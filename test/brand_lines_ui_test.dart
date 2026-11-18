import 'package:flutter/material.dart';
import 'package:flutter_localizations/flutter_localizations.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:my_finance/data/db.dart';
import 'package:my_finance/data/purchases.dart';
import 'package:my_finance/state/app_state.dart';
import 'package:my_finance/ui/shop_tab.dart';
import 'package:provider/provider.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

/// Presses on the product page and the lists, the way a person would.
void main() {
  sqfliteFfiInit();
  setUpAll(() => initializeDateFormatting('ar'));

  late AppState s;

  Future<void> open(WidgetTester tester, Widget page) async {
    tester.view.physicalSize = const Size(1080, 2400);
    tester.view.devicePixelRatio = 2.75;
    addTearDown(tester.view.reset);
    await tester.runAsync(() async {
      await databaseFactoryFfi.deleteDatabase(inMemoryDatabasePath);
      final db = await AppDatabase.open(factory: databaseFactoryFfi, path: inMemoryDatabasePath);
      s = AppState(db);
      await s.load();
      await s.saveShopItem(const ShopItem(id: 'a', name: 'ماء', stdQty: 2, qty: 'كرتون'));
      await s.saveBrand(const ShopBrand(id: 'p', itemId: 'a', brand: 'نوفا', price: 1500, preferred: true));
      await s.saveBrand(const ShopBrand(id: 'q', itemId: 'a', brand: 'بيرين', price: 2000));
    });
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
    await tester.pumpAndSettle();
  }

  Future<void> tap(WidgetTester tester, Finder f) async {
    await tester.runAsync(() async {
      await tester.tap(f);
      await Future<void>.delayed(const Duration(milliseconds: 300));
    });
    await tester.pumpAndSettle();
  }

  List<String?> onList() => [for (final i in s.shoppingList) s.brandFor(i)?.brand];

  Widget lists() => Consumer<AppState>(
    builder: (_, s, _) => Scaffold(
      body: ListView(
        children: [
          const Text('الجرد'),
          for (final i in s.inventoryRows) ShopItemTile(i, key: ValueKey('inv-${i.id}'), inventory: true),
          const Text('التسوق'),
          for (final i in s.shoppingList) ShopItemTile(i, key: ValueKey('shop-${i.id}'), inventory: false),
        ],
      ),
    ),
  );

  testWidgets('product page: add both brands, take each off, switch', (tester) async {
    await open(tester, const ShopItemScreen(itemId: 'a'));
    final add = find.text('أضفها لقائمة التسوق');
    expect(add, findsNWidgets(2));
    await tap(tester, add.last); // بيرين
    expect(onList(), ['بيرين']);
    await tap(tester, find.text('أضفها لقائمة التسوق'));
    expect(onList(), ['بيرين', 'نوفا']);
    expect(find.text('إزالة'), findsNWidgets(2));
    // Tapping the other brand's card (switch) while both are on the list: one row stays.
    await tap(tester, find.text('نوفا'));
    expect(onList(), ['نوفا']);
    expect(find.text('في قائمة التسوق · إزالة'), findsOneWidget);
    await tap(tester, find.text('في قائمة التسوق · إزالة'));
    expect(onList(), isEmpty);
    // «مطلوب» switch off after both are on clears both.
    await tap(tester, find.text('أضفها لقائمة التسوق').first);
    await tap(tester, find.text('أضفها لقائمة التسوق'));
    expect(onList(), hasLength(2));
    await tap(tester, find.byType(Switch));
    expect(onList(), isEmpty);
    expect(find.text('أضفها لقائمة التسوق'), findsNWidgets(2));
  });

  testWidgets('inventory and shopping rows: each brand ticks and unticks by itself', (tester) async {
    await open(tester, lists());
    await tester.runAsync(() async {
      await s.setNeeded(s.shopItem('a')!, true);
      await s.addBrandLine(s.shopItem('a')!, 'q');
    });
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('inv-a')), findsOneWidget);
    expect(find.byKey(const ValueKey('inv-a~q')), findsOneWidget);
    expect(find.byKey(const ValueKey('shop-a~q')), findsOneWidget);
    // Cart tick on the line only.
    await tap(tester, find.descendant(of: find.byKey(const ValueKey('shop-a~q')), matching: find.byType(Checkbox)));
    expect(s.shopItem('a~q')!.inCart, isTrue);
    expect(s.shopItem('a')!.inCart, isFalse);
    // Unticking the product row in the inventory: the other brand stays, and can be unticked too.
    await tap(tester, find.descendant(of: find.byKey(const ValueKey('inv-a')), matching: find.byType(Checkbox)));
    expect(onList(), ['بيرين']);
    expect(s.shopItem('a')!.inCart, isTrue);
    await tap(tester, find.descendant(of: find.byKey(const ValueKey('inv-a')), matching: find.byType(Checkbox)));
    expect(onList(), isEmpty);
    // Tick again: main brand.
    await tap(tester, find.descendant(of: find.byKey(const ValueKey('inv-a')), matching: find.byType(Checkbox)));
    expect(onList(), ['نوفا']);
  });

  testWidgets('product page: each brand on the list has its own quantity', (tester) async {
    await open(tester, const ShopItemScreen(itemId: 'a'));
    expect(find.text('الكمية هذه المرة'), findsOneWidget);
    await tap(tester, find.text('أضفها لقائمة التسوق').first);
    await tap(tester, find.text('أضفها لقائمة التسوق'));
    expect(onList(), hasLength(2));
    expect(tester.takeException(), isNull);
    // The single quantity row gives way to one per brand card.
    expect(find.text('الكمية هذه المرة'), findsNothing);
    expect(find.text('إزالة'), findsNWidgets(2));
    final plus = find.descendant(of: find.byType(QtyStepper), matching: find.byIcon(Icons.add));
    expect(plus, findsNWidgets(2));
    await tap(tester, plus.last);
    await tap(tester, plus.last);
    final rows = s.shoppingList;
    expect({for (final r in rows) r.wantQty}.length, 2, reason: 'only one brand changed');
    expect(rows.map((r) => r.wantQty).reduce((a, b) => a + b), 2 + 2 + 2);
    // Back to one brand: the single quantity row returns.
    await tap(tester, find.text('إزالة').first);
    expect(find.text('الكمية هذه المرة'), findsOneWidget);
  });
}
