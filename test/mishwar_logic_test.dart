import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:my_finance/mishwar/device.dart' show routeWithoutFarStart, routeInPath;
import 'package:my_finance/mishwar/english.dart';
import 'package:my_finance/mishwar/models.dart';
import 'package:my_finance/mishwar/geo.dart';
import 'package:my_finance/mishwar/messages.dart';
import 'package:my_finance/mishwar/parser.dart';
import 'package:my_finance/mishwar/smart.dart';

final specs = [
  Specialist(id: 'a', name: 'سارة', fee: 15000, loc: const LatLng(24.70, 46.60)),
  Specialist(id: 'b', name: 'نورة', fee: 15000, loc: const LatLng(24.80, 46.70)),
  Specialist(id: 'c', name: 'أحمد', male: true, fee: 10000),
];
final districts = [
  District(id: 'd1', name: 'الملقا', price: 3000, polyText: '24.80,46.55\n24.80,46.65\n24.75,46.65\n24.75,46.55'),
];

ParsedOrder p(String text, [String loc = '']) => parseOrder(text, loc, specialists: specs, districts: districts);

void main() {
  setUpAll(() => initializeDateFormatting('ar'));

  test('example 1: full message', () {
    final r = p(
      '+966541234567\nمساج مكس بين الاسترخائي والعلاجي مع الاحجار الساخنة \nبدكير ومنكير \n500 ريال \nسارة\nالساعة 6 مساء \n🌹🌸 ديكور وشموع وإضاءة\nدور 2 شقة 14',
      'https://www.google.com/maps/place/x/@24.78,46.60,17z',
    );
    expect(r.phone, '966541234567');
    expect(r.amount, 50000);
    expect(r.time, '6 مساءً');
    expect(r.specIds, ['a']);
    expect(r.services, contains('بدكير ومنكير'));
    expect(r.address, 'دور 2 شقة 14');
    expect(r.notes, contains('ديكور'));
    expect(r.districtId, 'd1'); // from the coordinates
    expect(r.prepaid, isFalse);
  });

  test('example 2: old customer, time as words', () {
    final r = p(
      '0551234567\nمساج مكس بين الاسترخائي والعلاجي \nبدكير ومنكير \nنورة\n350 ريال     زبونة قديمة\nبعد تخلص جلستك',
    );
    expect(r.phone, '966551234567');
    expect(r.amount, 35000);
    expect(r.old, isTrue);
    expect(r.time, 'بعد تخلص جلستك');
    expect(r.specIds, ['b']);
  });

  test('example 3: three specialists, riyal sign, Arabic digits, district name', () {
    final r = p('نسائي مساج علاجي لشخصين \nسارة ونورة وأحمد\nالساعة 10\n350 ⃁\n٠٥٥٩٨٧٦٥٤٣\nحي الملقا');
    expect(r.specIds.toSet(), {'a', 'b', 'c'});
    expect(r.amount, 35000);
    expect(r.phone, '966559876543');
    expect(r.time, '10 مساءً', reason: 'no part of the day: evening');
    expect(r.districtId, 'd1');
  });

  test('prepaid', () {
    expect(p('0551234567\nسارة\n300 ريال مدفوع مسبقاً').prepaid, isTrue);
  });

  test('a service line keeps only the service: no amount, no «رجالي», its registered spelling', () {
    final svc = [Service(id: 's1', name: 'مساج استرخائي')];
    final r = parseOrder('0551234567\nمساج إسترخائي رجالي ساعة 200 ⃁\nالساعة 9', '', services: svc);
    expect(
      (r.amount, r.services, r.serviceIds.join(), r.notes, r.male, r.time),
      (20000, 'مساج استرخائي', 's1', 'رجالي', true, '9 مساءً'),
    );
  });

  test('decorating is read from the message', () {
    expect(p('0551234567\nمساج ساعة مع ديكور وتزيين\n300 ريال').decor, isTrue);
    expect(p('0551234567\nمساج مع زينة\n300 ريال').decor, isTrue);
    expect(p('0551234567\nمساج ساعة\n300 ريال').decor, isFalse);
  });

  test('locations from links', () {
    expect(parseLoc('https://maps.google.com/?q=24.77%2C46.60'), const LatLng(24.77, 46.60));
    expect(parseLoc('https://www.google.com/maps/place/A/data=!3d24.1234!4d46.5678'), const LatLng(24.1234, 46.5678));
    expect(parseLoc('٢٤٫٧٧١٢, ٤٦٫٦٠١١'), const LatLng(24.7712, 46.6011));
    expect(parseLoc('https://maps.app.goo.gl/AbCd'), isNull);
    expect(isShortLink('https://maps.app.goo.gl/AbCd'), isTrue);
  });

  test('shortest pickup order ends nearest the customer', () {
    final order = bestOrder(specs.take(2).toList(), (s) => s.loc!, target: const LatLng(24.77, 46.60));
    expect(order.map((e) => e.id), ['b', 'a']);
  });

  test('group message: Mohamed\'s own example', () {
    final t = Trip(id: 't', no: 3, createdAt: DateTime(2026, 11, 20, 18))
      ..specs = [
        TripSpec(sid: 'a', name: 'فلان', amount: 5000),
        TripSpec(sid: 'b', name: 'فلانة', amount: 7000, paidNow: false),
      ]
      ..dests = [Dest(id: 'x', amount: 35000, fee: 10000)];
    expect(groupMessage(t), 'كاش 350\nفلان 50\nفلانة 70\nمندوب 100\nتمام 130');
    expect(weekMessage(t, previous: 90000), '900\n+200\n= 1100');
    expect(weekMessage(t, previous: 0), 'الأسبوع الجديد = 200', reason: 'first trip of the week');
  });

  test('group message with a transfer: no تمام, the session is below zero', () {
    final t = Trip(id: 't', no: 4, createdAt: DateTime(2026, 11, 20, 18))
      ..specs = [TripSpec(sid: 'a', name: 'فلان', amount: 5000)]
      ..dests = [Dest(id: 'x', amount: 35000, prepaid: true, fee: 10000)];
    expect(groupMessage(t), 'تحويل 350\nفلان 50\nمندوب 100');
    expect(weekMessage(t, previous: 90000), '900\n-150\n= 750');
  });

  test('part prepaid, part cash: both shown, only the cash is collected', () {
    final t = Trip(id: 't', no: 4, createdAt: DateTime(2026, 11, 20, 18))
      ..specs = [TripSpec(sid: 'a', name: 'فلان', amount: 5000)]
      ..dests = [Dest(id: 'x', amount: 50000, prepaid: true, cash: 20000, fee: 10000)];
    expect(t.collected, 20000);
    expect(t.transferred, 30000);
    expect(groupMessage(t), 'كاش 200\nتحويل 300\nفلان 50\nمندوب 100');
    expect(weekMessage(t, previous: 90000), '900\n+50\n= 950');
    expect(Dest.fromJson(t.dests.single.toJson()).cash, 20000);
  });

  test('مندوب: district price, each hour after the first, each specialist after the first', () {
    final t =
        Trip(
            id: 't',
            no: 5,
            createdAt: DateTime.now(),
            rates: const TripRates(extraHour: 2000, extraSpec: 1500, bonus: 1000),
          )
          ..specs = [TripSpec(sid: 'a', name: 'أ', amount: 0), TripSpec(sid: 'b', name: 'ب', amount: 0)]
          ..dests = [Dest(id: 'x', amount: 50000, fee: 8000, hours: 1)];
    expect(t.fees, 8000 + 1500);
    t.dests.first.hours = 0.5;
    expect(t.fees, 8000 + 1500, reason: 'half an hour costs as an hour');
    t.dests.first.hours = 1.5;
    expect(t.fees, 8000 + 2000 + 1500);
    t.dests.first.hours = 2;
    expect(t.fees, 8000 + 2000 + 1500, reason: 'an hour and a half costs as two');
    expect(t.owed, t.remaining - 1000, reason: 'the fixed extra is kept');
  });

  test('hours and «by the drive» are read from the message', () {
    expect(p('مساج ساعتين\n300 ريال').hours, 2);
    expect(p('مساج ساعة ونص\n300 ريال').hours, 1.5);
    expect(p('مساج 90 دقيقة\n300 ريال').hours, 1.5);
    expect(p('مساج\n300 ريال\nالساعة 6 مساء').hours, 0, reason: 'a clock time is not a length');
    expect(p('مساج\n300 ريال\nالوقت حسب مسافة الطريق').byRoute, isTrue);
  });

  test('customer message follows the template; prepaid drops the payment line', () {
    final d = Dest(id: 'x', services: 'مساج', time: '6 مساءً', amount: 50000);
    final m = customerMessage(defaultCustomerTemplate, d, 'الملقا');
    expect(m, contains('عندكم موعد لخدمة: مساج'));
    expect(m, contains('⏰ الساعة: 6 مساءً بإذن الله'));
    expect(m, contains('📍الموقع: حي الملقا'));
    expect(m, contains('💵 المبلغ: 500 ⃁'));
    d.prepaid = true;
    final m2 = customerMessage(defaultCustomerTemplate, d, 'الملقا');
    expect(m2, contains('مدفوع مسبقاً'));
    expect(m2, isNot(contains('الدفع عند الوصول')));
  });

  test('English for the specialists, clock times and the pickup lead', () {
    expect(autoEnglish('مساج علاجي'), 'Therapeutic massage');
    expect(autoEnglish('مساج استرخائي + بدكير'), 'Relaxing massage + Pedicure');
    expect(hoursEn(0), '1 hour');
    expect(hoursEn(1.5), '1.5 hours');
    expect(hoursEn(2), '2 hours');
    final now = DateTime(2026, 11, 20, 18);
    expect(parseClock('10:30 مساءً', now), DateTime(2026, 11, 20, 22, 30));
    expect(parseClock('10:30', now), DateTime(2026, 11, 20, 22, 30), reason: 'no part of the day: evening');
    expect(parseClock('9 صباحاً', now), DateTime(2026, 11, 21, 9), reason: 'morning already past: tomorrow');
    expect(parseClock('حسب الطريق', now), isNull);
    expect(pickupLead(22), 30);
    expect(pickupLead(25), 30);
    expect(pickupLead(26), 35);
    expect(clockEn(DateTime(2026, 1, 1, 21, 40)), '9:40 pm');
  });

  test('the amount after words like «سعر الجلسة»', () {
    for (final (text, want) in [
      ('سعر الجلسة 350', 35000),
      ('سعر الجلسة: 350', 35000),
      ('المبلغ الإجمالي = 400', 40000),
      ('التكلفة ٢٨٠', 28000),
      ('قيمة الخدمة 300 ريال', 30000),
    ]) {
      expect(parseOrder('0551234567\nمساج\n$text', '').amount, want, reason: text);
    }
  });

  test('the model on the phone fills only what the rules missed', () {
    final sara = Specialist(id: 'a', name: 'سارة');
    final d = District(id: 'd1', name: 'الملقا');
    final svc = Service(id: 's1', name: 'مساج علاجي');
    final text = '0551234567\nابغى جلسة علاجية\nالتكلفه ثلاثمية\nبعد صلاة العشاء\nعند الملقا\nسارة لو سمحت';
    final p = parseOrder(text, '', specialists: [sara], districts: [d], services: [svc]);
    expect(smartNeeded(p), isTrue);
    final before = (p.phone, p.specIds.toList());
    final reply =
        'Sure:\n```json\n{"amount": "300", "service": "مساج علاجي", "hours": 1.5, "time": "20:30", '
        '"district": "حي الملقا", "address": "", "specialists": ["سارة"], "gender": "female", '
        '"nationality": "", "prepaid": false}\n```';
    final j = smartJson(reply)!;
    final got = applySmart(p, j, specialists: [sara], districts: [d], services: [svc]);
    expect(p.amount, 30000);
    expect(p.hours, 1.5);
    expect(p.time, '8:30 مساءً');
    expect(p.districtId, 'd1');
    expect(p.serviceIds, ['s1']);
    expect(p.phone, before.$1, reason: 'what the rules read stays');
    expect(p.specIds, ['a']);
    expect(got, containsAll(['المبلغ', 'المدة', 'الوقت']));
    // Nonsense is ignored.
    expect(smartJson('لا أعرف'), isNull);
    final q = ParsedOrder()..amount = 45000;
    applySmart(q, {'amount': 999999, 'hours': 40, 'time': '25:99'});
    expect((q.amount, q.hours, q.time), (45000, 0.0, ''));
  });

  test('several services: a title line, one line per person, «+» for the same person', () {
    final a = Specialist(id: 'a', name: 'سارة'), b = Specialist(id: 'b', name: 'نورة');
    final p = parseOrder(
      '0551234567\nمساج لشخصين\n١مساج كبار سن +حمام مغربي\n١مساج تايلندي\nسارة ونورة\n600 ريال',
      '',
      specialists: [a, b],
    );
    expect(p.jobs.map((j) => j.name), ['مساج كبار سن', 'حمام مغربي', 'مساج تايلندي']);
    expect(p.jobs.map((j) => j.sids), [
      ['a'],
      ['a'],
      ['b'],
    ]);
    expect(p.services, 'مساج كبار سن + حمام مغربي + مساج تايلندي');
    expect(sessionHours(p.jobs), 2, reason: 'Sara gives two one-hour services one after the other');
    // One service, two specialists: both give it.
    final q = parseOrder('0551234567\nمساج ساعتين\nسارة ونورة', '', specialists: [a, b]);
    expect(q.jobs.single.sids, ['a', 'b']);
    expect(q.jobs.single.hours, 2);
  });

  test('a short link page that only names the full Maps address', () {
    const page =
        '<html><script>window.APP_INITIALIZATION_STATE=[[[1,2,3]]];var u="https:\\/\\/www.google.com\\/maps\\/place\\/x\\/@21.7964344,39.1403137,15z\\/data=!4m6!3m5!1s0x0:0x0!8m2!3d21.7964344!4d39.1403137";</script></html>';
    final ll = coordsInHtml(page)!;
    expect(ll.lat, closeTo(21.7964, 0.001));
    expect(ll.lng, closeTo(39.1403, 0.001));
    expect(coordsInHtml('<a href="https://www.google.com/maps/@21.5,39.2,15z">x</a>')!.lat, closeTo(21.5, 0.01));
    expect(coordsInHtml('<html>nothing</html>'), isNull);
  });

  test('«زمن الوصول 9» and the like are the time', () {
    for (final (text, want) in [
      ('زمن الوصول 9', '9 مساءً'),
      ('وقت الوصول: 10:30', '10:30 مساءً'),
      ('موعد الوصول الساعة 8 مساء', '8 مساءً'),
      ('الموعد 7', '7 مساءً'),
    ]) {
      expect(p('0551234567\nمساج\n$text').time, want, reason: text);
    }
  });

  test('«حسب مسافة الطريق» is the time only, not the address or a note', () {
    final r = p('0551234567\nمساج\n300 ريال\nالوقت حسب مسافة الطريق\nشارع التحلية فيلا 4');
    expect(r.byRoute, isTrue);
    expect(r.address, isNot(contains('مسافة')));
    expect(r.notes, isNot(contains('مسافة')));
  });

  test('a shared place: its own pin or feature id, never the map view around the phone', () {
    const id = '0x15c232c76a373b89:0xb5b328d3b8832d87';
    final f = latLngOfFeature('!1s$id')!;
    expect(f.lat, closeTo(21.47588, 0.00001));
    expect(f.lng, closeTo(39.33476, 0.00001));
    expect(parseLoc('https://www.google.com/maps?q=JAZA5050&ftid=$id')!.lat, closeTo(21.47588, 0.00001));
    // A page with a map view on the phone's district (الفيصلية) and the place's id (الحرازات).
    final page = '<a href="https://www.google.com/maps/@21.57,39.18,15z">x</a> "$id"';
    expect(coordsInHtml(page)!.lng, closeTo(39.33476, 0.00001));
    // A page whose own Maps address has the place's pin: that, not the id.
    final pinned = '$page "https://www.google.com/maps/place/JAZA/data=!3m1!4b1!4m6!3m5!1s$id!8m2!3d21.5012!4d39.3011"';
    expect(coordsInHtml(pinned)!.approx, isFalse);
    expect(coordsInHtml(pinned)!.lat, 21.5012);
    // A shared place's link centred on it: its view, nearer than the id.
    final viewed = parseLoc('https://www.google.com/maps/place/JAZA/@21.4801,39.3301,17z/data=!4m6!3m5!1s$id')!;
    expect((viewed.lat, viewed.approx), (21.4801, false));
  });

  test('a place with a plus code is put by it, not by its feature id (off by 2.5 km here)', () {
    const link =
        'https://www.google.com/maps/place/Q52C%2BMHF+%D8%B4%D9%82%D8%A9,+%D8%AC%D8%AF%D8%A9/data=!4m6!3m5!1s0x15c17d00632d2dbf:0xa326490576e01bb8';
    final p = parseLoc(link)!;
    expect(p.lat, closeTo(21.75169, 0.0001));
    expect(p.lng, closeTo(39.17142, 0.0001));
    expect(plusCodeLoc('7GHXQ52C+MHF')!.lat, closeTo(21.75169, 0.0001), reason: 'a full code');
    expect(parseLoc('$link!8m2!3d21.751648!4d39.1713672')!.lng, 39.1713672, reason: 'the pin still first');
    expect(plusCodeLoc('a+b JAZA5050'), isNull);
  });

  test('a route opened away from its written start starts where the phone is', () {
    expect(
      routeInPath(routeUrl([const LatLng(21.6, 39.2), const LatLng(21.7, 39.3), const LatLng(21.8, 39.4)])),
      'https://www.google.com/maps/dir//21.600000,39.200000/21.700000,39.300000/21.800000,39.400000/data=!4m2!4m1!3e0',
      reason: 'every stop in the path, starting where the phone is',
    );
    expect(routeInPath('https://maps.app.goo.gl/x'), 'https://maps.app.goo.gl/x');
    final url = routeUrl([const LatLng(21.6, 39.2)], origin: const LatLng(21.5, 39.1));
    expect(routeWithoutFarStart(url, const LatLng(21.5005, 39.1)), url, reason: 'still at the start');
    expect(routeWithoutFarStart(url, null), url, reason: 'where the phone is not known');
    final far = routeWithoutFarStart(url, const LatLng(21.55, 39.15));
    expect(far, isNot(contains('origin')));
    expect(far, contains('destination=21.6'));
  });

  test('a place known only by its Google id is approximate: no district from it', () {
    const link = 'https://www.google.com/maps/place/x/data=!4m6!3m5!1s0x15c17d00632d2dbf:0xa326490576e01bb8';
    final p = parseLoc(link)!;
    expect(p.approx, isTrue);
    expect(LatLng.fromJson(p.toJson())!.approx, isTrue, reason: 'kept when saved');
    final kawthar = District(id: 'k', name: 'الكوثر', polyText: '21.70,39.18\n21.75,39.18\n21.75,39.22\n21.70,39.22');
    expect(districtOfPlace(const LatLng(21.732, 39.195), link, [kawthar])?.id, 'k');
    expect(districtOfPlace(p, link, [kawthar]), isNull);
    expect(parseLoc('$link!8m2!3d21.751648!4d39.1713672')!.approx, isFalse);
  });

  test('an approximate place keeps its name', () {
    const id = '0x15c3cdc3755af40d:0xc7094f1781965765';
    final p = parseLoc(
      'https://maps.google.com/?q=%D9%85%D8%B7%D8%A7%D8%B9%D9%85+%D8%A7%D9%84%D8%AE%D9%84%D9%8A%D8%AC+JARC3573&ftid=$id',
    )!;
    expect((p.approx, p.place), (true, 'مطاعم الخليج JARC3573'));
    expect(LatLng.fromJson(p.toJson())!.place, p.place, reason: 'kept when saved');
    // The same place's full link has its pin: exact, no name needed.
    expect(
      parseLoc(
        'https://www.google.com/maps/place/x/@21.5097556,39.2674415,16z/data=!4m6!3m5!1s$id!8m2!3d21.5097556!4d39.2674415',
      )!.approx,
      isFalse,
    );
  });
}
