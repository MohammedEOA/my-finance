import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:my_finance/data/db.dart';
import 'package:my_finance/data/models.dart';
import 'package:my_finance/data/purchases.dart';
import 'package:my_finance/state/app_state.dart';
import 'package:my_finance/state/list_compare.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  setUpAll(() => initializeDateFormatting('ar'));

  test('two family lists: add what is missing, or ignore it for good', () async {
    await databaseFactoryFfi.deleteDatabase(inMemoryDatabasePath);
    final db = await AppDatabase.open(factory: databaseFactoryFfi, path: inMemoryDatabasePath);
    final s = AppState(db);
    await db.addSpace(const Space(id: 'f-a', name: 'بيتنا', kind: 'family'));
    await db.addSpace(const Space(id: 'f-b', name: 'بيت أهلي', kind: 'family'));
    await s.load();
    await db.saveRow('shop_items', const ShopItem(id: 'm1', name: 'حليب', section: 'طعام').toMap(), 'f-a');
    await db.saveRow('shop_items', const ShopItem(id: 'm2', name: 'خبز', section: 'طعام').toMap(), 'f-a');
    await db.saveRow(
      'shop_brands',
      const ShopBrand(id: 'b1', itemId: 'm1', brand: 'المراعي', price: 600).toMap(),
      'f-a',
    );
    await db.saveRow('shop_items', const ShopItem(id: 'n1', name: 'الحليب', section: 'طعام').toMap(), 'f-b');
    await s.load();

    var ab = s.listDiffs('f-a', 'f-b');
    // «حليب» and «الحليب» are not the same name; the folded name must match exactly.
    expect(ab.map((d) => d.item.name), containsAll(['حليب', 'خبز']));
    final bread = ab.firstWhere((d) => d.item.name == 'خبز');
    await s.mergeDiff(bread);
    expect(s.allShopItems.where((i) => i.spaceId == 'f-b' && i.name == 'خبز').single.needed, isFalse);

    final milk = s.listDiffs('f-a', 'f-b').single;
    await s.mergeDiff(milk);
    final copied = s.allShopItems.firstWhere((i) => i.spaceId == 'f-b' && i.name == 'حليب');
    expect(s.allShopBrands.where((b) => b.itemId == copied.id).single.brand, 'المراعي');
    expect(s.listDiffs('f-a', 'f-b'), isEmpty);

    // What only the second list has can be ignored, and stays hidden.
    final other = s.listDiffs('f-b', 'f-a').single;
    expect(other.item.name, 'الحليب');
    await s.ignoreDiff(other);
    expect(s.listDiffs('f-b', 'f-a'), isEmpty);
    await db.saveRow('shop_items', const ShopItem(id: 'n2', name: 'رز', section: 'طعام').toMap(), 'f-b');
    await s.load();
    expect(s.listDiffs('f-b', 'f-a').single.item.name, 'رز', reason: 'new products still show');

    // A brand that only one list has for a product both have.
    await db.saveRow('shop_brands', const ShopBrand(id: 'b2', itemId: 'm2', brand: 'لوزين').toMap(), 'f-a');
    await s.load();
    final brand = s.listDiffs('f-a', 'f-b').single;
    expect(brand.brand!.brand, 'لوزين');
    await s.mergeDiff(brand);
    expect(s.listDiffs('f-a', 'f-b'), isEmpty);
  });
}
