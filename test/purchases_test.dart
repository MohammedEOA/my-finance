import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:excel/excel.dart' hide Border;
import 'package:intl/date_symbol_data_local.dart';
import 'package:my_finance/data/db.dart';
import 'package:my_finance/data/models.dart';
import 'package:my_finance/data/purchases.dart';
import 'package:my_finance/services/purchases_excel.dart';
import 'package:my_finance/state/app_state.dart';
import 'package:my_finance/state/forecast.dart';
import 'package:my_finance/state/insights.dart';
import 'package:my_finance/state/requests.dart';
import 'package:my_finance/ui/purchases_common.dart' show barcodeChecksumOk, BarcodeConfirm;
import 'package:my_finance/util/format.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  setUpAll(() => initializeDateFormatting('ar'));

  late AppState s;
  late AppDatabase db;
  setUp(() async {
    await databaseFactoryFfi.deleteDatabase(inMemoryDatabasePath);
    db = await AppDatabase.open(factory: databaseFactoryFfi, path: inMemoryDatabasePath);
    s = AppState(db);
    await s.load();
  });

  // Made-up lists in the shape of the old import file (his own lists stay off the repository).
  Map<String, dynamic> seed() => {
    'shop': [
      for (final sec in ['طعام', 'منظفات', 'عناية', 'أدوات'])
        for (final sub in ['أ', 'ب'])
          for (var i = 1; i <= 3; i++)
            {
              'section': sec,
              'subsection': '$sec $sub',
              'name': '$sec $sub $i',
              'needed': sec == 'طعام' && sub == 'أ' || i == 1 && sub == 'ب' && sec == 'أدوات',
            },
    ],
    'wish': [
      for (final cat in ['غرفة', 'مطبخ', 'مكتب'])
        for (var i = 1; i <= 3; i++) {'category': cat, 'name': '$cat $i', 'price': 100.0 * i, 'bought': i == 3},
    ],
    'car': [
      {'name': 'زيت', 'price': 150.0, 'interval_km': 10000},
      {'name': 'فلتر زيت', 'price': 20.0, 'interval_km': 10000},
      {'name': 'فلتر هواء', 'price': 50.0, 'interval_km': 20000},
    ],
  };

  test('import loads the three lists once', () async {
    expect(await s.importPurchases(seed()), 24 + 9 + 3);
    expect(s.shopItems, hasLength(24));
    expect(s.shoppingList, hasLength(4));
    expect(s.wishlist, hasLength(9));
    expect(s.carParts, hasLength(3));
    expect(s.wishRemaining, greaterThan(0));
    expect(await s.importPurchases(seed()), 0);
    expect(await db.dirtyCount(), greaterThan(35));
  });

  test('shopping trip records one expense and empties the cart', () async {
    await s.saveShopItem(const ShopItem(id: 'a', name: 'حليب', section: 'طعام', needed: true));
    await s.saveShopItem(const ShopItem(id: 'b', name: 'خبز', section: 'طعام', needed: true));
    await s.saveBrand(const ShopBrand(id: 'x', itemId: 'a', brand: 'المراعي', price: 1150, preferred: true));
    expect(s.estimateOf(s.shoppingList), 1150);
    await s.setInCart(s.shopItem('a')!, true);
    final before = s.txns.length;
    final n = await s.finishShopping(
      amount: 4300,
      accountId: s.accounts.first.id,
      categoryId: s.groceryCategoryId,
      date: DateTime.now(),
    );
    expect(n, 1);
    expect(s.txns.length, before + 1);
    expect(s.txns.first.amount, 4300);
    expect(s.shoppingList.map((i) => i.id), ['b']);
    expect(s.shopItem('a')!.inCart, isFalse);
  });

  test('price change keeps the previous price; up to three preferred brands per item', () async {
    await s.saveShopItem(const ShopItem(id: 'a', name: 'رز'));
    await s.saveBrand(const ShopBrand(id: 'x', itemId: 'a', brand: 'أبو كاس', price: 5000, preferred: true));
    await s.saveBrand(const ShopBrand(id: 'x', itemId: 'a', brand: 'أبو كاس', price: 5500, preferred: true));
    final b = s.brandsOf('a').first;
    expect(b.price, 5500);
    expect(b.prevPrice, 5000);
    await s.saveBrand(const ShopBrand(id: 'y', itemId: 'a', brand: 'الشعلان', price: 4000, preferred: true, rating: 4));
    await s.saveBrand(const ShopBrand(id: 'z', itemId: 'a', brand: 'الوليمة', price: 4500, preferred: true, rating: 2));
    expect(s.brandsOf('a').where((b) => b.preferred).map((b) => b.id), ['y', 'z', 'x']);
    expect(s.preferredCount('a'), 3);
    // A fourth favourite keeps itself and the best rated two.
    await s.saveBrand(const ShopBrand(id: 'w', itemId: 'a', brand: 'المهيدب', price: 4200, preferred: true, rating: 3));
    expect(s.brandsOf('a').where((b) => b.preferred).map((b) => b.id).toSet(), {'y', 'w', 'z'});
    await s.deleteShopItem('a');
    expect(s.shopBrands, isEmpty);
  });

  test('wish bought with and without an expense', () async {
    const w = WishItem(id: 'w', category: 'البيت', name: 'ستائر', price: 30000);
    await s.saveWish(w);
    await s.markWishBought(s.wishlist.first, amount: 28000, accountId: s.accounts.first.id);
    expect(s.wishlist.first.bought, isTrue);
    expect(s.txns.any((t) => t.id == 'wish-w' && t.amount == 28000), isTrue);
    expect(s.wishRemaining, 0);
    await s.unmarkWishBought(s.wishlist.first);
    expect(s.txns.any((t) => t.id == 'wish-w'), isFalse);
    expect(s.wishRemaining, 30000);
  });

  test('car maintenance status follows the odometer', () async {
    await s.saveCarPart(const CarPart(id: 'oil', name: 'زيت مكينة', intervalKm: 10000, price: 20000));
    await s.saveCarPart(const CarPart(id: 'air', name: 'فلتر هواء', intervalKm: 20000));
    expect(s.statusOf(s.carPart('oil')!).state, PartState.unknown);
    await s.recordService(
      parts: [s.carPart('oil')!, s.carPart('air')!],
      km: 50000,
      date: DateTime.now(),
      cost: 25000,
      accountId: s.accounts.first.id,
    );
    expect(s.txns.where((t) => t.id.startsWith('car-')), hasLength(1));
    expect(s.categories.any((c) => c.name == 'صيانة السيارة'), isTrue);
    expect(s.statusOf(s.carPart('oil')!).state, PartState.ok);
    await s.addKmReading(59200, DateTime.now());
    expect(s.currentKm, 59200);
    final oil = s.statusOf(s.carPart('oil')!);
    expect(oil.state, PartState.near);
    expect(oil.kmLeft, 800);
    await s.addKmReading(60500, DateTime.now());
    expect(s.statusOf(s.carPart('oil')!).state, PartState.due);
    expect(s.carAlerts.first.part.id, 'oil');
    expect(s.statusOf(s.carPart('air')!).state, PartState.ok);
    // Deleting one of the two service lines keeps the shared expense; deleting both removes it.
    final logs = s.carLogs.where((l) => l.kind == CarLogKind.service).toList();
    await s.deleteCarLog(logs[0]);
    expect(s.txns.where((t) => t.id.startsWith('car-')), hasLength(1));
    await s.deleteCarLog(s.carLogs.firstWhere((l) => l.kind == CarLogKind.service));
    expect(s.txns.where((t) => t.id.startsWith('car-')), isEmpty);
  });

  test('one service for several parts: an amount each, one expense, usual cost updated', () async {
    await s.saveCarPart(const CarPart(id: 'oil', name: 'زيت مكينة', intervalKm: 10000, price: 20000));
    await s.saveCarPart(const CarPart(id: 'air', name: 'فلتر هواء', intervalKm: 20000, price: 5000));
    await s.recordService(
      parts: [s.carPart('oil')!, s.carPart('air')!],
      km: 50000,
      date: DateTime.now(),
      costs: {'oil': 22000, 'air': 5000},
      setUsual: true,
      accountId: s.accounts.first.id,
    );
    final t = s.txns.singleWhere((t) => t.id.startsWith('car-'));
    expect(t.amount, 27000);
    expect(t.note, contains('زيت مكينة 220'));
    final logs = s.carLogs.where((l) => l.kind == CarLogKind.service).toList();
    expect({for (final l in logs) l.partId: l.cost}, {'oil': 22000, 'air': 5000});
    expect((s.carPart('oil')!.price, s.carPart('air')!.price), (22000, 5000));
  });

  test('purchases rows survive a backup round trip', () async {
    await s.importPurchases(seed());
    final dump = jsonDecode(jsonEncode(await db.dumpAll())) as Map<String, dynamic>;
    await db.resetAll();
    await s.load();
    expect(s.shopItems, isEmpty);
    await db.restoreDump(dump);
    await s.load();
    expect(s.shopItems, hasLength(24));
    expect(s.carParts, hasLength(3));
  });

  test('sections and products keep a custom order; rename and delete a section', () async {
    await s.importPurchases(seed());
    final secs = s.shopSections;
    expect(secs.length, greaterThan(3));
    final reordered = [secs.last, ...secs.take(secs.length - 1)];
    await s.reorderSections(reordered);
    expect(s.shopSections, reordered);
    final first = s.shopSections.first;
    // Products are ordered inside their subsection.
    final sub = s.subsectionsOf(first).first;
    bool inSub(ShopItem i) => i.section == first && i.subsection == sub;
    final ids = [for (final i in s.shopItems.where(inSub)) i.id].reversed.toList();
    await s.reorderItems(ids);
    expect([for (final i in s.shopItems.where(inSub)) i.id], ids);
    await s.saveShopItem(ShopItem(id: 'n', name: 'جديد', section: first));
    expect(s.shopItems.where((i) => i.section == first && i.subsection.isEmpty).last.id, 'n');
    expect(s.shopSections, reordered);
    await s.renameSection(first, 'قسم جديد');
    expect(s.shopSections.first, 'قسم جديد');
    final n = s.shopItems.length;
    final count = s.shopItems.where((i) => i.section == 'قسم جديد').length;
    await s.deleteSection('قسم جديد');
    expect(s.shopItems.length, n - count);
  });

  test('lists are shared in the family space; requests from others notify once', () async {
    await s.saveShopItem(const ShopItem(id: 'old', name: 'قديم', section: 'طعام'));
    await db.addSpace(const Space(id: 'f-1', name: 'العائلة', kind: 'family'));
    await db.seedNewSpace('f-1');
    await s.load();
    expect(s.listSpaceId, 'f-1');
    expect(s.currentSpace.kind, 'personal');
    expect(s.listsToMove, 1);
    expect(s.shopItems, isEmpty);
    await s.moveListsToShared();
    expect(s.listsToMove, 0);
    expect(s.shopItems.single.spaceId, 'f-1');

    final alerts = <String>[];
    s.onAlert = (t, b, [_]) => alerts.add('$t|$b');
    s.whoAmI = () => 'mohamed';
    // A family member's requests arriving from the cloud: nothing while she is still adding.
    await db.saveRow(
      'shop_items',
      const ShopItem(id: 'w1', name: 'حليب', needed: true, requestedBy: 'wife').toMap(),
      'f-1',
    );
    await s.load();
    await db.saveRow(
      'shop_items',
      const ShopItem(id: 'w2', name: 'خبز', needed: true, requestedBy: 'wife').toMap(),
      'f-1',
    );
    await s.load();
    expect(alerts, isEmpty);
    // Once she stops, one notification for everything.
    s.requestQuiet = Duration.zero;
    await s.load();
    expect(alerts.single, contains('wife'));
    expect(alerts.single, contains('خبز'));
    await db.saveRow('shop_items', const ShopItem(id: 'w2', name: 'خبز', requestedBy: 'wife').toMap(), 'f-1');
    await s.load();
    expect(alerts.single, contains('حليب'));
    expect(s.requestsFromOthers.single.id, 'w1');
    await s.load();
    expect(alerts, hasLength(1));
    // Ticked in the cart and unticked again: the same request, no new notification.
    const milk = ShopItem(id: 'w1', name: 'حليب', needed: true, requestedBy: 'wife');
    await db.saveRow('shop_items', milk.copyWith(inCart: true).toMap(), 'f-1');
    await s.load();
    await db.saveRow('shop_items', milk.toMap(), 'f-1');
    await s.load();
    expect(alerts, hasLength(1));
    // What the space's owner (its first member) asks for is not announced.
    await db.addSpace(const Space(id: 'f-1', name: 'العائلة', kind: 'family', members: ['dad', 'mohamed', 'wife']));
    await db.saveRow(
      'shop_items',
      const ShopItem(id: 'd1', name: 'قهوة', needed: true, requestedBy: 'dad').toMap(),
      'f-1',
    );
    await s.load();
    expect(alerts, hasLength(1));
    await db.saveRow(
      'shop_items',
      const ShopItem(id: 'w3', name: 'شاي', needed: true, requestedBy: 'wife').toMap(),
      'f-1',
    );
    await s.load();
    expect(alerts, hasLength(2));
    expect(alerts.last, contains('شاي'));
    expect(alerts.last, isNot(contains('قهوة')));
    await db.saveRow('shop_items', const ShopItem(id: 'w3', name: 'شاي', requestedBy: 'wife').toMap(), 'f-1');
    await db.saveRow('shop_items', const ShopItem(id: 'd1', name: 'قهوة', requestedBy: 'dad').toMap(), 'f-1');
    await s.load();
    // My own requests are not "from others"; the expense stays in my personal space.
    await s.setNeeded(s.shopItem('old')!, true);
    expect(s.shopItem('old')!.requestedBy, 'mohamed');
    expect(s.requestsFromOthers, hasLength(1));
    await s.setInCart(s.shopItem('w1')!, true);
    await s.finishShopping(amount: 1000, accountId: s.accounts.first.id, categoryId: null, date: DateTime.now());
    expect(s.txns.first.spaceId, startsWith('personal'));
  });

  test('recurring every N days: dates, label, stored and read back; unknown frequency does not crash', () async {
    final now = DateTime.now();
    final start = DateTime(now.year, now.month, now.day).subtract(const Duration(days: 25));
    final r = Recurring(
      id: 'days',
      kind: TxnKind.expense,
      amount: 1000,
      accountId: s.accounts.first.id,
      categoryId: s.categoriesOf(TxnKind.expense).first.id,
      frequency: Frequency.days,
      everyDays: 10,
      startDate: start,
      nextDate: start,
    );
    expect(r.after(start), start.add(const Duration(days: 10)));
    expect(r.frequencyLabel, 'كل 10 أيام');
    expect(
      Recurring(
        id: 'x',
        kind: TxnKind.expense,
        amount: 1,
        accountId: '',
        frequency: Frequency.days,
        everyDays: 2,
        startDate: start,
        nextDate: start,
      ).frequencyLabel,
      'كل يومين',
    );
    final back = Recurring.fromMap(r.toMap());
    expect(back.toMap()['frequency'], 'days:10');
    expect((back.frequency, back.everyDays), (Frequency.days, 10));
    expect(Recurring.fromMap({...r.toMap(), 'frequency': 'hourly'}).frequency, Frequency.monthly);
    await s.saveRecurring(r);
    expect(s.txns.where((t) => t.id.startsWith('r-days-')), hasLength(3), reason: 'day 0, 10 and 20');
    expect(s.yearlyCost(r), 36500);
  });

  test('recurring with a set number of times stops after the last one', () async {
    final now = DateTime.now();
    final start = DateTime(now.year, now.month - 5, 1);
    final acc = s.accounts.first.id;
    final cat = s.categoriesOf(TxnKind.expense).first.id;
    var r = Recurring(
      id: 'auto',
      kind: TxnKind.expense,
      amount: 1000,
      accountId: acc,
      categoryId: cat,
      frequency: Frequency.monthly,
      startDate: start,
      nextDate: start,
    );
    r = r.copyWith(endDate: r.lastOf(start, 3));
    expect(r.timesLeft, 3);
    await s.saveRecurring(r);
    expect(s.txns.where((t) => t.id.startsWith('r-auto-')), hasLength(3));
    expect(s.recurring.single.active, isFalse);

    final today = DateTime(now.year, now.month, now.day);
    var b = Recurring(
      id: 'bill',
      kind: TxnKind.expense,
      amount: 500,
      accountId: acc,
      categoryId: cat,
      frequency: Frequency.monthly,
      startDate: today,
      nextDate: today,
      confirm: true,
    );
    b = b.copyWith(endDate: b.lastOf(today, 2));
    await s.saveRecurring(b);
    Recurring bill() => s.recurring.firstWhere((x) => x.id == 'bill');
    expect(bill().timesLeft, 2);
    await s.markBillPaid(bill());
    expect(bill().timesLeft, 1);
    expect(bill().active, isTrue);
    await s.markBillPaid(bill());
    expect(bill().active, isFalse);
    expect(s.billsDue(days: 400), isEmpty);
  });

  test('Arabic search ignores ة/ه, alef and hamza forms', () {
    expect(matchesAr('بقالة الأسبوع', 'بقاله الاسبوع'), isTrue);
    expect(matchesAr('إيجار', 'ايجار'), isTrue);
    expect(matchesAr('مستشفى', 'مستشفي'), isTrue);
    expect(matchesAr('مسؤول', 'مسوول'), isTrue);
    expect(matchesAr('رسوم', 'فاتورة'), isFalse);
  });

  test('running debt with a weekly pay day is due on that day and counts in the month outlook', () async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final acc = s.accounts.first.id;
    await s.saveDebt(
      Debt(
        id: 'fr',
        direction: DebtDirection.iOwe,
        person: 'عمل حر',
        amount: 30000,
        mode: DebtMode.lump,
        startDate: today,
        payWeekday: today.weekday,
      ),
      const [],
      accountId: acc,
    );
    final d = s.debt('fr')!;
    expect(s.nextDue(d)!.$1, today);
    expect(s.nextDue(d)!.$2, 30000);
    expect(s.monthOutlook().debtsOut, 30000);
    await s.addPayment(d, 10000, acc, today, '');
    final pay = s.paymentsOf(d).single;
    expect(s.remainingOf(d), 20000);
    // Editing the payment amount.
    await s.saveTxn(Txn(id: pay.id, kind: pay.kind, amount: 12000, accountId: acc, date: pay.date, debtId: d.id));
    expect(s.remainingOf(s.debt('fr')!), 18000);
    expect(s.monthOutlook().debtsOut, 18000);
  });

  test('wishlist categories and items keep a custom order', () async {
    await s.importPurchases(seed());
    final cats = s.wishCategories;
    final re = [...cats.reversed];
    await s.reorderWishCategories(re);
    expect(s.wishCategories, re);
    final first = re.first;
    final ids = [for (final w in s.wishlist.where((w) => w.category == first)) w.id].reversed.toList();
    await s.reorderWishes(ids);
    expect([for (final w in s.wishlist.where((w) => w.category == first)) w.id], ids);
    final w = s.wishlist.firstWhere((x) => x.id == ids.first);
    await s.saveWish(WishItem(id: w.id, category: w.category, name: 'معدّل', price: w.price));
    expect(s.wishlist.where((x) => x.category == first).first.name, 'معدّل');
    expect(s.wishCategories, re);
  });

  test('one payment to a person is spread over their debts, earliest first', () async {
    final now = DateTime.now();
    final today = DateTime(now.year, now.month, now.day);
    final acc = s.accounts.first.id;
    Debt mk(String id, int amount, int startOffset) => Debt(
      id: id,
      direction: DebtDirection.iOwe,
      person: 'خالد',
      amount: amount,
      mode: DebtMode.lump,
      startDate: today.add(Duration(days: startOffset)),
      dueDate: today.add(Duration(days: startOffset)),
    );
    await s.saveDebt(mk('d1', 10000, 30), const [], accountId: acc);
    await s.saveDebt(mk('d2', 5000, 5), const [], accountId: acc);
    expect(s.debtsWith('خالد', DebtDirection.iOwe), hasLength(2));
    final left = await s.payPerson('خالد', DebtDirection.iOwe, 8000, acc, today, '');
    expect(left, 0);
    expect(s.remainingOf(s.debt('d2')!), 0);
    expect(s.remainingOf(s.debt('d1')!), 7000);
  });

  test('quantity and brand for this time only; usual ones stay', () async {
    await s.saveShopItem(const ShopItem(id: 'a', name: 'ماء', section: 'مشروبات', stdQty: 2, qty: 'كرتون'));
    await s.saveBrand(const ShopBrand(id: 'p', itemId: 'a', brand: 'نوفا', price: 1500, preferred: true));
    await s.saveBrand(const ShopBrand(id: 'q', itemId: 'a', brand: 'بيرين', price: 2000));
    expect(s.shopItem('a')!.wantQty, 2);
    await s.setWantQty(s.shopItem('a')!, 3);
    await s.pickBrand(s.shopItem('a')!, 'q');
    final i = s.shopItem('a')!;
    expect(i.needed, isTrue);
    expect(i.wantQty, 3);
    expect(s.brandFor(i)!.id, 'q');
    expect(s.estimateOf(s.shoppingList), 6000);
    expect(s.shoppingListText(), contains('3 كرتون'));
    await s.setInCart(i, true);
    await s.finishShopping(amount: 6000, accountId: s.accounts.first.id, categoryId: null, date: DateTime.now());
    final after = s.shopItem('a')!;
    expect(after.wantQty, 2);
    expect(s.brandFor(after)!.id, 'p');
  });

  test('a second brand can go on the list as its own line', () async {
    await s.saveShopItem(const ShopItem(id: 'a', name: 'ماء', stdQty: 2, qty: 'كرتون'));
    await s.saveBrand(const ShopBrand(id: 'p', itemId: 'a', brand: 'نوفا', price: 1500, preferred: true));
    await s.saveBrand(const ShopBrand(id: 'q', itemId: 'a', brand: 'بيرين', price: 2000));
    await s.setNeeded(s.shopItem('a')!, true);
    await s.addBrandLine(s.shopItem('a')!, 'q');
    expect(s.shopItems.map((i) => i.id), ['a']);
    expect(s.shoppingList.map((i) => i.id), ['a', 'a~q']);
    expect(s.shoppingList.map((i) => s.brandFor(i)!.id), ['p', 'q']);
    await s.setWantQty(s.shopItem('a~q')!, 1);
    expect(s.estimateOf(s.shoppingList), 2 * 1500 + 2000);
    // Ticking one line leaves the other.
    await s.setInCart(s.shopItem('a~q')!, true);
    await s.finishShopping(amount: 0, accountId: '', categoryId: null, date: DateTime(2026, 11, 18));
    expect(s.shoppingList.map((i) => i.id), ['a']);
    final h = s.shopHistory.single;
    expect(h.itemId, 'a');
    expect(h.brand, 'بيرين');
    expect(h.qty, 1);
  });

  group('two brands at once: every press', () {
    Future<void> setup() async {
      await s.saveShopItem(const ShopItem(id: 'a', name: 'ماء', stdQty: 2, qty: 'كرتون'));
      await s.saveBrand(const ShopBrand(id: 'p', itemId: 'a', brand: 'نوفا', price: 1500, preferred: true));
      await s.saveBrand(const ShopBrand(id: 'q', itemId: 'a', brand: 'بيرين', price: 2000));
      await s.saveBrand(const ShopBrand(id: 'r', itemId: 'a', brand: 'أكوافينا', price: 1800));
    }

    List<String?> brands() => [for (final i in s.shoppingList) s.brandFor(i)?.id];

    test('add on the product page: first press puts it on, second adds a line', () async {
      await setup();
      await s.toggleBrandOnList(s.shopItem('a')!, 'q');
      expect(brands(), ['q']);
      await s.toggleBrandOnList(s.shopItem('a')!, 'p');
      expect(brands(), ['q', 'p']);
      expect(s.inventoryRows.map((i) => i.id), ['a', 'a~p']);
      // Pressing again on a brand on the list takes it off.
      await s.toggleBrandOnList(s.shopItem('a')!, 'p');
      expect(brands(), ['q']);
      await s.toggleBrandOnList(s.shopItem('a')!, 'q');
      expect(s.shoppingList, isEmpty);
      expect(s.inventoryRows.map((i) => i.id), ['a']);
    });

    test('the same brand twice never makes two rows', () async {
      await setup();
      await s.setNeeded(s.shopItem('a')!, true); // main brand p
      await s.addBrandLine(s.shopItem('a')!, 'p');
      await s.addBrandLine(s.shopItem('a')!, 'q');
      await s.addBrandLine(s.shopItem('a')!, 'q');
      expect(brands(), ['p', 'q']);
    });

    test('unticking the product row in the inventory keeps the other brand, and it can be unticked', () async {
      await setup();
      await s.setNeeded(s.shopItem('a')!, true);
      await s.addBrandLine(s.shopItem('a')!, 'q');
      await s.setWantQty(s.shopItem('a~q')!, 5);
      await s.removeListRow(s.shopItem('a')!);
      expect(s.shoppingList.map((i) => i.id), ['a']);
      expect(brands(), ['q']);
      expect(s.shopItem('a')!.wantQty, 5);
      expect(s.inventoryRows.map((i) => i.id), ['a']);
      await s.removeListRow(s.shopItem('a')!);
      expect(s.shoppingList, isEmpty);
    });

    test('unticking a brand line removes only it', () async {
      await setup();
      await s.setNeeded(s.shopItem('a')!, true);
      await s.addBrandLine(s.shopItem('a')!, 'q');
      await s.removeListRow(s.shopItem('a~q')!);
      expect(brands(), ['p']);
    });

    test('«مطلوب» off on the product page clears every brand', () async {
      await setup();
      await s.setNeeded(s.shopItem('a')!, true);
      await s.addBrandLine(s.shopItem('a')!, 'q');
      await s.addBrandLine(s.shopItem('a')!, 'r');
      await s.setNeeded(s.shopItem('a')!, false);
      expect(s.shoppingList, isEmpty);
      expect(s.inventoryRows.map((i) => i.id), ['a']);
      await s.setNeeded(s.shopItem('a')!, true);
      expect(brands(), ['p']);
    });

    test('switching the product row to a brand already on the list merges them', () async {
      await setup();
      await s.setNeeded(s.shopItem('a')!, true);
      await s.addBrandLine(s.shopItem('a')!, 'q');
      await s.pickBrand(s.shopItem('a')!, 'q');
      expect(brands(), ['q']);
      expect(s.shoppingList, hasLength(1));
    });

    test('switching a line to a brand already on the list merges them', () async {
      await setup();
      await s.setNeeded(s.shopItem('a')!, true);
      await s.addBrandLine(s.shopItem('a')!, 'q');
      await s.pickBrand(s.shopItem('a~q')!, 'p');
      expect(brands(), ['p']);
      // Switching a line to a free brand just changes it.
      await s.addBrandLine(s.shopItem('a')!, 'q');
      await s.pickBrand(s.shopItem('a~q')!, 'r');
      expect(brands(), ['p', 'r']);
    });

    test('switching to a free brand keeps both rows', () async {
      await setup();
      await s.setNeeded(s.shopItem('a')!, true);
      await s.addBrandLine(s.shopItem('a')!, 'q');
      await s.pickBrand(s.shopItem('a')!, 'r');
      expect(brands(), ['r', 'q']);
    });

    test('picking a brand of a product not on the list puts it on in that brand', () async {
      await setup();
      await s.pickBrand(s.shopItem('a')!, 'q');
      expect(brands(), ['q']);
    });

    test('buying one brand leaves the other on the list', () async {
      await setup();
      await s.setNeeded(s.shopItem('a')!, true);
      await s.addBrandLine(s.shopItem('a')!, 'q');
      await s.setWantQty(s.shopItem('a~q')!, 3);
      await s.setInCart(s.shopItem('a')!, true);
      await s.finishShopping(amount: 0, accountId: '', categoryId: null, date: DateTime(2026, 11, 18));
      expect(s.shoppingList.map((i) => i.id), ['a']);
      expect(brands(), ['q']);
      expect(s.shopItem('a')!.wantQty, 3);
      expect(s.shopItem('a')!.inCart, isFalse);
      expect(s.shopHistory.single.brand, 'نوفا');
    });

    test('buying both empties the list and records both', () async {
      await setup();
      await s.setNeeded(s.shopItem('a')!, true);
      await s.addBrandLine(s.shopItem('a')!, 'q');
      await s.setInCart(s.shopItem('a')!, true);
      await s.setInCart(s.shopItem('a~q')!, true);
      await s.finishShopping(amount: 0, accountId: '', categoryId: null, date: DateTime(2026, 11, 18));
      expect(s.shoppingList, isEmpty);
      expect(s.shopHistory.map((h) => h.brand).toSet(), {'نوفا', 'بيرين'});
    });

    test('a deleted brand takes its line with it; a deleted product takes all', () async {
      await setup();
      await s.setNeeded(s.shopItem('a')!, true);
      await s.addBrandLine(s.shopItem('a')!, 'q');
      await s.addBrandLine(s.shopItem('a')!, 'r');
      await s.deleteBrand('q');
      expect(brands(), ['p', 'r']);
      await s.deleteShopItem('a');
      expect(s.shoppingList, isEmpty);
      expect(s.inventoryRows, isEmpty);
    });

    test('three brands: taking off the product row keeps the other two apart', () async {
      await setup();
      await s.setNeeded(s.shopItem('a')!, true);
      await s.addBrandLine(s.shopItem('a')!, 'q');
      await s.addBrandLine(s.shopItem('a')!, 'r');
      await s.removeListRow(s.shopItem('a')!);
      expect(brands().toSet(), {'q', 'r'});
      expect(s.shoppingList, hasLength(2));
      await s.toggleBrandOnList(s.shopItem('a')!, 'p');
      expect(brands().toSet(), {'p', 'q', 'r'});
    });
  });

  test('could not buy it: off the list, and the one who asked is told once', () async {
    final alerts = <String>[];
    s.onAlert = (title, body, [payload]) => alerts.add('$title|$body|$payload');
    s.whoAmI = () => 'mohamed';
    await s.saveShopItem(const ShopItem(id: 'a', name: 'حليب', needed: true, requestedBy: 'sara'));
    await s.saveBrand(const ShopBrand(id: 'p', itemId: 'a', brand: 'المراعي', preferred: true));
    await s.saveBrand(const ShopBrand(id: 'q', itemId: 'a', brand: 'نادك'));
    await s.addBrandLine(s.shopItem('a')!, 'q');
    await s.cancelWithApology(s.shopItem('a')!, 'غير متوفر في السوق');
    expect(s.shoppingList, isEmpty);
    final c = s.cancelOf(s.shopItem('a')!)!;
    expect(c.requester, 'sara');
    expect(c.by, 'mohamed');
    expect(c.reason, 'غير متوفر في السوق');
    expect(s.allRequests, isEmpty);
    await s.notifyCancels();
    expect(alerts, isEmpty); // not for me
    // On Sara's phone: one notification, then never again.
    s.whoAmI = () => 'sara';
    await s.notifyCancels();
    await s.notifyCancels();
    expect(alerts, hasLength(1));
    expect(alerts.single, contains('لم يُشترَ «حليب»'));
    expect(alerts.single, contains('غير متوفر في السوق'));
    // Asked for again: the note goes and it is a plain request.
    await s.setNeeded(s.shopItem('a')!, true);
    expect(s.cancelOf(s.shopItem('a')!), isNull);
    expect(s.shopItem('a')!.requestedBy, 'sara');
  });

  test('with instant notices on, the app logs family notices without showing them twice', () async {
    final alerts = <String>[];
    s.onAlert = (title, body, [payload]) => alerts.add(title);
    s.whoAmI = () => 'mohamed';
    await s.saveShopItem(const ShopItem(id: 'a', name: 'خبز', needed: true, requestedBy: 'sara'));
    await s.cancelWithApology(s.shopItem('a')!, 'نفد من المتجر');
    s.whoAmI = () => 'sara';
    s.pushActive = true;
    await s.notifyCancels();
    expect(alerts, isEmpty);
    final log = (await s.notifHistory()).past;
    expect(log.first.title, contains('لم يُشترَ «خبز»'));
    // Without push (not set up, or the server refused the phone): shown as before.
    s.pushActive = false;
    await s.saveShopItem(s.shopItem('a')!.copyWith(needed: true, requestedBy: 'mohamed'));
    await s.cancelWithApology(s.shopItem('a')!, '');
    s.whoAmI = () => 'mohamed';
    await s.notifyCancels();
    expect(alerts, hasLength(1));
  });

  test('subsections belong to their section and keep their order', () async {
    await s.saveShopItem(const ShopItem(id: '1', name: 'حليب', section: 'طعام', subsection: 'ألبان'));
    await s.saveShopItem(const ShopItem(id: '2', name: 'تفاح', section: 'طعام', subsection: 'فواكه'));
    await s.saveShopItem(const ShopItem(id: '3', name: 'صابون', section: 'منظفات', subsection: 'غسيل'));
    expect(s.subsectionsOf('طعام'), ['ألبان', 'فواكه']);
    await s.reorderSubsections('طعام', ['فواكه', 'ألبان']);
    expect(s.subsectionsOf('طعام'), ['فواكه', 'ألبان']);
    expect([for (final i in s.shopItems.where((x) => x.section == 'طعام')) i.id], ['2', '1']);
    await s.renameSubsection('طعام', 'فواكه', 'خضار وفواكه');
    expect(s.subsectionsOf('طعام'), ['خضار وفواكه', 'ألبان']);
  });

  test('categories keep a custom order', () async {
    final ids = [for (final c in s.categoriesOf(TxnKind.expense)) c.id].reversed.toList();
    await s.reorderCategories(ids);
    expect([for (final c in s.categoriesOf(TxnKind.expense)) c.id], ids);
  });

  test('each family space has its own shopping list; finished trips go to the history', () async {
    await db.addSpace(const Space(id: 'f-1', name: 'العائلة', kind: 'family'));
    await db.addSpace(const Space(id: 'f-2', name: 'أحمد', kind: 'family'));
    await s.load();
    expect(s.listSpaceId, 'f-1');
    await s.saveShopItem(const ShopItem(id: 'a', name: 'حليب', needed: true, stdQty: 2, qty: 'علبة'));
    await s.saveBrand(const ShopBrand(id: 'b', itemId: 'a', brand: 'المراعي', price: 700, preferred: true));
    await s.selectListSpace('f-2');
    expect(s.shopItems, isEmpty);
    await s.saveShopItem(const ShopItem(id: 'x', name: 'خبز'));
    await s.selectListSpace('f-1');
    expect(s.shopItems.map((i) => i.id), ['a']);
    await s.load();
    expect(s.listSpaceId, 'f-1');
    await s.setInCart(s.shopItem('a')!, true);
    await s.finishShopping(amount: 0, accountId: '', categoryId: null, date: DateTime(2026, 11, 13));
    final h = s.shopHistory.single;
    expect(h.name, 'حليب');
    expect(h.brand, 'المراعي');
    expect(h.qty, 2);
    expect(h.unit, 'علبة');
    expect(h.price, 700);
    expect(h.spaceId, 'f-1');
  });

  test('shopping mode is remembered; a new phone is asked once', () async {
    expect(s.modeChosen, isFalse); // a fresh install with no money data
    await s.setSimpleMode(true);
    await s.load();
    expect(s.simpleMode, isTrue);
    expect(s.modeChosen, isTrue);
    await s.setPeople({'ahmad': 'أحمد', 'sara': ''});
    expect(s.nameOf('ahmad'), 'أحمد');
    expect(s.nameOf('sara'), 'sara');
    await s.load();
    expect(s.nameOf('ahmad'), 'أحمد');
  });

  test('balance adjustment is a visible transaction; opening balance stays', () async {
    final acc = s.accounts.first;
    expect(s.accountUsed(acc.id), isFalse);
    await s.saveTxn(Txn(id: 't', kind: TxnKind.expense, amount: 5000, accountId: acc.id, date: DateTime.now()));
    expect(s.accountUsed(acc.id), isTrue);
    final before = s.balanceOf(acc.id);
    expect(await s.adjustBalance(acc.id, before + 2500, DateTime.now()), isTrue);
    expect(s.balanceOf(acc.id), before + 2500);
    final adj = s.txns.firstWhere((t) => t.note.startsWith('تسوية'));
    expect(adj.kind, TxnKind.income);
    expect(s.account(acc.id)!.openingBalance, acc.openingBalance);
    expect(await s.adjustBalance(acc.id, before + 2500, DateTime.now()), isFalse);
    await s.adjustBalance(acc.id, -1000, DateTime.now());
    expect(s.balanceOf(acc.id), -1000);
  });

  test('monthly plan for debts without a schedule feeds the month outlook', () async {
    final now = DateTime.now();
    final acc = s.accounts.first.id;
    await s.saveDebt(
      Debt(
        id: 'p1',
        direction: DebtDirection.iOwe,
        person: 'سعد',
        amount: 100000,
        mode: DebtMode.lump,
        startDate: DateTime(now.year, now.month, 1),
      ),
      const [],
    );
    expect(s.monthOutlook().debtsOut, 0);
    final thisMonth = FinanceQueries.monthKey(now);
    await s.setDebtPlan(s.debt('p1')!, thisMonth, 30000);
    expect(s.debt('p1')!.plan[thisMonth], 30000);
    expect(s.monthOutlook().debtsOut, 30000);
    await s.addPayment(s.debt('p1')!, 10000, acc, now, '');
    expect(s.monthOutlook().debtsOut, 20000);
    await s.fillDebtPlan(s.debt('p1')!, DateTime(now.year, now.month), 30000);
    final d = s.debt('p1')!;
    // 90,000 left: 20,000 still planned this month, then 30,000 + 30,000 + 10,000.
    expect(d.plan[FinanceQueries.monthKey(DateTime(now.year, now.month + 1))], 30000);
    expect(d.plan[FinanceQueries.monthKey(DateTime(now.year, now.month + 3))], 10000);
    expect(d.plan.containsKey(FinanceQueries.monthKey(DateTime(now.year, now.month + 4))), isFalse);
    expect(s.leftAfterPlan(d), 0);
    // Editing the debt keeps its plan.
    await s.saveDebt(
      Debt(
        id: 'p1',
        direction: DebtDirection.iOwe,
        person: 'سعد',
        amount: 100000,
        mode: DebtMode.lump,
        startDate: DateTime(now.year, now.month, 1),
        note: 'معدّل',
      ),
      const [],
    );
    expect(s.debt('p1')!.plan, d.plan);
    // Zero is a real choice: nothing this month, not "no plan".
    final next = FinanceQueries.monthKey(DateTime(now.year, now.month + 1));
    await s.setDebtPlan(s.debt('p1')!, next, 0);
    expect(s.debt('p1')!.plan[next], 0);
    // An amount set by hand in the budget gives way to a change in the plan.
    final nextMonth = DateTime(now.year, now.month + 1);
    await s.setDebtPlan(s.debt('p1')!, next, 10000);
    await s.setPlanFixed('d:p1', 5000, month: nextMonth);
    expect(s.planFor(nextMonth).debtsOut.where((x) => x.key == 'd:p1').single.expected, 5000);
    await s.setDebtPlan(s.debt('p1')!, next, 25000);
    expect(s.planFixed('d:p1', nextMonth), isNull);
    expect(s.planFor(nextMonth).debtsOut.where((x) => x.key == 'd:p1').single.expected, 25000);
  });

  test('products and wishlist go out to Excel and come back with edits and order', () async {
    await s.saveShopItem(const ShopItem(id: 'a', name: 'حليب', section: 'طعام', stdQty: 2, qty: 'علبة'));
    await s.saveShopItem(const ShopItem(id: 'b', name: 'خبز', section: 'طعام'));
    await s.saveBrand(const ShopBrand(id: 'x', itemId: 'a', brand: 'المراعي', price: 700, preferred: true));
    await s.saveWish(const WishItem(id: 'w', category: 'البيت', name: 'كنبة', price: 150000));
    final ex = PurchasesExcel(s);
    final bytes = ex.build(shop: true, wish: true);
    // Edit the file like a person would: reorder, rename, add a row and change a price.
    final x = Excel.decodeBytes(bytes);
    final sh = x[PurchasesExcel.shopSheet];
    final rows = sh.rows.map((r) => r.map((c) => c?.value).toList()).toList();
    final edited = Excel.createExcel();
    final shop = edited[PurchasesExcel.shopSheet];
    shop.appendRow(rows[0]);
    shop.appendRow(rows[2]); // خبز first now
    shop.appendRow([...rows[1].take(3), TextCellValue('حليب طازج'), ...rows[1].skip(4)]);
    shop.appendRow([TextCellValue(''), TextCellValue('منظفات'), null, TextCellValue('صابون'), null, IntCellValue(3)]);
    final br = edited[PurchasesExcel.brandSheet];
    final brows = x[PurchasesExcel.brandSheet].rows.map((r) => r.map((c) => c?.value).toList()).toList();
    br.appendRow(brows[0]);
    br.appendRow([...brows[1].take(6), DoubleCellValue(8.5), ...brows[1].skip(7)]);
    final msg = await ex.importBytes(edited.encode()!);
    expect(msg, contains('1 جديد'));
    expect(s.shopItems.map((i) => i.name).toList(), ['خبز', 'حليب طازج', 'صابون']);
    expect(s.shopItem('a')!.stdQty, 2);
    expect(s.shopItems.last.stdQty, 3);
    final b = s.brandsOf('a').single;
    expect(b.price, 850);
    expect(b.prevPrice, 700);
    expect(b.preferred, isTrue);
    expect(s.wishlist.single.name, 'كنبة'); // no wishlist sheet in the edited file: untouched
  });

  test('barcodes: check digit and repeated reads', () {
    expect(barcodeChecksumOk('8908001158336'), isTrue);
    expect(barcodeChecksumOk('8908001158335'), isFalse);
    final c = BarcodeConfirm();
    expect(c.feed('8908001158336'), isNull);
    expect(c.feed('8908001158336'), '8908001158336');
    expect(c.feed('8908001158335'), isNull); // wrong check digit never passes
    expect(c.feed('8908001158335'), isNull);
  });

  test('a debt with a due date appears in its month of the plan by itself', () async {
    final now = DateTime.now();
    final due = DateTime(now.year, now.month + 2, 10);
    await s.saveDebt(
      Debt(
        id: 'dd',
        direction: DebtDirection.iOwe,
        person: 'بنك',
        amount: 50000,
        mode: DebtMode.lump,
        startDate: DateTime(now.year, now.month, 1),
        dueDate: due,
      ),
      const [],
    );
    final d = s.debt('dd')!;
    expect(s.plannedLeft(d, DateTime(due.year, due.month)), 50000);
    expect(s.leftAfterPlan(d), 0);
    // Changing one month turns it into a plan of its own.
    await s.setDebtPlan(d, FinanceQueries.monthKey(DateTime(now.year, now.month + 1)), 20000);
    final p = s.debt('dd')!.plan;
    expect(p.values.fold<int>(0, (a, v) => a + v), 70000);
  });

  test('the wishlist moves back to the personal space once on the owner\'s phone', () async {
    await db.addSpace(const Space(id: 'f-1', name: 'العائلة', kind: 'family'));
    await db.saveRow('wishlist', const WishItem(id: 'w', category: '', name: 'ساعة').toMap(), 'f-1');
    await s.saveTxn(
      Txn(id: 't', kind: TxnKind.expense, amount: 100, accountId: s.accounts.first.id, date: DateTime.now()),
    );
    await db.setMeta('wish_personal', null);
    await s.load();
    expect(s.wishlist.single.spaceId, s.wishSpaceId);
    expect(s.wishSpaceId, isNot('f-1'));
  });
}
