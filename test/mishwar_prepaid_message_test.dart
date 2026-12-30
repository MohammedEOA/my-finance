import 'package:flutter_test/flutter_test.dart';
import 'package:my_finance/mishwar/english.dart';
import 'package:my_finance/mishwar/messages.dart';
import 'package:my_finance/mishwar/models.dart';
import 'package:my_finance/mishwar/parser.dart';
import 'package:my_finance/mishwar/text.dart';

void main() {
  test('prepaid: a specialist paid now («حر») keeps the amount, one on the account shows the name only', () {
    final destination = Dest(id: 'customer', amount: 30000, prepaid: true);
    final trip = Trip(
      id: 'trip',
      no: 1,
      createdAt: DateTime(2026, 11, 27),
      dests: [destination],
      specs: [
        TripSpec(sid: 'specialist', name: 'سارة', amount: 15000),
        TripSpec(sid: 'centre', name: 'منى', amount: 12000, paidNow: false),
      ],
    );
    expect(groupMessage(trip).split('\n'), containsAll(['سارة 150', 'منى']));
    expect(groupMessage(trip), isNot(contains('منى 120')));

    trip.dests.add(Dest(id: 'cash-customer', amount: 30000));
    expect(groupMessage(trip).split('\n'), containsAll(['سارة 150', 'منى 120']));
  });

  test('prepaid with no price (or 0) is still a transfer, not cash', () {
    final trip = Trip(
      id: 'trip',
      no: 1,
      createdAt: DateTime(2026, 12, 2),
      dests: [Dest(id: 'customer', prepaid: true)],
      specs: [TripSpec(sid: 'specialist', name: 'سارة', amount: 15000)],
    );
    final lines = groupMessage(trip).split('\n');
    expect(lines, contains('تحويل'));
    expect(lines.any((l) => l.startsWith('كاش')), isFalse);
    expect(lines.any((l) => l.startsWith('تمام')), isFalse);
    expect(lines, contains('سارة 150'));
    expect(trip.anyPrepaid, isTrue);
    expect(trip.anyCash, isFalse);
  });

  test('the house number is asked for only when the address is empty', () {
    final d = Dest(id: 'c', services: 'مساج', time: '9:15 مساءً', amount: 45000);
    String ar() => customerMessage(defaultCustomerTemplate, d, 'الروضة');
    String en() => customerMessageEn(defaultCustomerTemplateEn, d, 'Ar Rawdah');
    expect(ar(), contains('صورة المنزل'));
    expect(en(), contains('house number'));
    d.address = ' ';
    expect(ar(), contains('صورة المنزل'));
    d.address = 'فيلا 12';
    expect(ar(), isNot(contains('🏢')));
    expect(ar(), endsWith('(كاش أو تحويل بنكي)'));
    expect(en(), isNot(contains('🏢')));
    expect(en(), endsWith('(cash or bank transfer)'));
    d.prepaid = true;
    expect(ar(), endsWith('مدفوع مسبقاً ✅'));
  });

  test('who sent a copied WhatsApp message and when is dropped', () {
    const link = 'https://maps.app.goo.gl/r8VGZkynLoJ3tMRG6?g_st=ic';
    expect(withoutChatStamps('[٣٠/١٢، ٢٠:٤٢] براند سبا: $link'), link);
    expect(withoutChatStamps('\u200f[\u200f٣٠/١٢، ٢٠:٤٢] براند سبا: $link'), link);
    expect(withoutChatStamps('[30/12/2026, 8:42:10 PM] +966 55 123 4567: مساج'), 'مساج');
    expect(withoutChatStamps('[٣٠/١٢، ٢٠:٤٢] $link'), link, reason: 'no name: the link stays whole');
    const chat = '[٣٠/١٢، ٢٠:٤٢] براند سبا: 0551234567\nمساج ساعة\n[٣٠/١٢، ٢٠:٤٣] فلان: فيلا 12\n[٣٠/١٢، ٢٠:٤٣] فلان: $link';
    expect(withoutChatStamps(chat).split(RegExp(r'\n+')), ['0551234567', 'مساج ساعة', 'فيلا 12', link]);
    for (final same in ['الساعة 9:30', '[ملاحظة] الدور: 2', 'مساج [9:30]: ساعة', ' ']) {
      expect(withoutChatStamps(same), same);
    }
    final p = parseOrder(withoutChatStamps(chat), '');
    expect(p.phone, contains('551234567'));
    expect(p.address, 'فيلا 12');
    expect(p.notes, isEmpty);
    expect(p.locRaw, contains('r8VGZkynLoJ3tMRG6'));
  });
}
