import 'dart:io';

import 'package:my_finance/data/purchases.dart';
import 'package:my_finance/util/bank_statement.dart';
import 'package:my_finance/state/statement.dart';
import 'package:my_finance/state/forecast.dart';
import 'package:my_finance/ui/wish_installments.dart';

import 'dart:convert';

import 'package:excel/excel.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:my_finance/data/db.dart';
import 'package:my_finance/data/models.dart';
import 'package:my_finance/services/export.dart';
import 'package:my_finance/state/app_state.dart';
import 'package:my_finance/state/freelance.dart';
import 'package:my_finance/state/reports.dart';
import 'package:my_finance/util/format.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  setUpAll(() => initializeDateFormatting('ar'));

  late AppState s;
  late Directory statementDir;
  setUp(() async {
    statementDir = await Directory.systemTemp.createTemp('stmt');
    StatementStore.dir = statementDir;
    await databaseFactoryFfi.deleteDatabase(inMemoryDatabasePath);
    final db = await AppDatabase.open(factory: databaseFactoryFfi, path: inMemoryDatabasePath);
    s = AppState(db);
    await s.load();
  });

  tearDown(() async {
    final active = StatementStore.dir;
    StatementStore.dir = null;
    if (active != null && active.path != statementDir.path && await active.exists()) {
      await active.delete(recursive: true);
    }
    await statementDir.delete(recursive: true);
  });

  Txn expense(int amount, String cat, {DateTime? date}) => Txn(
    id: newId(),
    kind: TxnKind.expense,
    amount: amount,
    accountId: s.accounts.first.id,
    categoryId: cat,
    date: date ?? DateTime.now(),
  );

  test('budget alerts fire once at 80% and once at 100%', () async {
    final cat = s.categoriesOf(TxnKind.expense).first.id;
    final alerts = <String>[];
    s.onAlert = (t, _, [_]) => alerts.add(t);
    await s.saveBudget(Budget(id: newId(), categoryId: cat, amount: 100000));
    await s.saveTxn(expense(50000, cat));
    expect(alerts, isEmpty);
    await s.saveTxn(expense(35000, cat));
    expect(alerts, hasLength(1));
    expect(alerts.last, contains('اقتربت'));
    expect(s.budgetsNearLimit(), hasLength(1));
    await s.saveTxn(expense(5000, cat));
    expect(alerts, hasLength(1));
    await s.saveTxn(expense(20000, cat));
    expect(alerts, hasLength(2));
    expect(alerts.last, contains('تجاوزت'));
  });

  test('alerts follow the limit, unless the month has its own amount', () async {
    final cat = s.categoriesOf(TxnKind.expense).first.id;
    final now = DateTime.now();
    final alerts = <String>[], bodies = <String>[];
    s.onAlert = (t, b, [_]) {
      alerts.add(t);
      bodies.add(b);
    };
    await s.saveBudget(Budget(id: newId(), categoryId: cat, amount: 100000));
    await s.setPlanFixed('c:$cat', 200000, month: now, onlyThis: true);
    expect(s.limitIn(cat, now), 200000);
    expect(s.limitIn(cat, DateTime(now.year, now.month + 1)), 100000, reason: 'set for this month only');

    await s.saveTxn(expense(120000, cat));
    expect(alerts, isEmpty);
    expect(s.budgetsNearLimit(), isEmpty);
    expect(s.planFor(now).expenses.firstWhere((l) => l.categoryId == cat).over, 0);
    expect(s.budgetHints([s.planFor(now)]).where((h) => h.text.contains('تجاوزت حد')), isEmpty);

    await s.saveTxn(expense(80000, cat)); // exactly the amount: near it, not over it
    expect(alerts.single, contains('اقتربت'));
    await s.saveTxn(expense(1000, cat));
    expect(alerts.last, contains('تجاوزت'));
    expect(bodies.last, contains('2,000'));

    // Lower than the limit works too, down to nothing.
    await s.setPlanFixed('c:$cat', 50000, month: now, onlyThis: true);
    expect(s.limitIn(cat, now), 50000);
    await s.setPlanFixed('c:$cat', 0, month: now, onlyThis: true);
    expect(s.limitIn(cat, now), 0);
    expect(s.budgetsNearLimit(), hasLength(1));

    // Written from this month on: the limit of those months, higher or lower.
    await s.setPlanFixed('c:$cat', null, month: now, onlyThis: true);
    await s.setPlanFixed('c:$cat', 300000, month: now);
    expect(s.limitIn(cat, now), 300000);
    expect(s.limitIn(cat, DateTime(now.year, now.month - 1)), 100000);
    await s.setPlanFixed('c:$cat', 60000, month: now);
    expect(s.limitIn(cat, now), 60000);
    expect(s.limitIn(cat, DateTime(now.year, now.month + 3)), 60000);
    expect(s.standingLimit(cat, now), 60000);
    expect(s.limitIn(cat, DateTime(now.year, now.month - 1)), 100000);

    // A limit changed after it takes its place; a month's own amount stays.
    final next = DateTime(now.year, now.month + 1);
    await s.setPlanFixed('c:$cat', 70000, month: next, onlyThis: true);
    await s.saveBudget(Budget(id: s.budgetFor(cat)!.id, categoryId: cat, amount: 90000));
    expect(s.limitIn(cat, now), 90000);
    expect(s.limitIn(cat, next), 70000);
    expect(s.limitIn(cat, DateTime(now.year, now.month + 3)), 90000);
  });

  test('the month own amount drives the plan line, the hints and the finished month', () async {
    final cat = s.categoriesOf(TxnKind.expense).first.id;
    final now = DateTime.now();
    await s.saveBudget(Budget(id: newId(), categoryId: cat, amount: 100000));
    await s.saveTxn(expense(150000, cat));
    PlanLine line() => s.planFor(now).expenses.firstWhere((l) => l.key == 'c:$cat');
    bool warned() => s.budgetHints([s.planFor(now)]).any((h) => h.text.contains('تجاوزت حد'));
    expect(line().over, 50000);
    for (final only in [true, false]) {
      await s.setPlanFixed('c:$cat', 200000, month: now, onlyThis: only);
      expect((line().expected, line().limit, line().over), (200000, 200000, 0), reason: 'only: $only');
      expect(warned(), isFalse);
      if (only) await s.setPlanFixed('c:$cat', null, month: now, onlyThis: true);
    }
    // Over the month's own amount: it stays as written, so the bars show the excess.
    await s.setPlanFixed('c:$cat', 120000, month: now, onlyThis: true);
    expect((line().expected, line().over, line().actual), (120000, 30000, 150000));
    expect(warned(), isTrue);

    // A finished month saved with the fixed limit reads its own amount too.
    final last = DateTime(now.year, now.month - 1);
    final saved = {
      '${last.year}-${last.month.toString().padLeft(2, '0')}': MonthPlan(
        last,
        const [],
        [PlanLine('x', 100000, basis: 'حد', categoryId: cat, limit: 100000, key: 'c:$cat')],
        const [],
        const [],
        0,
      ),
    };
    await s.setPlanFixed('c:$cat', 170000, month: last, onlyThis: true);
    final x = s.pastBudget(last, saved).plan.expenses.single;
    expect((x.expected, x.limit), (170000, 170000));
  });

  test('a lower amount for the month alerts before the limit', () async {
    final cat = s.categoriesOf(TxnKind.expense).first.id;
    final alerts = <String>[];
    s.onAlert = (t, _, [_]) => alerts.add(t);
    await s.saveBudget(Budget(id: newId(), categoryId: cat, amount: 100000));
    await s.setPlanFixed('c:$cat', 50000, month: DateTime.now(), onlyThis: true);
    await s.saveTxn(expense(60000, cat));
    expect(alerts.single, contains('تجاوزت'));
  });

  test('recurring creates each due occurrence once and clamps month ends', () async {
    final cat = s.categoriesOf(TxnKind.expense).first.id;
    final now = DateTime.now();
    final start = DateTime(now.year, now.month - 3, 31);
    final start31 = DateTime(start.year, start.month, 1).add(const Duration(days: 40)); // a date in the next month
    final r = Recurring(
      id: 'rent',
      kind: TxnKind.expense,
      amount: 200000,
      accountId: s.accounts.first.id,
      categoryId: cat,
      frequency: Frequency.monthly,
      startDate: DateTime(start31.year, start31.month - 1, 31),
      nextDate: DateTime(start31.year, start31.month - 1, 31),
    );
    expect(r.after(DateTime(2026, 1, 31)), DateTime(2026, 2, 28));
    expect(r.after(DateTime(2026, 2, 28)), DateTime(2026, 3, 31));

    await s.saveRecurring(r);
    final generated = s.txns.where((t) => t.id.startsWith('r-rent-')).toList();
    expect(generated, isNotEmpty);
    expect(generated.every((t) => !t.date.isAfter(now)), isTrue);
    expect(await s.runRecurring(), 0, reason: 'running again must not duplicate');
    await s.load();
    expect(s.txns.where((t) => t.id.startsWith('r-rent-')), hasLength(generated.length));
  });

  test('goal progress follows linked account or manual savings', () async {
    final acc = Account(id: newId(), name: 'ادخار', type: AccountType.bank, openingBalance: 300000, color: 0);
    await s.saveAccount(acc);
    final linked = Goal(id: newId(), name: 'سيارة', target: 1000000, accountId: acc.id, icon: 'car', color: 0);
    final manual = Goal(id: newId(), name: 'سفر', target: 500000, saved: 120000, icon: 'umbrella', color: 0);
    await s.saveGoal(linked);
    await s.saveGoal(manual);
    expect(s.goals, hasLength(2));
    expect(s.goalProgress(linked), 300000);
    expect(s.goalProgress(manual), 120000);
  });

  test('insights flag big changes from last month', () async {
    final cat = s.categoriesOf(TxnKind.expense).first.id;
    final now = DateTime.now();
    await s.saveTxn(expense(10000, cat, date: DateTime(now.year, now.month - 1, 5)));
    await s.saveTxn(expense(30000, cat, date: DateTime(now.year, now.month, 1)));
    final ins = s.monthInsights(now);
    expect(ins, hasLength(1));
    expect(ins.first.now, 30000);
    expect(ins.first.before, 10000);
  });

  test('backup dump restores into an empty phone', () async {
    final cat = s.categoriesOf(TxnKind.expense).first.id;
    await s.saveTxn(expense(4200, cat));
    final dump = await s.db.dumpAll();

    await databaseFactoryFfi.deleteDatabase(inMemoryDatabasePath);
    final db2 = await AppDatabase.open(factory: databaseFactoryFfi, path: inMemoryDatabasePath);
    final s2 = AppState(db2);
    final n = await db2.restoreDump(dump.map((k, v) => MapEntry(k, v)));
    await s2.load();
    expect(n, greaterThan(0));
    expect(s2.txns.where((t) => t.amount == 4200), hasLength(1));
    expect(await db2.restoreDump(dump.map((k, v) => MapEntry(k, v))), 0);
  });

  test('backup keeps the budget plan and wishlist months, never bank statements', () async {
    final cat = s.categoriesOf(TxnKind.expense).first.id;
    final now = DateTime.now();
    final next = DateTime(now.year, now.month + 1);
    await s.saveTxn(expense(4200, cat));
    await s.saveWish(const WishItem(id: 'w1', category: 'البيت', name: 'مكنسة', price: 120000));
    await s.setWishMonth('w1', next);
    await s.setPlanFixed('c:$cat', 50000, month: DateTime(now.year, now.month), onlyThis: true);
    await s.setPlanFixed('c:$cat', 70000, month: next, onlyThis: false);
    await s.addStatement(s.accounts.first.id, [StmtRow(DateTime(now.year, now.month, now.day), -4200)]);
    List<int> months(AppState x) => [
      for (var i = 0; i < 4; i++)
        x.planFor(DateTime(now.year, now.month + i)).expenses.fold(0, (a, l) => a + l.expected),
    ];
    final before = months(s);
    final dump = jsonDecode(jsonEncode(await s.db.dumpAll())) as Map<String, dynamic>;
    expect(jsonEncode(dump), isNot(contains('stmt_')));

    // A new phone: an empty database and no statements file.
    StatementStore.dir = Directory.systemTemp.createTempSync('stmt');
    await databaseFactoryFfi.deleteDatabase(inMemoryDatabasePath);
    final db2 = await AppDatabase.open(factory: databaseFactoryFfi, path: inMemoryDatabasePath);
    final s2 = AppState(db2);
    await db2.restoreDump(dump);
    await s2.load();
    expect(s2.wishMonth('w1'), next);
    expect(months(s2), before);
    expect(s2.statementOf(s2.accounts.first.id), isEmpty);
  });

  test('installments with the first written by hand: exact, the halalas on the last, the next date chosen', () async {
    final acc = s.accounts.first.id;
    await s.saveWish(const WishItem(id: 'tv', category: 'البيت', name: 'شاشة', price: 100000));
    final (first, each, extra) = splitInstallments(100000, 4, first: 20000);
    await s.buyWishInInstallments(
      s.wishlist.single,
      first: first,
      each: each,
      count: 3,
      lastExtra: extra,
      firstDue: DateTime(2026, 12, 1),
      accountId: acc,
      date: DateTime(2026, 11, 26),
    );
    expect(s.txns.firstWhere((t) => t.id == 'wish-tv').amount, 20000);
    final bills = s.recurring.where((r) => r.id.startsWith('inst-tv')).toList()..sort((a, b) => a.id.compareTo(b.id));
    expect(
      [for (final r in bills) (r.amount, r.nextDate, r.endDate)],
      [(26666, DateTime(2026, 12, 1), DateTime(2027, 1, 1)), (26668, DateTime(2027, 2, 1), DateTime(2027, 2, 1))],
    );
    expect(s.wishInstallmentsLeft(s.wishlist.single).$2 + 20000, 100000, reason: 'to the halala');
    // Deleting the purchase takes both bills; «تراجع» brings both back.
    await s.deleteTxn('wish-tv');
    expect(s.recurring.where((r) => r.id.startsWith('inst-tv')), isEmpty);
    await s.restoreTxn('wish-tv');
    expect(s.recurring.where((r) => r.id.startsWith('inst-tv')), hasLength(2));
    await s.deleteRecurring('inst-tv~last');
    expect(s.recurring.where((r) => r.id.startsWith('inst-tv')), isEmpty);
    expect(s.wishlist.single.bought, isFalse);
  });

  test('undo after buying again with another plan brings back only that purchase\'s bills', () async {
    final acc = s.accounts.first.id;
    await s.saveWish(const WishItem(id: 'tv', category: 'البيت', name: 'شاشة', price: 100000));
    int owed() =>
        s.recurring.where((r) => r.id.startsWith('inst-tv')).fold(0, (a, r) => a + (r.timesLeft ?? 0) * r.amount);
    // First: 200 by hand, 266.66 × 2 and 266.68 last; then undone.
    await s.buyWishInInstallments(s.wishlist.single, first: 20000, each: 26666, count: 3, lastExtra: 2, accountId: acc);
    await s.unmarkWishBought(s.wishlist.single);
    // Again: four equal parts of 250.
    await s.buyWishInInstallments(s.wishlist.single, first: 25000, each: 25000, count: 3, accountId: acc);
    expect(owed(), 75000);
    await s.deleteTxn('wish-tv');
    expect(owed(), 0);
    await s.restoreTxn('wish-tv');
    expect(owed(), 75000, reason: 'the old last bill of 266.68 stays deleted');
    expect(s.wishlist.single.bought, isTrue);
  });

  test('an item bought with one space open is deleted with its purchase from another space', () async {
    final acc = s.accounts.first.id;
    final home = s.currentSpaceId;
    await s.db.addSpace(const Space(id: 'f-1', name: 'بيتنا', kind: 'family'));
    await s.load();
    await s.saveWish(const WishItem(id: 'tv', category: 'البيت', name: 'شاشة', price: 100000));
    await s.buyWishInInstallments(s.wishlist.single, first: 25000, each: 25000, count: 3, accountId: acc);
    await s.switchSpace('f-1');
    expect(s.wishlist.single.bought, isTrue, reason: 'the wishlist is personal, seen from every space');
    final undo = await s.deleteWish('tv');
    await s.switchSpace(home);
    expect(s.recurring.where((r) => r.id.startsWith('inst-tv')), isEmpty);
    expect(s.txns.any((t) => t.id == 'wish-tv'), isFalse);
    await undo();
    expect(s.recurring.where((r) => r.id.startsWith('inst-tv')), hasLength(1));
    expect(s.txns.any((t) => t.id == 'wish-tv'), isTrue);
  });

  test('deleting a wishlist category leaves what was bought recorded (cash and installments)', () async {
    final acc = s.accounts.first.id;
    await s.saveWish(const WishItem(id: 'wm', category: 'البيت', name: 'غسالة', price: 200000));
    await s.saveWish(const WishItem(id: 'tv', category: 'البيت', name: 'شاشة', price: 100000));
    await s.markWishBought(s.wishlist.firstWhere((w) => w.id == 'wm'), amount: 200000, accountId: acc);
    await s.buyWishInInstallments(
      s.wishlist.firstWhere((w) => w.id == 'tv'),
      first: 25000,
      each: 25000,
      count: 3,
      accountId: acc,
    );
    final balance = s.balanceOf(acc);
    final bills = [for (final r in s.recurring) (r.id, r.nextDate, r.endDate)];
    await s.deleteWishCategory('البيت');
    expect(s.wishlist, isEmpty);
    expect(s.balanceOf(acc), balance);
    expect([for (final r in s.recurring) (r.id, r.nextDate, r.endDate)], bills);
  });

  test('the car is personal: the same parts and services whichever space is open', () async {
    final home = s.currentSpaceId;
    await s.db.addSpace(const Space(id: 'f-1', name: 'بيتنا', kind: 'family'));
    await s.load();
    await s.saveCarPart(const CarPart(id: 'oil', name: 'زيت مكينة', intervalKm: 10000));
    await s.switchSpace('f-1');
    expect(s.carParts.map((p) => p.id), ['oil']);
    await s.saveCarPart(const CarPart(id: 'air', name: 'فلتر هواء', intervalKm: 20000));
    await s.switchSpace(home);
    expect(s.carParts.map((p) => p.id).toSet(), {'oil', 'air'});
    // Another car saved in a family space by an older version: shown alone there, never mixed.
    await s.addKmReading(50000, DateTime.now());
    await s.db.saveRow('car_parts', const CarPart(id: 'old', name: 'بطارية').toMap(), 'f-2');
    await s.db.saveRow(
      'car_logs',
      CarLog(id: 'k', kind: CarLogKind.km, km: 150000, date: DateTime.now()).toMap(),
      'f-2',
    );
    await s.db.addSpace(const Space(id: 'f-2', name: 'بيت أهلي', kind: 'family'));
    await s.load();
    expect((s.carParts.any((p) => p.id == 'old'), s.currentKm), (false, 50000));
    await s.switchSpace('f-2');
    expect((s.carParts.map((p) => p.id).join(), s.currentKm), ('old', 150000));
    await s.addKmReading(151000, DateTime.now());
    await s.switchSpace(home);
    expect(s.currentKm, 50000, reason: 'the personal car keeps its own odometer');
  });

  test('wishlist: fixed amount a month, priority order, clear all', () async {
    await s.saveWish(const WishItem(id: 'a', category: 'البيت', name: 'مكنسة', price: 120000));
    await s.saveWish(const WishItem(id: 'b', category: 'عمل', name: 'لابتوب', price: 300000));
    await s.setWishPriority(['b']);
    expect([for (final w in s.wishesByPriority) w.id], ['b', 'a']);
    final from = DateTime(2030, 1);
    await s.spreadWishes(s.wishesByPriority, from: from, perMonth: 100000);
    final b = s.wishlist.firstWhere((w) => w.id == 'b');
    final a = s.wishlist.firstWhere((w) => w.id == 'a');
    expect(s.wishPlan(b), {'2030-01': 100000, '2030-02': 100000, '2030-03': 100000});
    expect(s.wishPlan(a), {'2030-04': 100000, '2030-05': 20000});
    await s.clearWishPlans();
    expect(s.wishPlan(a), isEmpty);
    expect(s.wishPlan(b), isEmpty);
  });

  test('wishlist: months written by hand stay fixed, the spread fits around them; clear only the spread', () async {
    await s.saveWish(const WishItem(id: 'a', category: 'البيت', name: 'مكنسة', price: 120000));
    await s.saveWish(const WishItem(id: 'b', category: 'عمل', name: 'لابتوب', price: 300000));
    WishItem w(String id) => s.wishlist.firstWhere((x) => x.id == id);
    final from = DateTime(2030, 1);
    await s.setWishPlan(w('a'), from, 60000); // by hand
    expect(s.wishPinned(w('a')), isTrue);
    final list = s.wishesByPriority.where((x) => !s.wishPinned(x)).toList();
    await s.spreadWishes(list, from: from, perMonth: 100000);
    expect(s.wishPlan(w('a')), {'2030-01': 60000});
    expect(s.wishPlan(w('b')), {'2030-01': 40000, '2030-02': 100000, '2030-03': 100000, '2030-04': 60000});
    expect((s.wishAuto(w('b')), s.wishPinned(w('b'))), (true, false));
    await s.clearWishPlans(onlyAuto: true);
    expect(s.wishPlan(w('b')), isEmpty);
    expect(s.wishPlan(w('a')), {'2030-01': 60000});
    // Written by hand after a spread: fixed from then on.
    await s.spreadWishes([w('b')], from: from, months: 3);
    await s.setWishPlan(w('b'), from, 1000);
    expect(s.wishPinned(w('b')), isTrue);
  });

  test('wish bought by installments: first today, the rest monthly on the same day', () async {
    final cat = s.categoriesOf(TxnKind.expense).first.id;
    final acc = s.accounts.first.id;
    await s.saveWish(const WishItem(id: 'tv', category: 'البيت', name: 'شاشة', price: 100000));
    final w = s.wishlist.single;
    expect(splitInstallments(100000, 4), (25000, 25000, 0));
    expect(splitInstallments(100001, 4), (25001, 25000, 0), reason: 'worked out: the extra halala on the first');
    // Written by hand: 200.00 stays 200.00; 266.66, 266.66, 266.68.
    expect(splitInstallments(100000, 4, first: 20000), (20000, 26666, 2));
    final day = DateTime(2026, 1, 31);
    await s.buyWishInInstallments(w, first: 40000, each: 20000, count: 3, accountId: acc, categoryId: cat, date: day);
    expect(s.wishlist.single.bought, isTrue);
    final first = s.txns.firstWhere((t) => t.id == 'wish-tv');
    expect((first.amount, first.date), (40000, day));
    final r = s.wishInstallments(s.wishlist.single)!;
    expect((r.amount, r.confirm, r.note), (20000, true, 'قسط شاشة'));
    expect(r.startDate, day);
    expect(r.lastOf(r.startDate, 2), DateTime(2026, 2, 28));
    expect(r.endDate, DateTime(2026, 4, 30));
    await s.unmarkWishBought(s.wishlist.single);
    expect(s.wishInstallments(s.wishlist.single), isNull);
    expect(s.txns.any((t) => t.id == 'wish-tv'), isFalse);
    // Deleting the first payment (or the bill) deletes the whole purchase; «تراجع» brings it back.
    await s.buyWishInInstallments(s.wishlist.single, first: 25000, each: 25000, count: 3, accountId: acc);
    await s.deleteTxn('wish-tv');
    expect((s.wishlist.single.bought, s.wishInstallments(s.wishlist.single)), (false, null));
    await s.restoreTxn('wish-tv');
    expect(s.wishlist.single.bought, isTrue);
    expect(s.wishInstallments(s.wishlist.single), isNotNull);
    await s.deleteRecurring('inst-tv');
    expect(s.txns.any((t) => t.id == 'wish-tv'), isFalse);
    expect(s.wishlist.single.bought, isFalse);
    await s.restoreRow('recurring', 'inst-tv');
    expect((s.wishlist.single.bought, s.txns.any((t) => t.id == 'wish-tv')), (true, true));
    await s.unmarkWishBought(s.wishlist.single);
    // Deleted after buying by installments: the first expense and the bills go too, and come back with undo.
    await s.buyWishInInstallments(s.wishlist.single, first: 25000, each: 25000, count: 3, accountId: acc);
    var undo = await s.deleteWish('tv');
    expect(s.recurring.any((r) => r.id == 'inst-tv'), isFalse);
    expect(s.txns.any((t) => t.id == 'wish-tv'), isFalse);
    await undo();
    expect(s.recurring.any((r) => r.id == 'inst-tv'), isTrue);
    expect((s.wishlist.single.bought, s.txns.any((t) => t.id == 'wish-tv')), (true, true));
    // Purchase undone, then the item deleted and brought back: it stays not bought, its expense stays undone.
    await s.unmarkWishBought(s.wishlist.single);
    final balance = s.balanceOf(s.accounts.first.id);
    undo = await s.deleteWish('tv');
    await undo();
    expect(s.wishlist.single.bought, isFalse);
    expect(s.txns.any((t) => t.id == 'wish-tv'), isFalse);
    expect(s.recurring.any((r) => r.id.startsWith('inst-tv')), isFalse);
    expect(s.balanceOf(s.accounts.first.id), balance);
  });

  test('an operation\'s hour picked by hand is kept after saving, and can be changed', () async {
    final cat = s.categoriesOf(TxnKind.expense).first.id;
    final t = expense(4200, cat, date: DateTime(2026, 11, 20, 9, 30));
    await s.saveTxn(t);
    await s.load();
    Txn saved() => s.txns.firstWhere((x) => x.id == t.id);
    expect(saved().date, DateTime(2026, 11, 20));
    expect((saved().createdAt!.hour, saved().createdAt!.minute), (9, 30));
    Txn edit({required DateTime date, int? amount}) => Txn(
      id: t.id,
      kind: t.kind,
      amount: amount ?? saved().amount,
      accountId: t.accountId,
      categoryId: cat,
      date: date,
    );
    await s.saveTxn(edit(date: DateTime(2026, 11, 20, 14, 5)));
    await s.load();
    expect((saved().createdAt!.hour, saved().createdAt!.minute), (14, 5));
    // Another change without touching the hour keeps it.
    await s.saveTxn(edit(date: saved().date, amount: 5000));
    await s.load();
    expect((saved().amount, saved().createdAt!.hour), (5000, 14));
  });

  test('excel export has the expected sheets and rows', () async {
    final cat = s.categoriesOf(TxnKind.expense).first.id;
    await s.saveTxn(expense(4200, cat));
    final bytes = Exporter(s).buildExcel();
    final book = Excel.decodeBytes(bytes);
    expect(book.tables.keys, containsAll(['العمليات', 'الحسابات', 'حسب التصنيف', 'الديون']));
    expect(book.tables['العمليات']!.maxRows, 2);
  });

  test('a bill paid from the salary waits for that salary', () async {
    final cat = s.categoriesOf(TxnKind.expense).first.id;
    final salary = s.categoriesOf(TxnKind.income).firstWhere((c) => c.name.contains('راتب')).id;
    final now = DateTime.now();
    final due = DateTime(now.year, now.month, now.day - 2);
    final bill = Recurring(
      id: 'rent',
      kind: TxnKind.expense,
      amount: 100000,
      accountId: s.accounts.first.id,
      categoryId: cat,
      frequency: Frequency.monthly,
      startDate: due,
      nextDate: due,
      confirm: true,
    );
    await s.saveRecurring(bill);
    await s.setBillAfterSalary('rent', true);
    expect(s.billsDue(), isEmpty);
    // An older salary (before the previous occurrence) doesn't count.
    await s.saveTxn(
      Txn(
        id: 'old',
        kind: TxnKind.income,
        amount: 900000,
        accountId: s.accounts.first.id,
        categoryId: salary,
        date: DateTime(due.year, due.month - 2, 10),
      ),
    );
    expect(s.billsDue(), isEmpty);
    await s.saveTxn(
      Txn(
        id: 'sal',
        kind: TxnKind.income,
        amount: 900000,
        accountId: s.accounts.first.id,
        categoryId: salary,
        date: DateTime(now.year, now.month, now.day),
      ),
    );
    expect(s.billsDue().map((r) => r.id), ['rent']);
    await s.setBillAfterSalary('rent', false);
    expect(s.prefs.containsKey('bill_salary_rent'), isFalse);
  });

  test('a yearly bill paid from the salary waits for its own month salary', () async {
    final cat = s.categoriesOf(TxnKind.expense).first.id;
    final salary = s.categoriesOf(TxnKind.income).firstWhere((c) => c.name.contains('راتب')).id;
    final now = DateTime.now();
    final due = DateTime(now.year, now.month, now.day);
    Txn pay(String id, DateTime date) => Txn(
      id: id,
      kind: TxnKind.income,
      amount: 900000,
      accountId: s.accounts.first.id,
      categoryId: salary,
      date: date,
    );
    await s.saveRecurring(
      Recurring(
        id: 'ins',
        kind: TxnKind.expense,
        amount: 200000,
        accountId: s.accounts.first.id,
        categoryId: cat,
        frequency: Frequency.yearly,
        startDate: due,
        nextDate: due,
        confirm: true,
      ),
    );
    await s.setBillAfterSalary('ins', true);
    await s.saveTxn(pay('june', DateTime(due.year, due.month - 5, 1)));
    expect(s.billWaitsSalary(s.recurring.single), isTrue);
    expect(s.billsDue(), isEmpty);
    await s.saveTxn(pay('now', due));
    expect(s.billWaitsSalary(s.recurring.single), isFalse);
    expect(s.billsDue().map((r) => r.id), ['ins']);
  });

  test('a salary-linked bill is not late because of the salary of the month before', () async {
    final cat = s.categoriesOf(TxnKind.expense).first.id;
    final salary = s.categoriesOf(TxnKind.income).firstWhere((c) => c.name.contains('راتب')).id;
    final now = DateTime.now();
    final due = DateTime(now.year, now.month, 1);
    Txn pay(String id, DateTime date, DateTime month) => Txn(
      id: id,
      kind: TxnKind.income,
      amount: 900000,
      accountId: s.accounts.first.id,
      categoryId: salary,
      date: date,
      forMonth: '${month.year}-${month.month.toString().padLeft(2, '0')}',
    );
    await s.saveRecurring(
      Recurring(
        id: 'rent',
        kind: TxnKind.expense,
        amount: 200000,
        accountId: s.accounts.first.id,
        categoryId: cat,
        frequency: Frequency.monthly,
        startDate: due,
        nextDate: due,
        confirm: true,
      ),
    );
    var synced = 0;
    s.onChanged = (_) async => synced++;
    await s.setBillAfterSalary('rent', true);
    expect(synced, 1, reason: 'the reminder already scheduled is taken back');
    s.onChanged = null;
    // Received days before the due day, but it is last month's salary.
    await s.saveTxn(pay('last', DateTime(now.year, now.month - 1, 20), DateTime(now.year, now.month - 1)));
    expect(s.billWaitsSalary(s.recurring.single), isTrue);
    expect(s.billsDue(), isEmpty);
    // This month's salary, received in the last days of the month before.
    await s.saveTxn(pay('this', DateTime(now.year, now.month, 0), due));
    expect(s.billWaitsSalary(s.recurring.single), isFalse);
  });

  test('debts that came in and money lent are counted apart in the reports', () async {
    final acc = s.accounts.first.id;
    final now = DateTime.now();
    Debt d(String id, DebtDirection dir, int amount, {bool trust = false}) =>
        Debt(id: id, direction: dir, person: id, amount: amount, mode: DebtMode.lump, startDate: now, trust: trust);
    await s.saveDebt(d('loan', DebtDirection.iOwe, 100000), const [], accountId: acc);
    await s.saveDebt(d('held', DebtDirection.iOwe, 70000, trust: true), const [], accountId: acc);
    await s.saveDebt(d('lent', DebtDirection.owedToMe, 30000), const [], accountId: acc);
    await s.addPayment(s.debt('lent')!, 10000, acc, now, '');
    await s.addPayment(s.debt('loan')!, 20000, acc, now, '');
    final list = s.txnsInMonth(now);
    expect(s.debtReceived(list), 100000 + 10000, reason: 'borrowed and paid back to me, not the trust');
    expect(s.debtLent(list), 30000);
    expect(s.debtRepaid(list), 20000);
  });

  test('an unpaid salary-linked bill comes back with a later salary', () async {
    final cat = s.categoriesOf(TxnKind.expense).first.id;
    final salary = s.categoriesOf(TxnKind.income).firstWhere((c) => c.name.contains('راتب')).id;
    final now = DateTime.now();
    final due = DateTime(now.year, now.month - 1, 26);
    await s.saveRecurring(
      Recurring(
        id: 'ins',
        kind: TxnKind.expense,
        amount: 200000,
        accountId: s.accounts.first.id,
        categoryId: cat,
        frequency: Frequency.yearly,
        startDate: due,
        nextDate: due,
        confirm: true,
      ),
    );
    await s.setBillAfterSalary('ins', true);
    expect(s.billsDue(), isEmpty);
    // Only next month's salary, recorded after the due day: the late bill shows again.
    await s.saveTxn(
      Txn(
        id: 'next',
        kind: TxnKind.income,
        amount: 900000,
        accountId: s.accounts.first.id,
        categoryId: salary,
        date: DateTime(now.year, now.month, 10),
        forMonth: '${now.year}-${now.month.toString().padLeft(2, '0')}',
      ),
    );
    expect(s.billsDue().map((r) => r.id), ['ins']);
  });

  test('a bill paid this month stays in the month budget as paid', () async {
    final cat = s.categoriesOf(TxnKind.expense).first.id;
    final now = DateTime.now();
    final due = DateTime(now.year, now.month, 1);
    await s.saveRecurring(
      Recurring(
        id: 'net',
        kind: TxnKind.expense,
        amount: 30000,
        accountId: s.accounts.first.id,
        categoryId: cat,
        frequency: Frequency.monthly,
        startDate: due,
        nextDate: due,
        confirm: true,
      ),
    );
    await s.markBillPaid(s.recurring.first);
    final line = s.planFor(DateTime(now.year, now.month)).expenses.firstWhere((l) => l.key == 'r:net');
    expect((line.expected, line.done), (30000, 30000));
  });

  test('confirmed bills wait for "paid", can be postponed, and keep their schedule', () async {
    final cat = s.categoriesOf(TxnKind.expense).first.id;
    final now = DateTime.now();
    final due = DateTime(now.year, now.month, now.day - 2);
    final bill = Recurring(
      id: 'net',
      kind: TxnKind.expense,
      amount: 30000,
      accountId: s.accounts.first.id,
      categoryId: cat,
      note: 'الإنترنت',
      frequency: Frequency.monthly,
      startDate: due,
      nextDate: due,
      confirm: true,
    );
    await s.saveRecurring(bill);
    expect(s.txns, isEmpty, reason: 'nothing is recorded without confirmation');
    expect(s.billsDue().map((r) => r.id), ['net']);

    final later = DateTime(now.year, now.month, now.day + 10);
    await s.postponeBill(s.billsDue().first, later);
    expect(s.billsDue(), isEmpty);
    expect(s.recurring.first.dueDate, later);

    await s.markBillPaid(s.recurring.first, amount: 31000);
    expect(s.txns.single.amount, 31000);
    expect(s.txns.single.id, 'r-net-${dayString(due)}');
    final r = s.recurring.first;
    expect(r.snoozeDate, isNull);
    expect(r.nextDate, bill.after(due), reason: 'next date follows the schedule, not the payment day');
  });

  test('partial payments roll into arrears when the next occurrence arrives', () async {
    final cat = s.categoriesOf(TxnKind.expense).first.id;
    final now = DateTime.now();
    // Last month's occurrence, still open (its last day when it has no such day: the 31st).
    final lastDay = DateTime(now.year, now.month, 0).day;
    final due = DateTime(now.year, now.month - 1, now.day > lastDay ? lastDay : now.day);
    final r = Recurring(
      id: 'rent',
      kind: TxnKind.expense,
      amount: 100000,
      accountId: s.accounts.first.id,
      categoryId: cat,
      frequency: Frequency.monthly,
      startDate: due,
      nextDate: due,
      confirm: true,
      partial: 30000,
    );
    await s.saveTxn(
      Txn(
        id: 'r-rent-${dayString(due)}-p1',
        kind: TxnKind.expense,
        amount: 30000,
        accountId: s.accounts.first.id,
        categoryId: cat,
        date: due,
      ),
    );
    await s.saveRecurring(r);
    final b = s.recurring.single;
    expect(b.arrears, 70000, reason: 'unpaid rest of last month becomes arrears');
    expect(b.partial, 0);
    expect(dayString(b.nextDate), dayString(r.after(due)));
    expect(s.billsDue().single.id, 'rent');

    await s.payBillPartly(b, 40000);
    expect(s.recurring.single.partial, 40000);
    await s.payBillArrears(s.recurring.single, 70000);
    expect(s.recurring.single.arrears, 0);
    await s.markBillPaid(s.recurring.single);
    expect(s.recurring.single.partial, 0);
    expect(s.txns.fold<int>(0, (a, t) => a + t.amount), 30000 + 40000 + 70000 + 60000);
  });

  test('a stored paid part with no payment recorded counts as nothing paid', () async {
    final cat = s.categoriesOf(TxnKind.expense).first.id;
    final due = DateTime.now().add(const Duration(days: 5));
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
        partial: 20000,
      ),
    );
    final r = s.recurring.single;
    expect(s.billPaidPart(r), 0);
    expect(s.billLeft(r), 50000);
  });

  test('month outlook subtracts what is still due this month', () async {
    final cat = s.categoriesOf(TxnKind.expense).first.id;
    final now = DateTime.now();
    final cash = s.accounts.first;
    await s.saveAccount(
      Account(id: cash.id, name: cash.name, type: cash.type, openingBalance: 500000, color: cash.color),
    );
    final monthEnd = DateTime(now.year, now.month + 1, 0);
    await s.saveRecurring(
      Recurring(
        id: 'b1',
        kind: TxnKind.expense,
        amount: 20000,
        accountId: cash.id,
        categoryId: cat,
        frequency: Frequency.monthly,
        startDate: monthEnd,
        nextDate: monthEnd,
        confirm: true,
      ),
    );
    final o = s.monthOutlook();
    expect(o.billsOut, 20000);
    expect(o.balanceAfter, 500000 - 20000);
  });

  test('bank transfers carry a fee, cash transfers do not', () async {
    final a = Account(id: 'b1', name: 'الراجحي', type: AccountType.bank, openingBalance: 100000, color: 0);
    final b = Account(id: 'b2', name: 'الأهلي', type: AccountType.bank, openingBalance: 0, color: 0);
    await s.saveAccount(a);
    await s.saveAccount(b);
    final t = Txn(
      id: 't1',
      kind: TxnKind.transfer,
      amount: 50000,
      accountId: 'b1',
      toAccountId: 'b2',
      date: DateTime.now(),
    );
    await s.saveTxn(t);
    expect(s.balanceOf('b1'), 100000 - 50000 - 58);
    await s.saveTxn(
      Txn(id: 't1', kind: TxnKind.transfer, amount: 50001, accountId: 'b1', toAccountId: 'b2', date: DateTime.now()),
    );
    expect(s.balanceOf('b1'), 100000 - 50001 - 58);
    await s.saveTxn(
      Txn(
        id: 't1',
        kind: TxnKind.transfer,
        amount: 50001,
        accountId: 'b1',
        toAccountId: s.accounts.firstWhere((x) => x.type == AccountType.cash).id,
        date: DateTime.now(),
      ),
    );
    expect(s.balanceOf('b1'), 100000 - 50001, reason: 'fee removed when cash is involved');
    await s.deleteTxn('t1');
    expect(s.txns, isEmpty);
  });

  test('a transfer fee follows the selected budget month but keeps the actual posting date', () async {
    final date = DateTime(2026, 11, 25, 10);
    for (final id in ['a', 'b']) {
      await s.saveAccount(Account(id: id, name: id, type: AccountType.bank, openingBalance: 100000, color: 0));
    }
    final transfer = Txn(
      id: 'future-fee',
      kind: TxnKind.transfer,
      amount: 5000,
      accountId: 'a',
      toAccountId: 'b',
      date: date,
    );
    await s.saveTxn(transfer.withMonth(DateTime(2026, 12)));
    expect(s.sumOf(s.txnsInMonth(DateTime(2026, 11)), TxnKind.expense), 0);
    expect(s.sumOf(s.txnsInMonth(DateTime(2026, 12)), TxnKind.expense), 58);
    expect(s.balanceOf('a'), 94942);
    expect(s.balanceOf('b'), 105000);
    await s.saveTxn(transfer);
    expect(s.sumOf(s.txnsInMonth(DateTime(2026, 11)), TxnKind.expense), 58);
    await s.deleteTxn(transfer.id);
    expect(s.balanceOf('a'), 100000);
    expect(s.balanceOf('b'), 100000);
  });

  test('deleting a debt restores the linked balance including its bank fee', () async {
    final date = DateTime(2026, 11, 28);
    const id = 'debt-with-fee';
    await s.saveAccount(
      const Account(id: 'bank', name: 'بنك', type: AccountType.bank, openingBalance: 10000, color: 0),
    );
    await s.saveDebt(
      Debt(id: id, direction: DebtDirection.iOwe, person: 'أحمد', amount: 3000, mode: DebtMode.lump, startDate: date),
      const [],
      accountId: 'bank',
    );
    await s.addPayment(s.debt(id)!, 1000, 'bank', date, '', fee: true);
    expect(s.balanceOf('bank'), 11942);
    await s.deleteDebt(id);
    expect(s.balanceOf('bank'), 10000);
    expect(s.txns.where((t) => t.id.startsWith('fee-')), isEmpty);
  });

  test('shared income splits into my income and a debt named after the category', () async {
    final cat = s.categoriesOf(TxnKind.income).first;
    final cash = s.accounts.first.id;
    await s.saveSharedIncome(
      Txn(id: 'i1', kind: TxnKind.income, amount: 100000, accountId: cash, categoryId: cat.id, date: DateTime.now()),
      40000,
    );
    expect(s.sumOf(s.txns, TxnKind.income), 60000);
    expect(s.balanceOf(cash), 100000);
    final d = s.debts.single;
    expect(d.person, cat.name);
    expect(d.direction, DebtDirection.iOwe);
    expect(s.remainingOf(d), 40000);
  });

  test('shared income for the same category grows one debt with a history', () async {
    final cat = s.categoriesOf(TxnKind.income).first;
    final cash = s.accounts.first.id;
    Txn inc(String id, int amount) =>
        Txn(id: id, kind: TxnKind.income, amount: amount, accountId: cash, categoryId: cat.id, date: DateTime.now());
    await s.saveSharedIncome(inc('i1', 100000), 40000);
    await s.saveSharedIncome(inc('i2', 50000), 10000);
    expect(s.debts, hasLength(1));
    final d = s.debts.single;
    expect(d.amount, 50000);
    expect(s.remainingOf(d), 50000);
    expect(s.increasesOf(d), hasLength(1));
    expect(s.balanceOf(cash), 150000);
    await s.removeDebtIncrease(d, s.increasesOf(d).single);
    expect(s.debts.single.amount, 40000);
    expect(s.balanceOf(cash), 140000);
  });

  test('income for two parties: the second is paid out from another account', () async {
    final cat = s.categoriesOf(TxnKind.income).first;
    final bank = s.accounts.first.id;
    await s.saveAccount(
      Account(id: 'cash2', name: 'نقد', type: AccountType.cash, openingBalance: 50000, color: 0xFF000000),
    );
    await s.saveSharedIncome(
      Txn(id: 'i1', kind: TxnKind.income, amount: 100000, accountId: bank, categoryId: cat.id, date: DateTime.now()),
      30000,
      secondPart: 20000,
      secondName: 'خالد',
      secondAccountId: 'cash2',
    );
    expect(s.sumOf(s.txns, TxnKind.income), 50000, reason: 'only my share is income');
    expect(s.sumOf(s.txns, TxnKind.expense), 0, reason: 'the second party is not an expense');
    expect(s.balanceOf(bank), 100000, reason: 'the whole income arrived in the bank');
    expect(s.balanceOf('cash2'), 30000);
    final k = s.debts.firstWhere((d) => d.person == 'خالد');
    expect(s.remainingOf(k), 0, reason: 'a debt settled in the same operation');
    expect(s.remainingOf(s.debts.firstWhere((d) => d.person == cat.name)), 30000);
  });

  test('two parties with nothing for the first records no debt', () async {
    final cat = s.categoriesOf(TxnKind.income).first;
    final bank = s.accounts.first.id;
    await s.saveSharedIncome(
      Txn(id: 'i1', kind: TxnKind.income, amount: 100000, accountId: bank, categoryId: cat.id, date: DateTime.now()),
      0,
      secondPart: 25000,
      secondName: 'خالد',
    );
    expect(s.debts.where((d) => d.person == cat.name), isEmpty);
    expect(s.balanceOf(bank), 75000);
  });

  test('balance after each transaction runs like a bank statement', () async {
    final a = s.accounts.first;
    final start = a.openingBalance;
    final inc = s.categoriesOf(TxnKind.income).first.id;
    final exp = s.categoriesOf(TxnKind.expense).first.id;
    final d = DateTime.now();
    await s.saveTxn(
      Txn(
        id: 't1',
        kind: TxnKind.income,
        amount: 10000,
        accountId: a.id,
        categoryId: inc,
        date: d.subtract(const Duration(days: 2)),
      ),
    );
    await s.saveTxn(
      Txn(
        id: 't2',
        kind: TxnKind.expense,
        amount: 3000,
        accountId: a.id,
        categoryId: exp,
        date: d.subtract(const Duration(days: 1)),
      ),
    );
    await s.saveTxn(Txn(id: 't3', kind: TxnKind.expense, amount: 500, accountId: a.id, categoryId: exp, date: d));
    int after(String id) => s.balanceAfter(s.txns.firstWhere((x) => x.id == id))!;
    expect(after('t1'), start + 10000);
    expect(after('t2'), start + 7000);
    expect(after('t3'), start + 6500);
    expect(after('t3'), s.balanceOf(a.id));
    // A transfer: the account filtered on shows its own balance, not the other side's.
    await s.saveAccount(
      const Account(id: 'cash2', name: 'نقد', type: AccountType.cash, openingBalance: 20000, color: 0xFF000000),
    );
    final other = s.account('cash2')!;
    final otherStart = s.balanceOf(other.id);
    await s.saveTxn(
      Txn(id: 't4', kind: TxnKind.transfer, amount: 1000, accountId: other.id, toAccountId: a.id, date: d),
    );
    final t4 = s.txns.firstWhere((x) => x.id == 't4');
    expect(s.balanceAfter(t4, accountId: a.id), start + 7500);
    expect(s.balanceAfter(t4, accountId: other.id), otherStart - 1000);
    expect(s.balanceAfter(t4), otherStart - 1000, reason: 'no filter: the account it is from');
  });

  test('freelance: weekly party is held as owed, second party paid at once', () async {
    final bank = s.accounts.first.id;
    await s.saveAccount(
      Account(id: 'cash2', name: 'نقد', type: AccountType.cash, openingBalance: 50000, color: 0xFF000000),
    );
    final incCat = s.freelanceIncomeCategory!;
    final start = s.balanceOf(bank);
    await s.saveFreelance(
      total: 100000,
      accountId: bank,
      incomeCategoryId: incCat,
      date: DateTime.now(),
      first: 30000,
      firstName: 'المكتب',
      second: 20000,
      secondName: 'خالد',
      secondAccountId: 'cash2',
    );
    final r = s.freelanceReceipts.single;
    expect(r.total, 100000);
    expect(r.mine, 50000);
    expect(r.firstPart, 30000);
    expect(r.secondName, 'خالد');
    expect(r.secondPart, 20000);
    expect(s.sumOf(s.txns, TxnKind.income), 50000);
    expect(s.sumOf(s.txns, TxnKind.expense), 0);
    expect(s.freelanceSecondNames, ['خالد']);
    expect(s.balanceOf(bank), start + 100000);
    expect(s.balanceOf('cash2'), 30000);
    expect(s.freelanceWeekly, 'المكتب');
    expect(s.freelanceOwed, 30000);
    expect(s.monthOutlook().freelanceOut, 30000);
    // A second receipt adds to the same weekly debt.
    await s.saveFreelance(
      total: 50000,
      accountId: bank,
      incomeCategoryId: incCat,
      date: DateTime.now(),
      first: 10000,
      firstName: 'المكتب',
    );
    expect(s.freelanceOwed, 40000);
    expect(s.debts.where((d) => d.person == 'المكتب'), hasLength(1));
    await s.payFreelanceWeekly(40000, bank, DateTime.now());
    expect(s.freelanceOwed, 0);
    expect(s.balanceOf(bank), start + 150000 - 40000);
    // Editing replaces the records; deleting removes them all.
    await s.saveFreelance(
      id: r.id,
      total: 90000,
      accountId: bank,
      incomeCategoryId: incCat,
      date: DateTime.now(),
      first: 30000,
      firstName: 'المكتب',
    );
    expect(s.freelanceReceipts, hasLength(2));
    expect(s.balanceOf('cash2'), 50000);
    for (final x in s.freelanceReceipts) {
      await s.deleteFreelance(x.id);
    }
    expect(s.freelanceReceipts, isEmpty);
    expect(s.balanceOf(bank), start - 40000);
  });

  test('a monthly allowance is paid by the expenses recorded in its category', () async {
    final acc = s.accounts.first.id;
    final cat = s.categoriesOf(TxnKind.expense).first.id;
    final now = DateTime.now();
    final due = DateTime(now.year, now.month, 1);
    await s.saveRecurring(
      Recurring(
        id: 'm1',
        kind: TxnKind.expense,
        amount: 100000,
        accountId: acc,
        categoryId: cat,
        frequency: Frequency.monthly,
        startDate: due,
        nextDate: due,
        confirm: true,
        fromCategory: true,
      ),
    );
    final r = s.recurring.single;
    expect(s.billLeft(r), 100000);
    await s.saveTxn(Txn(id: 'e1', kind: TxnKind.expense, amount: 30000, accountId: acc, categoryId: cat, date: due));
    expect(s.billLeft(s.recurring.single), 70000);
    expect(s.monthOutlook().billsOut, 70000);
    await s.saveTxn(Txn(id: 'e2', kind: TxnKind.expense, amount: 90000, accountId: acc, categoryId: cat, date: due));
    expect(s.billLeft(s.recurring.single), 0);
    expect(s.billsDue(), isEmpty);
    expect(s.billExtra(s.recurring.single), 20000, reason: '300 + 900 against 1000');
    // 100 to next time, 50 left; the rest stays to decide.
    await s.settleBillExtra(s.recurring.single, next: 10000, ignore: 5000);
    expect(s.billExtra(s.recurring.single), 5000);
    final r2 = s.recurring.single;
    expect(s.coveredByCategory(r2.copyWith(nextDate: r2.after(r2.nextDate))), 10000, reason: 'carried to next time');
    await s.deleteTxn('e2');
    expect(s.billLeft(s.recurring.single), 70000);

    // Complete again and «تم السداد» with nothing more to pay: on to next time, no new expense.
    await s.saveTxn(Txn(id: 'e2', kind: TxnKind.expense, amount: 90000, accountId: acc, categoryId: cat, date: due));
    final count = s.txns.length;
    await s.markBillPaid(s.recurring.single, amount: 0);
    expect(s.txns, hasLength(count));
    expect(s.recurring.single.nextDate, r.after(due));
    expect(s.billLeft(s.recurring.single), 90000, reason: '100 of the extra was kept for this time');
    // Spent more in the time before after moving on: its extra can still be decided.
    expect(s.billPrevExtra(s.recurring.single), 5000, reason: 'the 50 left undecided from before');
    await s.saveTxn(Txn(id: 'e4', kind: TxnKind.expense, amount: 95000, accountId: acc, categoryId: cat, date: due));
    expect(s.billExtra(s.recurring.single), 0);
    expect(s.billPrevExtra(s.recurring.single), 100000, reason: '300 + 900 + 950 against 1000, 150 decided before');
    await s.settleBillExtra(s.recurring.single, next: 10000, ignore: 90000, previous: true);
    expect(s.billPrevExtra(s.recurring.single), 0);
    expect(s.billLeft(s.recurring.single), 80000, reason: 'taken off this time');
  });

  test('previous category-bill excess includes a partial payment made through the bill', () async {
    final acc = s.accounts.first.id;
    final cat = s.categoriesOf(TxnKind.expense).first.id;
    final now = DateTime.now();
    final due = DateTime(now.year, now.month, 1);
    await s.saveRecurring(
      Recurring(
        id: 'partial-excess',
        kind: TxnKind.expense,
        amount: 100000,
        accountId: acc,
        categoryId: cat,
        frequency: Frequency.monthly,
        startDate: due,
        nextDate: due,
        endDate: due,
        confirm: true,
        fromCategory: true,
      ),
    );
    await s.payBillPartly(s.recurring.single, 40000, paidOn: due);
    await s.saveTxn(
      Txn(id: 'category-expense', kind: TxnKind.expense, amount: 70000, accountId: acc, categoryId: cat, date: due),
    );
    expect(s.billExtra(s.recurring.single), 10000);
    await s.markBillPaid(s.recurring.single);
    expect(s.recurring.single.active, isFalse);
    expect(s.billPrevExtra(s.recurring.single), 10000);
    await s.settleBillExtra(s.recurring.single, previous: true, ignore: 10000);
    expect(s.billPrevExtra(s.recurring.single), 0);
  });

  test('bank transfer fees follow the bank fee table', () async {
    expect(s.transferFeeFor('x', 'y', 1), isNull);
    await s.saveAccount(Account(id: 'b1', name: 'أ', type: AccountType.bank, openingBalance: 0, color: 0));
    await s.saveAccount(Account(id: 'b2', name: 'ب', type: AccountType.bank, openingBalance: 0, color: 0));
    expect(s.transferFeeFor('b1', 'b2', 250000), 58);
    expect(s.transferFeeFor('b1', 'b2', 250001), 115);
    expect(s.transferFeeFor('b1', 'b2', 2000000), 115);
    expect(s.transferFeeFor('b1', 'b2', 2000001), 575);
  });

  test('edited and deleted transactions are kept in a log', () async {
    final acc = s.accounts.first.id;
    final cat = s.categoriesOf(TxnKind.expense).first.id;
    final t = Txn(id: 'x1', kind: TxnKind.expense, amount: 1000, accountId: acc, categoryId: cat, date: DateTime.now());
    await s.saveTxn(t);
    expect(s.txns.single.createdAt, isNotNull);
    await s.saveTxn(Txn(id: 'x1', kind: TxnKind.expense, amount: 2500, accountId: acc, categoryId: cat, date: t.date));
    await s.saveTxn(Txn(id: 'x1', kind: TxnKind.expense, amount: 2500, accountId: acc, categoryId: cat, date: t.date));
    await s.deleteTxn('x1');
    final log = await s.db.txnChanges();
    expect(log, hasLength(2));
    expect(log.where((c) => c.deleted).single.before.amount, 2500);
    final edit = log.where((c) => !c.deleted).single;
    expect(edit.before.amount, 1000);
    expect(edit.after!.amount, 2500);
  });

  test('two bills paid from one category: the one due first is covered first', () async {
    final acc = s.accounts.first.id;
    final cat = s.categoriesOf(TxnKind.expense).first.id;
    final now = DateTime.now();
    final d1 = DateTime(now.year, now.month, 1), d2 = DateTime(now.year, now.month, 2);
    Recurring bill(String id, DateTime d, int amount) => Recurring(
      id: id,
      kind: TxnKind.expense,
      amount: amount,
      accountId: acc,
      categoryId: cat,
      frequency: Frequency.monthly,
      startDate: d,
      nextDate: d,
      confirm: true,
      fromCategory: true,
    );
    await s.saveRecurring(bill('late', d2, 50000));
    await s.saveRecurring(bill('early', d1, 30000));
    await s.saveTxn(Txn(id: 'e1', kind: TxnKind.expense, amount: 40000, accountId: acc, categoryId: cat, date: d2));
    Recurring r(String id) => s.recurring.firstWhere((x) => x.id == id);
    expect(s.billLeft(r('early')), 0);
    expect(s.billLeft(r('late')), 40000);
  });

  test('reports: repayments, debts over time and the saved outlook', () async {
    final acc = s.accounts.first.id;
    final now = DateTime.now();
    final start = DateTime(now.year, now.month - 2, 5);
    await s.saveDebt(
      Debt(
        id: 'd1',
        direction: DebtDirection.iOwe,
        person: 'سعد',
        amount: 90000,
        mode: DebtMode.free,
        startDate: start,
      ),
      const [],
      accountId: acc,
    );
    await s.addPayment(s.debt('d1')!, 30000, acc, DateTime(now.year, now.month - 1, 10), '');
    await s.addPayment(s.debt('d1')!, 20000, acc, now, '');
    expect(s.debtRepayments(s.txnsInMonth(now)).single.$2, 20000);
    expect(s.repaymentsByPerson(s.txns).single.value, 50000);
    expect(s.debtsAt(DateTime(now.year, now.month - 2, 4)).$1, 0);
    expect(s.debtsAt(DateTime(now.year, now.month - 2, 20)).$1, 90000);
    expect(s.debtsAt(DateTime(now.year, now.month - 1, 20)).$1, 60000);
    expect(s.debtsAt(now).$1, 40000);
    final dates = s.trendDates(TrendPeriod.all);
    // The whole time: 20 to 40 points, evenly apart, from the first record to today.
    expect(dates.length, inInclusiveRange(20, 40));
    expect(dates.last, DateTime(now.year, now.month, now.day));
    expect(dates.first.isBefore(start), isFalse);
    for (var span = 20; span < 4000; span++) {
      expect(span ~/ Reports.trendStep(span) + 1, inInclusiveRange(20, 40), reason: '$span days');
    }
    expect((Reports.trendStep(50), Reports.trendStep(220), Reports.trendStep(5)), (2, 7, 1));
    // The month open in the reports: its days, and the year ending with it.
    final prev = DateTime(now.year, now.month - 1);
    final days = s.trendDates(TrendPeriod.month, month: prev);
    expect(days.first, prev);
    expect(days.length, DateTime(prev.year, prev.month + 1, 0).day);
    expect(s.trendDates(TrendPeriod.month).last, DateTime(now.year, now.month, now.day));
    expect(s.trendDates(TrendPeriod.year, month: prev).last, DateTime(prev.year, prev.month + 1, 0));
    expect(s.balanceAt(now), s.totalBalance);
    final h = await s.outlookHistory();
    expect(h[dayString(now)], s.monthOutlook().balanceAfter);
    expect(s.outlookSeries([now], h).single, s.monthOutlook().balanceAfter);
  });

  test('a finished month keeps its budget: expected against what was spent', () async {
    final acc = s.accounts.first.id;
    final cat = s.categoriesOf(TxnKind.expense).first;
    final now = DateTime.now();
    final last = DateTime(now.year, now.month - 1);
    await s.saveBudget(Budget(id: 'b', categoryId: cat.id, amount: 50000));
    await s.saveTxn(
      Txn(
        id: 'x1',
        kind: TxnKind.expense,
        amount: 30000,
        accountId: acc,
        categoryId: cat.id,
        date: DateTime(last.year, last.month, 10),
      ),
    );
    // Saved while that month was the current one (as when the app opened then).
    await s.recordPlan(now: DateTime(last.year, last.month, 12));
    // Spent later in that month, after it was saved: counted as done.
    await s.saveTxn(
      Txn(
        id: 'x2',
        kind: TxnKind.expense,
        amount: 40000,
        accountId: acc,
        categoryId: cat.id,
        date: DateTime(last.year, last.month, 20),
      ),
    );
    await s.saveBudget(Budget(id: 'b', categoryId: cat.id, amount: 90000));
    final saved = await s.planHistory();
    expect(s.pastBudgetMonths(saved), contains(last));
    final b = s.pastBudget(last, saved);
    expect(b.saved, isTrue);
    final line = b.plan.expenses.firstWhere((x) => x.categoryId == cat.id);
    expect(line.expected, 50000, reason: 'the limit of then, not the one set later');
    expect(line.done, 70000);

    // An earlier month with no saved budget: what happened, with the limit.
    final before = DateTime(now.year, now.month - 2);
    await s.saveTxn(
      Txn(
        id: 'x3',
        kind: TxnKind.expense,
        amount: 10000,
        accountId: acc,
        categoryId: cat.id,
        date: DateTime(before.year, before.month, 5),
      ),
    );
    final old = s.pastBudget(before, saved);
    expect(old.saved, isFalse);
    expect(old.plan.expenses.single.done, 10000);
    expect(old.plan.expenses.single.expected, 90000);
  });

  test('freelance income added from the add button shows in the freelance list', () async {
    final acc = s.accounts.first.id;
    final cat = s.freelanceIncomeCategory!;
    await s.saveTxn(
      Txn(id: 'p1', kind: TxnKind.income, amount: 7000, accountId: acc, categoryId: cat, date: DateTime.now()),
    );
    final r = s.freelanceReceipts.single;
    expect(r.total, 7000);
    expect(r.mine, 7000);
    await s.deleteFreelance(r.id);
    expect(s.txns, isEmpty);
  });

  test('freelance: the first party received the money; my share is taken off what I owe them', () async {
    final bank = s.accounts.first.id;
    await s.saveAccount(
      Account(id: 'cash2', name: 'نقد', type: AccountType.cash, openingBalance: 50000, color: 0xFF000000),
    );
    final cat = s.freelanceIncomeCategory!;
    final start = s.balanceOf(bank);
    // Earlier I kept 10,000 for the office.
    await s.saveFreelance(
      total: 20000,
      accountId: bank,
      incomeCategoryId: cat,
      date: DateTime.now(),
      first: 10000,
      firstName: 'المكتب',
    );
    expect(s.freelanceOwed, 10000);
    // Now the office got 100,000: 30,000 is theirs, 20,000 I paid Khalid in cash, 50,000 is mine.
    await s.saveFreelance(
      total: 100000,
      accountId: bank,
      incomeCategoryId: cat,
      date: DateTime.now(),
      first: 30000,
      firstName: 'المكتب',
      second: 20000,
      secondName: 'خالد',
      secondAccountId: 'cash2',
      receivedByFirst: true,
    );
    expect(s.freelanceOwed, 10000 - 50000 - 20000, reason: 'they now owe me');
    expect(s.balanceOf(bank), start + 20000, reason: 'nothing new reached the bank');
    expect(s.balanceOf('cash2'), 30000);
    expect(s.monthOutlook().freelanceOut, -60000);
    final r = s.freelanceReceipts.firstWhere((x) => x.receivedByFirst);
    expect(r.total, 100000);
    expect(r.mine, 50000);
    expect(r.firstPart, 30000);
    expect(r.secondName, 'خالد');
    expect(s.sumOf(s.txnsInMonth(DateTime.now()), TxnKind.income), 10000 + 50000);
    await s.deleteFreelance(r.id);
    expect(s.freelanceOwed, 10000);
    expect(s.balanceOf('cash2'), 50000);
    expect(s.balanceOf(bank), start + 20000);
  });

  test('old statement rows leave the settings only once the file holds them', () async {
    final row = jsonEncode([StmtRow(DateTime(2026, 11, 1), -4200).toJson()]);
    await s.setPref('stmt_a1', row);
    Future<AppState> reopen() async {
      final x = AppState(s.db);
      await x.load();
      return x;
    }

    // The file cannot be written: the rows stay where they were.
    final keep = StatementStore.dir;
    StatementStore.dir = Directory('${Directory.systemTemp.path}/no-such-folder-${newId()}/x');
    var x = await reopen();
    expect(x.prefs['stmt_a1'], row);
    expect(x.statementOf('a1').single.amount, -4200);

    StatementStore.dir = keep;
    x = await reopen();
    expect(x.prefs['stmt_a1'], isNull);
    expect(File('${StatementStore.dir!.path}/${StatementStore.fileName}').readAsStringSync(), contains('-4200'));
    expect(File('${StatementStore.dir!.path}/${StatementStore.fileName}.tmp').existsSync(), isFalse);
    StatementStore.dir = keep;
  });

  test('statement storage errors preserve saved rows and imports can be retried', () async {
    final acc = s.accounts.first.id;
    final day = DateTime(2026, 11, 10);
    final rows = [StmtRow(day, -5000), StmtRow(day, -5000)];
    expect(await s.addStatement(acc, rows), (2, 0));
    StatementStore.dir = Directory('${statementDir.path}/missing');
    await expectLater(s.addStatement(acc, [StmtRow(day, -1000)]), throwsA(isA<StatementStorageException>()));
    await expectLater(s.clearStatements(acc), throwsA(isA<StatementStorageException>()));
    expect(s.statementOf(acc).map((r) => r.amount), [-5000, -5000]);

    StatementStore.dir = statementDir;
    final results = await Future.wait([
      s.addStatement(acc, [StmtRow(day, -1000)]),
      s.addStatement(acc, [...rows, StmtRow(day, -1000)]),
    ]);
    expect(results, [(1, 0), (0, 3)]);
    final reopened = AppState(s.db);
    await reopened.load();
    expect(reopened.statementOf(acc).map((r) => r.amount), unorderedEquals([-5000, -5000, -1000]));
  });

  test('statement: doubtful matches are only possible, a fee and its VAT tick only for a fee', () async {
    final acc = s.accounts.first.id;
    final cat = s.categoriesOf(TxnKind.expense).first.id;
    final d = DateTime(2026, 11, 10);
    Txn e(String id, int amount, {String note = ''}) =>
        Txn(id: id, kind: TxnKind.expense, amount: amount, accountId: acc, categoryId: cat, date: d, note: note);
    await s.saveTxn(e('a1', 5000));
    await s.saveTxn(e('a2', 5000)); // twice in the app, once in the bank
    await s.saveTxn(e('p115', 11500)); // a purchase, not a fee: 100 + 15 in the bank is only possible
    await s.saveTxn(e('t1', 2300, note: 'رسوم تحويل')); // a fee: 20 + 3 in the bank ticks
    await s.addStatement(acc, [
      StmtRow(d, -5000),
      StmtRow(d, -10000),
      StmtRow(d, -1500),
      StmtRow(d, -2000),
      StmtRow(d, -300),
    ]);
    final c = s.checkStatement(acc);
    expect(c.autoTicked, {'t1'});
    expect(c.possible.map((p) => p.ops.length), [2, 1]);
    expect(c.possible.first.why, contains('أيها'));
  });
}
