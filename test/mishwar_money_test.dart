import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:my_finance/data/db.dart';
import 'package:my_finance/mishwar/finance.dart';
import 'package:my_finance/mishwar/models.dart';
import 'package:my_finance/mishwar/store.dart';
import 'package:my_finance/state/app_state.dart';
import 'package:my_finance/state/freelance.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  setUpAll(() => initializeDateFormatting('ar'));

  late AppState s;
  late MishwarStore m;
  late String cash;
  setUp(() async {
    await databaseFactoryFfi.deleteDatabase(inMemoryDatabasePath);
    final db = await AppDatabase.open(factory: databaseFactoryFfi, path: inMemoryDatabasePath);
    s = AppState(db);
    await s.load();
    m = MishwarStore(db);
    await m.load();
    cash = s.accounts.first.id;
  });

  int balance() => s.balanceOf(cash);

  Trip trip({List<TripSpec>? specs, List<Dest>? dests}) => Trip(
    id: 't1',
    no: 7,
    createdAt: DateTime.now(),
    specs:
        specs ??
        [
          TripSpec(sid: 'a', name: 'سارة', amount: 15000), // paid now
          TripSpec(sid: 'b', name: 'نورة', amount: 15000), // paid now
          TripSpec(sid: 'c', name: 'أحمد', male: true, amount: 10000, paidNow: false),
        ],
    dests: dests ?? [Dest(id: 'd', amount: 50000, fee: 3000)],
  );

  test('arrived: delivery is mine, two specialists paid at once, the rest owed weekly', () async {
    final before = balance();
    final t = trip();
    // 500 collected − 300 to the two paid now − 30 delivery = 170 owed (100 of it Ahmad's).
    expect(t.remaining, 17000);
    final key = await s.recordTrip(t, cash);
    final r = s.freelanceReceipts.firstWhere((x) => x.id == key);
    expect(r.mine, 3000);
    expect(r.firstPart, 17000);
    expect(r.secondPart, 30000);
    expect(r.total, 50000);
    expect(r.secondName, contains('سارة'));
    expect(r.secondName, contains('نورة'));
    expect(s.freelanceWeekly, 'العمل الحر');
    expect(s.freelanceOwed, 17000);
    // Cash: 500 in, 300 out to the specialists.
    expect(balance() - before, 20000);
    // Each specialist's debt is opened and settled.
    for (final n in ['سارة', 'نورة']) {
      final d = s.personDebt(n)!;
      expect(s.remainingOf(d), 0);
    }
    expect(s.personDebt('أحمد'), isNull, reason: 'on the account: inside what is owed weekly');

    // Undo (reopen): everything goes.
    await s.unrecordTrip(t..fin = key);
    expect(s.freelanceReceipts, isEmpty);
    expect(balance(), before);
    expect(s.freelanceOwed, 0);
  });

  test('prepaid customer: the weekly party holds the money, so they owe me', () async {
    final before = balance();
    final t = trip(
      specs: [TripSpec(sid: 'a', name: 'سارة', amount: 15000)],
      dests: [Dest(id: 'd', amount: 40000, prepaid: true, fee: 3000)],
    );
    expect(t.remaining, -18000);
    final key = await s.recordTrip(t, cash);
    expect(s.freelanceOwed, -18000);
    // I paid Sara 150 from my pocket and earned 30: the cash shows −150 + … nothing collected.
    expect(balance() - before, -15000 + 18000 - 18000 + 3000 - 3000);
    await s.unrecordTrip(t..fin = key);
    expect(balance(), before);
    expect(s.freelanceOwed, 0);
  });

  test('the store keeps trips, and the group message counts what was owed before', () async {
    final t = await m.addOrder('0551234567\nمساج\n300 ريال', '');
    expect(m.active, isNotNull);
    expect(t.$2.amount, 30000);
    final tr = m.active!;
    final key = await s.recordTrip(tr, cash);
    await m.finish(tr, previous: 5000, fin: key, accountId: cash);
    expect(m.active, isNull);
    expect(tr.groupMsg, contains('مجموع المتبقي مع المشاوير السابقة'));
    final again = MishwarStore(m.db);
    await again.load();
    expect(again.trips.single.fin, key);
    expect(again.tripOfReceipt(key)?.no, 1);
  });

  test('each specialist\'s preset: paid later, and their price for the services in the order', () async {
    m.services.addAll([Service(id: 's1', name: 'مساج علاجي'), Service(id: 's2', name: 'بدكير', aliases: 'باديكير')]);
    m.specialists.addAll([
      Specialist(id: 'a', name: 'سارة', fee: 9000, prices: {'s1': 12000, 's2': 5000}),
      Specialist(id: 'b', name: 'نورة', fee: 8000, later: true, prices: {'s1': 11000}),
      Specialist(id: 'c', name: 'هند', fee: 7000),
    ]);
    await m.addOrder('0551234567\nمساج علاجي\nباديكير\n500 ريال\nسارة ونورة وهند', '');
    final t = m.active!;
    final by = {for (final x in t.specs) x.name: x};
    expect(by['سارة']!.amount, 17000, reason: 'both services she gives');
    expect(by['سارة']!.paidNow, isTrue);
    expect(by['نورة']!.amount, 11000, reason: 'only the massage is hers');
    expect(by['نورة']!.paidNow, isFalse, reason: 'set to be paid later');
    expect(by['هند']!.amount, 7000, reason: 'no prices set: her usual amount');
  });
}
