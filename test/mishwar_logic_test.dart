import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:my_finance/mishwar/models.dart';
import 'package:my_finance/mishwar/geo.dart';
import 'package:my_finance/mishwar/messages.dart';
import 'package:my_finance/mishwar/parser.dart';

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
    expect(r.time, '10');
    expect(r.districtId, 'd1');
  });

  test('prepaid', () {
    expect(p('0551234567\nسارة\n300 ريال مدفوع مسبقاً').prepaid, isTrue);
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

  test('money: remaining and group message', () {
    final t = Trip(id: 't', no: 3, createdAt: DateTime(2026, 11, 20, 18), doneAt: DateTime(2026, 11, 20, 19))
      ..specs = [
        TripSpec(sid: 'a', name: 'سارة', amount: 15000),
        TripSpec(sid: 'b', name: 'نورة', amount: 15000, paidNow: false),
      ]
      ..dests = [Dest(id: 'x', amount: 50000, fee: 3000, districtId: 'd1')];
    expect(t.remaining, 50000 - 15000 - 3000);
    final m = groupMessage(t, previous: 10000, districtName: (_) => 'الملقا');
    expect(m, contains('• سارة: 150 ريال ✅ استلم'));
    expect(m, contains('• نورة: 150 ريال ⏳ على الحساب'));
    expect(m, contains('💰 المتبقي من المشوار: 320 ريال'));
    expect(m, contains('📊 مجموع المتبقي مع المشاوير السابقة: 420 ريال'));
    expect(m, contains('📍 حي الملقا'));
  });

  test('customer message follows the template; prepaid drops the payment line', () {
    final d = Dest(id: 'x', services: 'مساج', time: '6 مساءً', amount: 50000);
    final m = customerMessage(defaultCustomerTemplate, d, 'الملقا');
    expect(m, contains('عندكم موعد لخدمة: مساج'));
    expect(m, contains('⏰ الساعة: 6 مساءً بإذن الله'));
    expect(m, contains('📍الموقع: حي الملقا'));
    expect(m, contains('💵 المبلغ: 500 ريال'));
    d.prepaid = true;
    final m2 = customerMessage(defaultCustomerTemplate, d, 'الملقا');
    expect(m2, contains('مدفوع مسبقاً'));
    expect(m2, isNot(contains('الدفع عند الوصول')));
  });
}
