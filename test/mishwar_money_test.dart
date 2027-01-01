import 'dart:convert';

import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:my_finance/ui/freelance_screen.dart' show freelancePayMessage, weekTamam;
import 'package:my_finance/data/db.dart';
import 'package:my_finance/data/models.dart';
import 'package:my_finance/mishwar/finance.dart';
import 'package:my_finance/mishwar/geo.dart';
import 'package:my_finance/mishwar/messages.dart';
import 'package:my_finance/mishwar/english.dart'
    show customerMessageEn, defaultCustomerTemplateEn, lengthEn, specialistMessage;
import 'package:my_finance/mishwar/models.dart';
import 'package:my_finance/mishwar/parser.dart';
import 'package:my_finance/mishwar/smart.dart';
import 'package:my_finance/mishwar/store.dart';
import 'package:my_finance/state/app_state.dart';
import 'package:my_finance/state/forecast.dart';
import 'package:my_finance/state/freelance.dart';
import 'package:my_finance/state/reports.dart';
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

  test('the appointment message in English: services with their length, the time, prepaid', () {
    final services = [
      Service(id: 's1', name: 'مساج', en: 'Massage'),
      Service(id: 's2', name: 'حمام مغربي', perPerson: true),
    ];
    final d = Dest(
      id: 'd',
      time: '9:15 مساءً',
      amount: 45000,
      jobs: [
        Job(name: 'مساج', serviceIds: ['s1'], hours: 1.5, sids: ['a']),
        Job(name: 'حمام مغربي', serviceIds: ['s2'], hours: 1, sids: ['b'], people: 2),
      ],
    )..syncJobs();
    final ready = readyDistrictEnglish([
      {'name': 'الروضة', 'aliases': 'روضة', 'en': 'Ar Rawdah Dist.'},
    ]);
    expect(ready[norm('روضة')], 'Ar Rawdah');
    final m = customerMessageEn(defaultCustomerTemplateEn, d, ready[norm('الروضة')]!, services: services);
    expect(m, contains('appointment for: Massage (1.5 hours) + Moroccan bath (2 persons)'));
    expect(m, contains('⏰ Time: 9:15 pm'));
    expect(m, contains('📍 Location: Ar Rawdah district'));
    expect(m, contains('💵 Amount: 450 SAR'));
    expect(m, contains('Payment on arrival'));
    d.prepaid = true;
    final p = customerMessageEn(defaultCustomerTemplateEn, d, 'الروضة', services: services);
    expect(p, contains('💵 Amount: prepaid ✅'));
    expect(p, isNot(contains('Payment on arrival')));
  });

  test('a specialist is changed in place: the newcomer takes their services and own price', () async {
    m.services = [Service(id: 's1', name: 'مساج'), Service(id: 's2', name: 'حمام مغربي')];
    m.specialists = [
      Specialist(id: 'a', name: 'سارة', prices: {'s1': 10000}),
      Specialist(id: 'b', name: 'نورة', prices: {'s2': 8000}),
      Specialist(id: 'e', name: 'هند', prices: {'s2': 9000}, later: true),
    ];
    final d = Dest(
      id: 'd',
      jobs: [
        Job(name: 'مساج', serviceIds: ['s1'], hours: 1, sids: ['a']),
        Job(name: 'حمام مغربي', serviceIds: ['s2'], hours: 1, sids: ['b']),
      ],
    )..syncJobs();
    final t = Trip(id: 't', no: 1, createdAt: DateTime.now(), dests: [d]);
    m.trips.add(t);
    m.addSpecToTrip(t, 'a', save: false);
    m.addSpecToTrip(t, 'b', save: false);
    m.replaceSpecInTrip(t, t.specs.firstWhere((x) => x.sid == 'b'), 'e');
    expect(t.specs.map((x) => x.sid), ['a', 'e']);
    expect(d.jobs[1].sids, ['e']);
    final e = t.specs[1];
    expect(e.amount, 9000);
    expect(e.paidNow, isFalse, reason: 'her preset: paid later');
    expect(e.name, 'هند');
  });

  test('a session fee paid from an account comes off what is owed weekly, and goes with the trip', () async {
    final t = trip()..charges.add(TripCharge(feeId: 'f', name: 'رسوم المنصة', amount: 2000, accountId: cash));
    final before = balance();
    await s.recordTrip(t, cash);
    await s.recordCharges(t);
    expect(s.freelanceOwed, 15000, reason: '170 owed − 20 fee');
    expect(balance() - before, 18000, reason: '500 in, 300 to specialists, 20 fee');
    expect(t.charges.single.txnId, isNotEmpty);
    expect(groupMessage(t), contains('رسوم المنصة 20\nتمام 50'));
    expect(weekMessage(t, previous: 0), 'الأسبوع الجديد = 150');
    await s.unrecordTrip(t);
    expect(s.txns.where((x) => x.note.contains('رسوم المنصة')), isEmpty);
    expect(t.charges.single.txnId, isEmpty);
  });

  test('the arrival message matches the weekly amount after session fees and other freelance costs', () async {
    final at = DateTime(2026, 11, 21, 12);
    final first = trip()..charges.add(TripCharge(feeId: 'f', name: 'رسوم المنصة', amount: 2000, accountId: cash));
    final second = Trip(id: 't2', no: 8, createdAt: at, specs: trip().specs, dests: trip().dests)
      ..charges.add(TripCharge(feeId: 'f', name: 'رسوم المنصة', amount: 1000, accountId: cash));
    m.trips.addAll([first, second]);

    Future<void> arriveAt(Trip t, DateTime time) async {
      final costs = s.tripCostsBefore(t, time);
      final key = await s.recordTrip(t, cash, at: time);
      await s.recordCharges(t, at: time);
      await m.finish(t, weekOf: TripMoney.weekOfMoment, fin: key, accountId: cash, costs: costs, at: time);
    }

    await arriveAt(first, at);
    await s.addFreelanceCost('أكياس', 3500, cash, at.add(const Duration(hours: 1)));
    final next = at.add(const Duration(hours: 2));
    final prior = m.weekBefore(second, TripMoney.weekOfMoment, at: next);
    final costs = s.tripCostsBefore(second, next);
    expect(prior + second.remaining - costs - second.chargesTotal, 27500);

    // The charge was already saved, but finishing this trip must only deduct it once.
    await s.recordCharges(second, at: next.subtract(const Duration(minutes: 1)));
    expect(s.tripCostsBefore(second, next), costs);
    await arriveAt(second, next);
    expect(second.weekMsg, '115\n+160\n= 275');
    expect(s.freelanceOwed, 27500);
    expect(second.doneAt, next);
    expect(m.weekTrips(TripMoney.weekOfMoment(next)).sessions, 2);
    expect(s.tripWeekMessage(m, second), second.weekMsg);

    await s.unrecordTrip(first);
    await m.deleteTrip(first);
    expect(s.tripWeekMessage(m, second), '-35\n+160\n= 125');
    expect(s.freelanceOwed, 12500);
  });

  test('repricing an open trip uses the new district price and keeps completed trips intact', () {
    final district = District(id: 'district', tier: 0);
    m.districts.add(district);
    m.tierPrices = [3000, 5000, 7000];
    final open = trip(
      dests: [Dest(id: 'open', amount: 50000, fee: 3000, districtId: district.id)],
    );
    final finished = trip(
      dests: [Dest(id: 'finished', amount: 50000, fee: 3000, districtId: district.id)],
    )..done = true;
    district.tier = 2;
    m.refreshDistrictFees(open);
    m.refreshDistrictFees(finished);
    expect(open.fees, 7000);
    expect(open.remaining, 13000);
    expect(finished.fees, 3000);
  });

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
    expect(r.secondName, 'مختصين', reason: 'the specialists are one account in the records');
    expect(s.freelanceWeekly, 'العمل الحر');
    expect(s.freelanceOwed, 17000);
    // Cash: 500 in, 300 out to the specialists.
    expect(balance() - before, 20000);
    // Their debt is opened and settled.
    expect(s.remainingOf(s.personDebt('مختصين')!), 0);
    expect(s.personDebt('أحمد'), isNull, reason: 'on the account: inside what is owed weekly');

    // Undo (reopen): everything goes.
    await s.unrecordTrip(t..fin = key);
    expect(s.freelanceReceipts, isEmpty);
    expect(balance(), before);
    expect(s.freelanceOwed, 0);
  });

  test('«وصلت» pressed again after being cut short records the trip once', () async {
    final before = balance();
    final t = trip();
    final key = TripMoney.tripReceiptKey(t);
    // The app closed after the first record of an earlier press: only the income is there.
    await s.saveTxn(
      Txn(
        id: 'fl-${key}0a0b0c',
        kind: TxnKind.income,
        amount: 3000,
        accountId: cash,
        categoryId: s.freelanceIncomeCategory,
        date: DateTime.now(),
      ),
    );
    // Pressed again, even twice, from another account for the specialists.
    final pocket = Account(id: 'pocket', name: 'جيبي', type: AccountType.cash, openingBalance: 0, color: 0);
    await s.saveAccount(pocket);
    final other = pocket.id;
    await s.recordTrip(t, cash, payAccountId: other);
    expect(await s.recordTrip(t, cash, payAccountId: other), startsWith(key));
    final r = s.freelanceReceipts.where((x) => x.id.startsWith(key)).toList();
    expect(r, hasLength(1));
    expect((r.single.mine, r.single.firstPart, r.single.secondPart), (3000, 17000, 30000));
    expect(s.freelanceOwed, 17000);
    expect(s.remainingOf(s.personDebt('مختصين')!), 0);
    // Cash: 500 in; the 300 for the specialists came from the other account.
    expect(balance() - before, 50000);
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
    await m.finish(tr, weekOf: TripMoney.weekOfMoment, fin: key, accountId: cash);
    expect(m.active, isNull);
    expect(tr.weekMsg, contains('='));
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

  test('it learns from what was corrected after reading', () async {
    m.specialists.add(Specialist(id: 'a', name: 'سارة'));
    m.districts.add(District(id: 'd', name: 'الملقا'));
    final before = m.parse('0551234567\nسوسو\nتنظيف عميق\n300 ريال\nحي ملقا', '');
    expect(before.specIds, isEmpty);
    expect((before.districtId, before.districtGuess), ('', 'ملقا'));
    final after = ParsedOrder.fromJson(before.toJson())
      ..specIds = ['a']
      ..districtId = 'd';
    expect(before.services, 'تنظيف عميق', reason: 'a known word');
    final learnt = m.learn(before, after);
    expect(learnt, ['«ملقا» = الملقا', '«سوسو» = سارة']);
    // Next time the same wording is read by itself.
    final again = m.parse('0551234567\nسوسو\nمساج\n300 ريال\nحي ملقا', '');
    expect(again.specIds, ['a']);
    expect(again.districtId, 'd');
    expect(m.learn(again, ParsedOrder.fromJson(again.toJson())), isEmpty, reason: 'nothing corrected');

    // A service the reading didn't know, typed as the message's own line.
    final b2 = m.parse('0551234567\nجلسة لومي\n200 ريال\nسارة', '');
    expect(b2.services, isEmpty);
    final a2 = ParsedOrder.fromJson(b2.toJson())..services = 'جلسة لومي';
    expect(m.learn(b2, a2), ['خدمة «جلسة لومي»']);
    expect(m.parse('0551234567\nجلسة لومي\n200 ريال', '').services, 'جلسة لومي');
  });

  test('round of 21 Nov: lengths, per person, unassigned specialist, numbering', () async {
    // The length is not repeated in the service's name; the customer reads «1.5 ساعة».
    expect(withoutHours('مساج تايلندي لمدة ساعة ونصف'), 'مساج تايلندي');
    expect(withoutHours('مساج ساعتين'), 'مساج');
    expect(withoutHours('حمام مغربي'), 'حمام مغربي');
    final p = parseOrder('0551234567\nمساج تايلندي لمدة ساعة ونصف\n300 ريال', '');
    expect(p.services, 'مساج تايلندي');
    expect(p.hours, 1.5);
    expect(
      customerMessage('{الخدمة}', Dest(id: 'x', services: p.services, hours: p.hours), ''),
      'مساج تايلندي (ساعة ونصف)',
    );
    // «بعد ساعة»: a clock time, and not a length.
    final q = parseOrder('مساج\nبعد ساعة\n300 ريال', '', now: DateTime(2026, 11, 21, 20, 12));
    expect(q.time, '9:15 مساءً');
    expect(q.hours, 0);

    // A service counted per person: «1 person», and no hours in the price.
    m.services = [
      Service(id: 's1', name: 'مساج'),
      Service(id: 's2', name: 'حمام مغربي', en: 'Moroccan bath', perPerson: true),
    ];
    final sara = Specialist(id: 'a', name: 'سارة', prices: {'s1': 10000, 's2': 8000});
    final noura = Specialist(id: 'b', name: 'نورة', prices: {'s1': 10000, 's2': 8000});
    final ahmad = Specialist(id: 'c', name: 'أحمد', male: true, prices: {'s1': 10000});
    m.specialists = [sara, noura, ahmad];
    final d = Dest(
      id: 'd',
      jobs: [
        Job(name: 'مساج', serviceIds: ['s1'], hours: 2, sids: ['a']),
        Job(name: 'حمام مغربي', serviceIds: ['s2'], hours: 1, sids: ['b']),
      ],
    )..syncJobs();
    final t = Trip(id: 't', no: 1, createdAt: DateTime.now(), dests: [d]);
    m.trips.add(t);
    m.addSpecToTrip(t, 'a', save: false);
    m.addSpecToTrip(t, 'b', save: false);
    m.addSpecToTrip(t, 'c', save: false);
    expect(t.specs.map((x) => x.amount), [20000, 8000, 0], reason: 'Ahmad gives none of the services');
    expect(m.specialistMsg(t, t.specs[1]), 'Moroccan bath (1 person)');
    expect(customerMessage('{الخدمة}', d, '', services: m.services), 'مساج (ساعتان) + حمام مغربي');
    // The same service for two, an hour each: said once, «لشخصين», no «1 hour».
    final two = Dest(
      id: 'two',
      jobs: [
        Job(name: 'مساج', serviceIds: ['s1'], hours: 1, sids: ['a']),
        Job(name: 'مساج', serviceIds: ['s1'], hours: 1, sids: ['b']),
        Job(name: 'مساج', serviceIds: ['s1'], hours: 0.75, sids: ['b']),
      ],
    )..syncJobs();
    expect(customerMessage('{الخدمة}', two, '', services: m.services), 'مساج لشخصين + مساج (45 دقيقة)');
    expect(lengthAr(2.5), 'ساعتان ونصف');
    final longer = Dest(
      id: 'longer',
      jobs: [
        Job(name: 'مساج', serviceIds: ['s1'], hours: 1.5, sids: ['a']),
        Job(name: 'مساج', serviceIds: ['s1'], hours: 1.5, sids: ['b']),
      ],
    )..syncJobs();
    expect(customerMessage('{الخدمة}', longer, '', services: m.services), 'مساج لشخصين (ساعة ونصف لكل شخص)');
    // Counted per person: the box is people; one is not said, two or more are.
    final bath = Dest(
      id: 'bath',
      jobs: [
        Job(name: 'حمام مغربي', serviceIds: ['s2'], hours: 0.75, sids: ['b'], people: 2),
        Job(name: 'مساج', serviceIds: ['s1'], hours: 1, sids: ['a']),
      ],
    )..syncJobs();
    expect(customerMessage('{الخدمة}', bath, '', services: m.services), 'حمام مغربي لشخصين + مساج');
    expect(lengthEn(1, true, people: 2), '2 persons');
    expect(lengthEn(1, true), '1 person');
    expect(lengthAr(3), '3 ساعات');
    // Counted per person this time, though the service is by the hour.
    final once = Job(name: 'مساج', serviceIds: ['s1'], hours: 2, sids: ['a'], per: 'person');
    expect(jobPerPerson(once, m.services), isTrue);
    expect(jobPerPerson(Job.fromJson(once.toJson()), m.services), isTrue);

    // Numbered in the day; a deleted trip moves the later ones up.
    final now = DateTime.now();
    final a = Trip(id: 'a', no: 0, createdAt: now.subtract(const Duration(minutes: 30)));
    final b = Trip(id: 'b', no: 0, createdAt: now.subtract(const Duration(minutes: 20)));
    m.trips
      ..clear()
      ..addAll([b, a]);
    m.renumber();
    expect((a.no, b.no), (1, 2));
    await m.deleteTrip(a);
    expect(b.no, 1);
  });

  test('set off from the home of the last specialist taken back from the trip before', () {
    m.specialists.addAll([
      Specialist(id: 'a', name: 'سارة', loc: const LatLng(24.70, 46.70)),
      Specialist(id: 'b', name: 'نورة', loc: const LatLng(24.71, 46.70)),
      Specialist(id: 'c', name: 'هند', loc: const LatLng(24.80, 46.70)),
    ]);
    final prev = Trip(
      id: 'p',
      no: 1,
      createdAt: DateTime(2026, 11, 21, 15),
      specs: [
        TripSpec(sid: 'a', name: 'سارة'),
        TripSpec(sid: 'b', name: 'نورة'),
        TripSpec(sid: 'c', name: 'هند'),
      ],
      dests: [Dest(id: 'd', loc: const LatLng(24.70, 46.70))],
    );
    final t = Trip(
      id: 'n',
      no: 2,
      createdAt: DateTime(2026, 11, 21, 17),
      specs: [TripSpec(sid: 'a', name: 'سارة')],
    );
    m.trips.addAll([prev, t]);
    expect(m.previousTrip(t)?.id, 'p');
    final drop = m.lastDrop(t, prev)!;
    expect(drop.$1.name, 'هند', reason: 'Noura is nearer the customer, so Hind is the last one home');
    m.startFrom(t, drop.$2, 'موقع هند', fromTrip: prev.id, dropsDone: true);
    expect(m.dropsFirst(t), isEmpty, reason: 'the others were taken home before');
    expect(m.carried(t), {'a'}, reason: 'Sara is still with me');
    expect(Trip.fromJson(t.toJson()).dropsDone, isTrue);
  });

  test('service sections: put in order and renamed, the services follow', () {
    m.services
      ..clear()
      ..addAll([
        Service(id: '1', name: 'مساج', category: 'مساج'),
        Service(id: '2', name: 'بدكير', category: 'أظافر'),
        Service(id: '3', name: 'حجامة'),
        Service(id: '4', name: 'مساج حار', category: 'مساج'),
      ]);
    m.orderSections(['أظافر', 'مساج']);
    expect([for (final x in m.services) x.id], ['2', '1', '4', '3']);
    m.renameSection('أظافر', 'العناية بالأظافر');
    expect(m.services.first.category, 'العناية بالأظافر');
    m.renameSection('العناية بالأظافر', 'مساج');
    expect([for (final x in m.services) x.category], ['مساج', 'مساج', 'مساج', '']);
  });

  test('suggestions: the one named in the message on top, then the ones I choose most', () {
    m.specialists.addAll([
      Specialist(id: 'a', name: 'سارة'),
      Specialist(id: 'b', name: 'نورة'),
      Specialist(id: 'c', name: 'هند'),
    ]);
    for (var k = 0; k < 3; k++) {
      m.trips.add(
        Trip(
          id: 'h$k',
          no: k + 1,
          createdAt: DateTime(2026, 11, 1),
          specs: [TripSpec(sid: 'c', name: 'هند')],
        ),
      );
    }
    m.trips.add(
      Trip(
        id: 'h9',
        no: 9,
        createdAt: DateTime(2026, 11, 2),
        specs: [TripSpec(sid: 'b', name: 'نورة')],
      ),
    );
    final p = ParsedOrder()..specIds.add('a');
    expect(
      [
        for (final x in m.suggested(p, first: {'a'})) x.id,
      ],
      ['a', 'c', 'b'],
    );
  });

  test('a specialist with me is left off the route and has no pickup', () async {
    m.specialists.addAll([
      Specialist(id: 'a', name: 'سارة', loc: const LatLng(24.70, 46.70)),
      Specialist(id: 'b', name: 'نورة', loc: const LatLng(24.71, 46.70)),
    ]);
    final t = Trip(
      id: 'w',
      no: 1,
      createdAt: DateTime.now(),
      specs: [
        TripSpec(sid: 'a', name: 'سارة', pickup: DateTime.now()),
        TripSpec(sid: 'b', name: 'نورة'),
      ],
      dests: [Dest(id: 'd', time: '10:00', loc: const LatLng(24.80, 46.70))],
    );
    m.trips.add(t);
    final before = m.pickupSig(t);
    await m.setWithMe(t, t.specs.firstWhere((x) => x.sid == 'a'), true);
    expect(m.carried(t), {'a'});
    final sara = t.specs.firstWhere((x) => x.sid == 'a');
    expect(sara.pickup, isNull);
    expect(m.drivePoints(t, t.dests.single, null), [const LatLng(24.71, 46.70), const LatLng(24.80, 46.70)]);
    expect(m.route(t).$1, isNot(contains('24.700000,46.700000')));
    expect(m.pickupSig(t), isNot(before), reason: 'the pickups are worked out again');
    expect(TripSpec.fromJson(sara.toJson()).withMe, isTrue);
  });

  test('the specialists paid from cash while the session money went to the bank', () async {
    await s.saveAccount(Account(id: 'bk', name: 'البنك', type: AccountType.bank, openingBalance: 0, color: 0));
    final before = balance();
    await s.recordTrip(trip(), 'bk', payAccountId: cash);
    expect(s.balanceOf('bk'), 50000, reason: 'the 500 came to the bank');
    expect(balance() - before, -30000, reason: 'the two paid now, from cash');
  });

  test('the manual arrival message uses the selected specialist (no minutes by default)', () {
    final specialist = TripSpec(sid: 'b', name: 'نورة');
    expect(m.approachMsg(specialist), "I'm almost there, please be ready 🚗");
    m.setApproach(minutes: 5, template: 'Hi {الاسم}, I am {الدقائق} minutes away');
    expect(m.approachMsg(specialist), 'Hi نورة, I am 5 minutes away');
  });

  test('moving the first pickup by hand moves the time to leave too', () {
    final at = DateTime(2026, 11, 26, 20);
    final t = Trip(
      id: 'sh',
      no: 1,
      createdAt: DateTime.now(),
      specs: [
        TripSpec(sid: 'a', name: 'سارة')..pickup = at,
        TripSpec(sid: 'b', name: 'نورة')..pickup = at.add(const Duration(minutes: 15)),
      ],
    )..leaveAt = at.subtract(const Duration(minutes: 20));
    m.trips.add(t);
    m.shiftPickup(t.specs.first, 10);
    expect(t.leaveAt, at.subtract(const Duration(minutes: 10)));
    m.shiftPickup(t.specs.last, 5);
    expect(t.leaveAt, at.subtract(const Duration(minutes: 10)), reason: 'not the first pickup');
  });

  test('التصحيحات التلقائية: a corrected time teaches the word before it, and the message is an example', () {
    const msg = '0551234567\nمساج\nالتوقيت المطلوب 9\nالمبلغ 300';
    final before = m.parse(msg, '')..raw = msg;
    expect(before.time, '');
    expect(before.notes, contains('التوقيت'));
    final after = ParsedOrder.fromJson(before.toJson())..time = '9 مساءً';
    final learnt = m.learn(before, after);
    expect(learnt, contains('«التوقيت المطلوب» = الوقت'));
    expect(m.examples.single.answer['time'], '21:00');
    expect(m.examples.single.answer['amount'], '300');

    // The next message with the same words: read by the learnt word, not left in the notes.
    final next = m.parse('0551234567\nمساج\nالتوقيت المطلوب 10', '');
    expect(next.time, '10 مساءً');
    expect(next.notes, isNot(contains('التوقيت')));
    expect(m.rules.single.used, 1);
    // Turned off: not used.
    m.rules.single.on = false;
    expect(m.parse('0551234567\nمساج\nالتوقيت المطلوب 8', '').time, '');

    // The smart reading sees the example before a message like it.
    expect(m.examplesFor('مساج التوقيت المطلوب 7').single.id, m.examples.single.id);
    expect(smartPrompt('x', examples: m.examplesFor('مساج التوقيت')), contains('"time":"21:00"'));
  });

  test('copy: prices only changes the prices of the services each already gives', () {
    final a = Specialist(id: 'a', name: 'A', prices: {'s1': 10000, 's2': 8000});
    final b = Specialist(id: 'b', name: 'B', prices: {'s1': 9000});
    final c = Specialist(id: 'c', name: 'C', prices: {'s1': 9000});
    m.specialists = [a, b, c];
    m.copyPrices(a, [b], pricesOnly: true);
    expect(b.prices, {'s1': 10000});
    m.copyPrices(a, [c]);
    expect(c.prices, {'s1': 10000, 's2': 8000});
  });

  test('specialist message: the same service as long said once', () {
    m.services = [Service(id: 's1', name: 'مساج', en: 'Massage')];
    final d = Dest(
      id: 'm2',
      jobs: [
        Job(name: 'مساج', serviceIds: ['s1'], hours: 1, sids: ['a']),
        Job(name: 'مساج', serviceIds: ['s1'], hours: 1, sids: ['a']),
        Job(name: 'مساج', serviceIds: ['s1'], hours: 1.5, sids: ['a']),
      ],
    )..syncJobs();
    final t = Trip(
      id: 'm2t',
      no: 1,
      createdAt: DateTime.now(),
      dests: [d],
      specs: [TripSpec(sid: 'a', name: 'A')],
    );
    expect(
      specialistMessage(t, t.specs.single, m.services),
      'Massage for 2 persons (1 hour each)\nMassage (1.5 hours)',
    );
  });

  test('prepaid with every specialist on the account: «وصلت» moves no money in any account', () async {
    final t = trip(
      specs: [TripSpec(sid: 'c', name: 'أحمد', male: true, amount: 10000, paidNow: false)],
      dests: [Dest(id: 'd', amount: 50000, fee: 3000, prepaid: true)],
    );
    expect((t.collected, t.paidNow), (0, 0));
    final before = balance();
    await s.recordTrip(t, cash);
    expect(balance(), before, reason: 'no account is asked: nothing came in or went out');
    expect(s.freelanceOwed, -3000, reason: 'my fee comes off what they owe');
  });

  test('specialists home then the next trip: one route, those going on stay in the car', () {
    const d1 = LatLng(21.50, 39.20), d2 = LatLng(21.60, 39.10);
    const a = LatLng(21.51, 39.21), b = LatLng(21.52, 39.22), c = LatLng(21.58, 39.12);
    final t = trip(
      specs: [
        TripSpec(sid: 'a', name: 'سارة', from: a),
        TripSpec(sid: 'b', name: 'نورة', from: b),
      ],
      dests: [Dest(id: 'd', amount: 50000, loc: d1)],
    );
    final next = Trip(
      id: 't2',
      no: 8,
      createdAt: DateTime.now(),
      specs: [
        TripSpec(sid: 'b', name: 'نورة', from: b),
        TripSpec(sid: 'c', name: 'ليلى', from: c),
      ],
      dests: [Dest(id: 'e', amount: 50000, loc: d2)],
    );
    expect(m.returnThenNext(t, next).map((p) => p.text), [d1.text, a.text, c.text, d2.text]);
  });

  test('correcting a reopened trip keeps the session times and replaces the receipt on the original day', () async {
    final start = DateTime(2026, 11, 21, 12);
    final end = start.add(const Duration(hours: 1));
    final due = start.subtract(const Duration(minutes: 10));
    final t = trip()
      ..returned = true
      ..kmReturn = 5;
    m.trips.add(t);
    const bank = 'corrected-trip-bank';
    await s.saveAccount(Account(id: bank, name: 'البنك', type: AccountType.bank, openingBalance: 0, color: 0));
    final original = await s.recordTrip(t, cash, at: start, payAccountId: bank);
    await m.finish(t, weekOf: TripMoney.weekOfMoment, fin: original, accountId: cash, at: start);
    t.sessionEnd = end;
    t.dueAt = due;

    await s.reopenTrip(m, t);
    expect(t.payAccountId, bank, reason: 'legacy trips recover the account from the old payment');
    expect(Trip.fromJson(t.toJson()).payAccountId, bank);
    // Leaving without saving loses nothing: the old record stays until the save.
    expect(s.freelanceReceipts.single.id, original);
    expect(TripMoney.isReopened(t), isTrue);
    t.specs[0] = TripSpec(sid: 'replacement', name: 'ليلى', amount: 12000);

    await s.unrecordTrip(t); // as «حفظ التعديلات» does, once the accounts are picked
    final corrected = await s.recordTrip(t, bank, at: t.doneAt, payAccountId: cash);
    await m.finish(
      t,
      weekOf: TripMoney.weekOfMoment,
      fin: corrected,
      accountId: bank,
      payAccountId: cash,
      keepSessionTimes: true,
    );

    // The arrival stays; the lateness follows the (possibly corrected) appointment.
    expect((t.doneAt, t.sessionEnd, t.dueAt), (start, end, MishwarStore.dueOf(t, start)));
    expect((t.returned, t.kmReturn), (true, 5.0));
    expect(t.inSession, isFalse);
    expect(t.groupMsg, contains('ليلى 120'));
    expect(t.accountId, bank);
    expect(t.payAccountId, cash);
    expect(s.freelanceReceipts.single.id, corrected);
    expect(s.freelanceReceipts.single.secondPart, 27000);
    final receipt = s.txns.singleWhere((txn) => txn.id == 'fl-$corrected');
    expect(receipt.accountId, bank);
    expect(receipt.date, freelanceWorkDay(start));
  });

  test('a corrected appointment of a reopened trip moves its lateness, not its arrival', () async {
    final arrived = DateTime(2026, 11, 21, 18, 40);
    final t = trip()..dests.first.time = '6:00 مساءً';
    m.trips.add(t);
    await m.finish(t, weekOf: TripMoney.weekOfMoment, fin: 'k', accountId: cash, at: arrived);
    expect(t.arriveLate, 40);
    await m.reopen(t);
    expect(t.fin, 'k', reason: 'the record stays until the edit is saved');
    t.dests.first.time = '6:30 مساءً';
    await m.finish(t, weekOf: TripMoney.weekOfMoment, fin: 'k', accountId: cash, keepSessionTimes: true);
    expect((t.doneAt, t.arriveLate), (arrived, 10));
  });

  test('before «وصلت»: a specialist with no amount, a price unlike the settings, missing details', () {
    final t = trip(
      specs: [
        TripSpec(sid: 'a', name: 'سارة', amount: 0),
        TripSpec(sid: 'zz', name: 'غريب', amount: 5000),
      ],
      dests: [Dest(id: 'd', amount: 1000, fee: 3000)],
    );
    final issues = m.tripIssues(t);
    expect(issues, contains('سارة بلا مبلغ.'));
    expect(issues, contains('غريب غير مسجل في قائمة المختصين.'));
    expect(issues.any((x) => x.startsWith('المختصون والمندوب')), isTrue);
    expect(issues, contains('الحي غير محدد، فلا سعر للمندوب.'));
    expect(issues, contains('رقم جوال العميل غير موجود.'));
    expect(issues, contains('موقع العميل غير محدد.'));
    expect(issues, contains('موعد الوصول غير محدد.'));

    // A registered specialist: their amount is checked against their price for the service.
    m.specialists.add(Specialist(id: 'p', name: 'نورة', prices: {'s1': 12000}));
    final u = trip(
      specs: [TripSpec(sid: 'p', name: 'نورة', amount: 15000)],
      dests: [
        Dest(id: 'd', amount: 50000, fee: 3000, serviceIds: ['s1'], hours: 1),
      ],
    );
    expect(m.tripIssues(u).where((x) => x.startsWith('مبلغ نورة')).single, contains('120'));
    u.specs.single.amount = 12000;
    expect(m.tripIssues(u).where((x) => x.contains('نورة')), isEmpty);
  });

  test('leaving a reopened trip without saving puts it back as it was', () async {
    final arrived = DateTime(2026, 11, 21, 18, 40);
    final t = trip()..dests.first.time = '6:00 مساءً';
    m.trips.add(t);
    await m.finish(t, weekOf: TripMoney.weekOfMoment, fin: 'k', accountId: cash, at: arrived);
    final before = jsonEncode(t.toJson());
    await m.reopen(t);
    expect((t.done, t.editChanged), (false, false));
    t.doneAt = arrived.add(const Duration(minutes: 5));
    t.accountId = 'other';
    expect(t.editChanged, isTrue);
    final back = (await m.cancelEdit(t))!;
    expect(jsonEncode(back.toJson()), before);
    expect(m.trips.single, same(back));
    expect((back.done, back.doneAt, back.accountId, back.fin), (true, arrived, cash, 'k'));
    // Saved: the copy kept for editing goes.
    await m.reopen(back);
    await m.finish(back, weekOf: TripMoney.weekOfMoment, fin: 'k', accountId: cash, keepSessionTimes: true);
    expect(back.reopenedFrom, isNull);
  });

  test('a reopened trip that arrives again starts a new session, not an ended one', () async {
    final t = trip();
    m.trips.add(t);
    await m.finish(t, weekOf: TripMoney.weekOfMoment, fin: 'k', accountId: cash);
    await m.endSession(t, at: DateTime.now().subtract(const Duration(minutes: 1)));
    expect(t.sessionEnd, isNotNull);
    await m.reopen(t);
    await m.finish(t, weekOf: TripMoney.weekOfMoment, fin: 'k2', accountId: cash);
    expect(t.sessionEnd, isNull, reason: 'ended only by «انتهت الجلسة»');
    expect(t.returned, isFalse);
  });

  test('«الاصالة» takes in the area he drew around the stadium, once, and answers to «الأصيل»', () {
    m.districts.add(
      District(
        id: 'as',
        name: 'الاصالة',
        polyText: '21.77416,39.17401\n21.7658,39.1499\n21.78552,39.13473\n21.78779,39.15109',
      ),
    );
    const stadium = LatLng(21.7540036, 39.169498);
    expect(districtAt(stadium, m.districts), isNull);
    m.fixDistricts();
    expect(districtAt(stadium, m.districts)?.name, 'الاصالة');
    expect(districtAt(const LatLng(21.78, 39.145), m.districts)?.name, 'الاصالة', reason: 'its old part stays');
    expect(m.districts.single.names, contains('الأصيل'));
    m.districts.single.polyText = '';
    m.fixDistricts();
    expect(m.districts.single.polyText, '', reason: 'done once: a later change of his stays');
  });

  test('«الاصالة» and «الأصالة» become one district, and their trips follow it', () {
    m.districts.addAll([
      District(id: 'a1', name: 'الاصالة', polyText: '21.7,39.1\n21.71,39.1\n21.71,39.11'),
      District(id: 'a2', name: 'الأصالة', tier: 0),
    ]);
    final t = trip(
      dests: [Dest(id: 'd', districtId: 'a1')],
    );
    m.trips.add(t);
    m.fixDistricts();
    expect(m.districts.single.id, 'a2', reason: 'the priced one stays');
    expect(t.dests.single.districtId, 'a2');
    expect(m.districts.single.polyText, MishwarStore.asalahBoundary);
    expect(m.districts.single.names, containsAll(['الأصالة', 'الاصالة', 'الأصيل']));
    expect(districtAt(const LatLng(21.7540036, 39.169498), m.districts)?.id, 'a2');
  });

  test('the fixed extra can be taken off one trip, and the week counts only the trips with it', () {
    m.setRates(const TripRates(extraHour: 100, bonus: 5000));
    final a = trip(), b = trip();
    a.rates = m.rates;
    b.rates = m.rates;
    m.setTripBonus(b, false);
    expect(b.rates.bonus, 0);
    expect(b.rates.extraHour, 100);
    expect(b.owed, b.remaining, reason: 'nothing kept back for this trip');
    m.trips.add(b);
    m.setRates(const TripRates(extraHour: 200, bonus: 5000));
    expect(b.rates.bonus, 0, reason: 'a new price keeps it off');
    expect(b.rates.extraHour, 200);
    m.setTripBonus(b, true);
    expect(b.rates.bonus, 5000);
  });

  test('a specialist asked for a service they don\'t give: a warning, and «تعرفها» adds it', () {
    m.services
      ..add(Service(id: 'm', name: 'مساج'))
      ..add(Service(id: 'h', name: 'حمام مغربي'));
    final sara = Specialist(id: 'sa', name: 'سارة', prices: {'m': 10000});
    final new_ = Specialist(id: 'nw', name: 'نورة');
    m.specialists.addAll([sara, new_]);
    m.categoryPrices['ff'] = {'h': 9000};
    final asked = [
      (sids: ['sa', 'nw'], serviceIds: ['m', 'h']),
    ];
    expect(m.unskilled(asked), ['سارة غير مختصة في حمام مغربي']);
    m.teach(sara, m.unskilledOf(asked).single.no);
    expect(sara.prices, {'m': 10000, 'h': 9000});
    expect(m.unskilled(asked), isEmpty);
  });

  test('part of the cash in another account: a transfer to it, undone with the trip', () async {
    await s.saveAccount(Account(id: 'bank2', name: 'الراجحي', type: AccountType.bank, openingBalance: 0, color: 0));
    final bank = s.accounts.firstWhere((a) => a.id == 'bank2');
    final t = trip()
      ..split = 20000
      ..splitAccountId = bank.id;
    final (c0, b0) = (balance(), s.balanceOf(bank.id));
    await s.recordTrip(t, cash);
    await s.recordSplit(t, cash);
    expect(t.splitTxnId, isNotEmpty);
    expect(s.balanceOf(bank.id) - b0, 20000);
    expect(balance() - c0, 0, reason: '500 in, 300 to specialists, 200 of it in the other account');
    expect(Trip.fromJson(t.toJson()).split, 20000);
    await s.unrecordTrip(t);
    expect(s.balanceOf(bank.id), b0);
    expect(t.splitTxnId, isEmpty);
  });

  test('a receipt typed by hand: its hour kept, its weekly part in the running total and the next trip', () async {
    final now = DateTime.now();
    final at = DateTime(now.year, now.month, now.day, 14, 30);
    final key = await s.saveFreelance(
      total: 50000,
      accountId: cash,
      incomeCategoryId: s.freelanceIncomeCategory!,
      date: at,
      first: 20000,
      firstName: s.tripWeeklyName,
    );
    final r = s.freelanceReceipts.firstWhere((x) => x.id == key);
    expect(r.when, at);
    expect(s.weeklyPartOf(r), 20000);
    final later = at.add(const Duration(minutes: 1));
    expect(s.weekRunningBefore(m, later), 20000);
    expect(s.weekRunningBefore(m, later, except: key), 0);
    expect(weekAddMessage(0, 20000), 'الأسبوع الجديد = 200');
    expect(weekAddMessage(90000, 12000), '900\n+120\n= 1020');
    expect(s.tripCostsBefore(trip(), later), -20000, reason: 'the next trip counts it');
  });

  test('a customer whose spot is only approximate: the route stops before them, their link opened as it is', () {
    final t = trip(
      dests: [
        Dest(
          id: 'd',
          locRaw: 'https://maps.app.goo.gl/xEiHs4E4Ri2R37Z6A',
          loc: const LatLng(21.4966, 39.2505, approx: true),
        ),
      ],
    );
    final (url, missing) = m.route(t);
    expect(url, isNot(contains('21.4966')));
    expect(missing, isNot(contains('العميل')), reason: 'not missing: opened from its link');
    expect(m.approxDests(t).single.id, 'd');
    // The way back to the session, and the route on to this trip as the next one.
    expect(m.destUrl(t.dests.single), 'https://maps.app.goo.gl/xEiHs4E4Ri2R37Z6A');
    expect(m.returnThenNext(trip(), t).map((p) => p.text), isNot(contains(t.dests.single.loc!.text)));
    // An exact spot still opens as directions.
    final exact = Dest(id: 'e', locRaw: 'https://maps.app.goo.gl/x', loc: const LatLng(21.5, 39.2));
    expect(m.destUrl(exact), contains('destination=21.5'));
    expect(m.destUrl(Dest(id: 'n')), isEmpty);
  });

  test('specialists paid now from a bank account: a transfer fee for each, gone with the trip', () async {
    await s.saveAccount(Account(id: 'bank3', name: 'الأهلي', type: AccountType.bank, openingBalance: 0, color: 0));
    final t = trip();
    final b0 = s.balanceOf('bank3');
    t.fin = await s.recordTrip(t, cash, payAccountId: 'bank3');
    final fees = s.txns.where((x) => x.id.startsWith('fee-pay-') && x.accountId == 'bank3').toList();
    expect(fees.single.amount, 116, reason: 'two specialists of 150: 0.58 each');
    expect(b0 - s.balanceOf('bank3'), 30000 + 116);
    await s.unrecordTrip(t);
    expect(s.txns.where((x) => x.id.startsWith('fee-pay-')), isEmpty);
    // From cash: no fee.
    await s.recordTrip(trip(), cash);
    expect(s.txns.where((x) => x.id.startsWith('fee-pay-')), isEmpty);
  });

  test('specialists paid part cash, part by transfer: each account pays its part, a fee per transfer', () async {
    await s.saveAccount(Account(id: 'bank4', name: 'الأهلي', type: AccountType.bank, openingBalance: 0, color: 0));
    final debts0 = s.debts.length;
    final c0 = s.balanceOf(cash);
    // What the trip leaves in cash with everything paid in cash.
    final plain = trip();
    plain.fin = await s.recordTrip(plain, cash);
    final allCash = s.balanceOf(cash) - c0;
    final owed = s.freelanceOwed;
    await s.unrecordTrip(plain);
    expect(s.balanceOf(cash), c0);

    final t = trip();
    t.specs[0].sent = 10000; // of 150
    t.sentAccountId = 'bank4';
    final back = Trip.fromJson(t.toJson());
    expect((back.sentNow, back.sentAccountId), (10000, 'bank4'));
    t.fin = await s.recordTrip(t, cash, payAccountId: cash);
    expect(s.balanceOf('bank4'), -10000 - 58);
    expect(s.balanceOf(cash) - c0, allCash + 10000);
    expect(s.freelanceOwed, owed, reason: 'the weekly party is not touched');
    final r = s.freelanceReceipts.firstWhere((x) => x.id == t.fin);
    expect(r.secondPart, 30000);
    expect(r.secondAccountId, cash, reason: 'the main payment, not the transferred part');
    expect(r.secondPays, hasLength(2));
    t.done = true;
    expect(s.tripMismatches([t]), isEmpty);
    expect(TripMoney.accountsOf(t), contains('bank4'));
    // The whole of it goes with the trip.
    await s.unrecordTrip(t);
    expect(s.balanceOf('bank4'), 0);
    expect(s.balanceOf(cash), c0);
    expect(s.debts.length, debts0);
    expect(s.txns.where((x) => x.id.contains('-fl2-')), isEmpty);

    // Transferred to both, one of them wholly: a fee for each transfer.
    final u = trip();
    u.specs[0].sent = 15000;
    u.specs[1].sent = 5000;
    u.sentAccountId = 'bank4';
    u.fin = await s.recordTrip(u, cash);
    expect(s.balanceOf('bank4'), -20000 - 116);
    await s.unrecordTrip(u);
  });

  test('a freelance expense can go to an earlier week', () async {
    final t = trip();
    m.trips.add(t);
    await s.recordTrip(t, cash, at: t.createdAt);
    final lastWeek = DateTime.now().subtract(const Duration(days: 8));
    await s.addFreelanceCost('أكياس', 3500, cash, lastWeek);
    final c = s.txns.where(Freelance.isFreelanceCost).single;
    expect(Freelance.costWeek(c), TripMoney.weekOfMoment(lastWeek));
    expect(s.costTime(c), lastWeek);
  });

  test('the week card agrees with «تمام الأسبوع»', () async {
    final t = trip();
    final at = t.createdAt;
    m.trips.add(t);
    final key = await s.recordTrip(t, cash, at: at);
    await m.finish(t, weekOf: TripMoney.weekOfMoment, fin: key, accountId: cash, costs: 0, at: at);
    await s.addFreelanceCost('أكياس', 3500, cash, at);
    final week = freelanceWeekOf(freelanceWorkDay(at));
    final a = s.weekAccount(m, week);
    final w = m.weekTrips(week);
    final text = weekTamam(w, 0, costs: s.freelanceWeekCosts(week) - s.manualWeeklyBefore(week, DateTime(9999)));
    expect(text.split('\n').first, endsWith('= ${(a.due / 100).toStringAsFixed(a.due % 100 == 0 ? 0 : 2)}'));
    expect(a.sessions, 1);
    expect(a.fromTrips, t.collected + t.transferred);
    expect(a.byMe, t.collected);
    expect(a.mine + a.his + a.specialists, a.received, reason: 'every riyal goes to someone');
    expect(a.costs, 3500);
    expect(a.left, a.due - a.paid);
    // Paid for this week: it comes off at its time, like an expense.
    await s.payFreelanceWeek(1000, cash, at.add(const Duration(minutes: 5)), week: week);
    final b = s.weekAccount(m, week);
    expect(b.paid, 1000);
    expect(b.left, b.due - 1000);
    expect(s.freelanceWeekPaid(week), 1000);
    expect(s.freelanceWeekPaid(week, before: at.subtract(const Duration(days: 1))), 0);
    final paidText = weekTamam(
      w,
      0,
      costs: s.freelanceWeekCosts(week) + b.paid - s.manualWeeklyBefore(week, DateTime(9999)),
    );
    expect(paidText.split('\n'), hasLength(2));
    expect(paidText.split('\n').first, endsWith('= ${((a.due - 1000) / 100).toStringAsFixed(0)}'));
    // Its own message: the week's total before it, less the payment.
    final p = s.freelanceWeekPaidList(week).single;
    final running = s.weekRunningBefore(m, s.costTime(p));
    expect(
      freelancePayMessage(s, m, p).split('\n').skip(1).join('|'),
      '${running ~/ 100}|-10|= ${(running - 1000) ~/ 100}',
    );
    // Moved to the week before: no longer this week's.
    await s.movePaymentToWeek(p, week.subtract(const Duration(days: 7)));
    expect(s.freelanceWeekPaid(week), 0);
    expect(s.freelanceWeekPaid(week.subtract(const Duration(days: 7))), 1000);
  });

  test('on salary but part of a service in cash: that part is paid now, the rest stays on the account', () async {
    m.services = [Service(id: 's1', name: 'مساج'), Service(id: 's2', name: 'حناء')];
    m.specialists = [
      Specialist(id: 'a', name: 'سارة', later: true, prices: {'s1': 10000, 's2': 8000}, cashParts: {'s2': 3000}),
    ];
    final d = Dest(
      id: 'd',
      amount: 50000,
      fee: 3000,
      jobs: [
        Job(name: 'مساج', serviceIds: ['s1'], hours: 1, sids: ['a']),
        Job(name: 'حناء', serviceIds: ['s2'], hours: 1, sids: ['a']),
      ],
    )..syncJobs();
    final t = Trip(id: 't', no: 1, createdAt: DateTime.now(), dests: [d]);
    m.trips.add(t);
    m.addSpecToTrip(t, 'a', save: false);
    final x = t.specs.single;
    expect(x.amount, 18000);
    expect(x.paidNow, isFalse);
    expect(x.nowPart, 3000);
    expect(t.paidNow, 3000);
    expect(t.deferred, 15000);
    expect(t.remaining, 50000 - 3000 - t.fees);
    expect(TripSpec.fromJson(x.toJson()).cash, 3000);
    expect(Specialist.fromJson(m.specialists.single.toJson()).cashParts, {'s2': 3000});
    await s.recordTrip(t, cash, at: t.createdAt);
    expect(s.freelanceReceipts.single.secondPart, 3000, reason: 'only the cash part is paid on the spot');
  });

  test('the freelance money handed over is not a debt paid, in the reports and the budget', () async {
    final now = DateTime.now();
    final t = trip();
    t.fin = await s.recordTrip(t, cash);
    t.done = true;
    final who = s.freelanceWeekly;
    final d = s.freelanceDebt()!;
    final before = s.planFor(now);
    await s.payFreelanceWeek(5000, cash, now);
    await s.payFreelanceWeek(1000, cash, now, cost: 'مناديل');
    expect(s.debtRepaid(s.txns), 0);
    expect(s.freelanceHanded(s.txns), 6000);
    expect(s.planFor(now).net, before.net);
    expect(s.planFor(now).ownDebts.where((x) => x.done > 0), isEmpty);

    // A debt of mine to the same person: what pays it is a debt paid, only what is above it isn't.
    await s.addToDebt(d, 2000, cash, now, 'سلفة', id: 'add-${d.id}-loan');
    await s.addPayment(s.debt(d.id)!, 3000, cash, now, '');
    expect(s.debtRepaid(s.txns), 2000);
    expect(s.repaymentsByPerson(s.txns).single.key, who);
    expect(s.freelanceHanded(s.txns), 7000);
    expect(s.freelanceWeeks().fold(0, (a, w) => a + w.paid), 7000);

    // A finished month saved when the freelance money was still among the debts paid.
    final m = DateTime(now.year, now.month);
    final saved = {
      '${m.year}-${m.month.toString().padLeft(2, '0')}': MonthPlan(
        m,
        const [],
        const [],
        [PlanLine(who, 9000, done: 9000, basis: 'دين', debtId: d.id, key: 'd:${d.id}')],
        const [],
        0,
      ),
    };
    final x = s.pastBudget(m, saved).plan.debtsOut.single;
    expect((x.expected, x.done), (2000, 2000));
  });
}
