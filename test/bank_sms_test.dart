import 'dart:convert';

import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_finance/services/bank_inbox.dart';
import 'package:my_finance/data/models.dart';
import 'package:my_finance/util/bank_sms.dart';
import 'package:my_finance/util/format.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  test('refresh reuses an unchanged message but still checks whether it was recorded', () async {
    const channel = MethodChannel('mali/sms');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    var removed = false;
    var checked = 0;
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'status') return {'enabled': true, 'granted': true};
      if (call.method == 'remove') {
        removed = true;
        return null;
      }
      if (call.method == 'pending') {
        return jsonEncode([
          {
            'id': 'sample',
            'sender': 'BANK',
            'body': 'شراء عبر نقاط البيع بمبلغ 25 ريال من بطاقة ***9876 لدى PANDA',
            'at': 1795250000000,
          },
        ]);
      }
      return null;
    });
    BankInbox.isRecorded = (_) => ++checked == 3;
    addTearDown(() {
      BankInbox.isRecorded = null;
      BankInbox.messages.value = [];
      BankInbox.enabled.value = false;
      messenger.setMockMethodCallHandler(channel, null);
    });

    await BankInbox.refresh();
    final first = BankInbox.messages.value.single;
    await BankInbox.refresh();
    expect(identical(BankInbox.messages.value.single, first), isTrue);
    await BankInbox.refresh();
    expect(checked, 3);
    expect(removed, isTrue);
    expect(BankInbox.messages.value, isEmpty);
  });

  test('the two messages of one transfer are one to record, and go together', () async {
    const channel = MethodChannel('mali/sms');
    final messenger = TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger;
    final removed = <String>[];
    Map<String, Object> sms(String id, String sender, String body, int at, [String? pair]) => {
      'id': id,
      'sender': sender,
      'body': body,
      'at': at,
      'pair': ?pair,
    };
    messenger.setMockMethodCallHandler(channel, (call) async {
      if (call.method == 'remove') removed.add('${call.arguments}');
      if (call.method != 'pending') return null;
      return jsonEncode([
        // The money in came first.
        sms('in', 'AlRajhi', 'حوالة محلية واردة\nمبلغ:SAR 500\nالى8765\nمن4321', 1795250000000),
        sms('out', 'Alinma', 'حوالة صادرة\nمن:4321\nمبلغ:SAR 500\nالى:8765', 1795250030000, 'in'),
        sms('other', 'Alinma', 'حوالة صادرة\nمن:4321\nمبلغ:SAR 500\nالى:1111', 1795250060000),
      ]);
    });
    addTearDown(() {
      BankInbox.messages.value = [];
      messenger.setMockMethodCallHandler(channel, null);
    });
    await BankInbox.refresh();
    expect(BankInbox.messages.value.map((m) => m.id), ['other', 'out']);
    final m = BankInbox.byId('in')!; // the notification opens by the first one's id
    expect(m.id, 'out');
    expect(m.twin!.sender, 'AlRajhi');
    await BankInbox.refresh();
    expect(identical(BankInbox.byId('out'), m), isTrue);
    await BankInbox.remove('in');
    expect(removed.toSet(), {'in', 'out'});
    expect(BankInbox.messages.value.map((m) => m.id), ['other']);
  });

  test('purchase message in Arabic', () {
    final m = parseBankSms('شراء\nبطاقة:1234;مدى-ابل باي\nمبلغ:SAR 25.50\nلدى:STARBUCKS\nفي:26-11-16 14:20')!;
    expect(m.amount, 2550);
    expect(m.kind, TxnKind.expense);
    expect(m.merchant, 'STARBUCKS');
    expect(m.last4, '1234');
  });

  test('purchase in one line with the amount before the currency', () {
    final m = parseBankSms('شراء عبر نقاط البيع بمبلغ 1,045.00 ريال من بطاقة ***9876 لدى PANDA في 2026-11-16')!;
    expect(m.amount, 104500);
    expect(m.kind, TxnKind.expense);
    expect(m.merchant, 'PANDA');
    expect(m.last4, '9876');
  });

  test('outgoing transfer: the amount, not the fee', () {
    final m = parseBankSms('حوالة داخلية صادرة\nمن:4321\nمبلغ:SAR 500\nالى:محمد أحمد\nالى:8765\nالرسوم:SAR 0.58')!;
    expect(m.amount, 50000);
    expect(m.kind, TxnKind.expense);
    expect(m.merchant, 'محمد أحمد');
    expect(m.last4, '4321');
  });

  test('salary deposit', () {
    final m = parseBankSms('إيداع راتب\nمبلغ:SAR 8000\nحساب:*5566\nالرصيد:SAR 9120.10')!;
    expect(m.amount, 800000);
    expect(m.kind, TxnKind.income);
    expect(m.last4, '5566');
  });

  test('English message', () {
    final m = parseBankSms('Purchase of SAR 19.99 at NETFLIX.COM with card *1111 on 16/11')!;
    expect(m.amount, 1999);
    expect(m.kind, TxnKind.expense);
    expect(m.merchant, 'NETFLIX.COM');
    expect(m.last4, '1111');
  });

  test('Arabic digits, and text without an amount', () {
    expect(parseBankSms('شراء بطاقة مدى *٤٤١٣ بمبلغ ٤٥٫٥٠ ر.س لدى التميمي')!.amount, 4550);
    expect(parseBankSms('رمز التحقق 1234'), isNull);
  });

  test('ATM withdrawal is a transfer to cash, with the date of the message', () {
    final now = DateTime(2025, 11, 18, 9);
    final m = parseBankSms(
      'سحب صراف آلي\nبطاقة:4321;مدى\nمبلغ:SAR 300\nمكان السحب:الراجحي-العليا\nفي:25-11-16 14:20',
      now: now,
    )!;
    expect(m.withdrawal, isTrue);
    expect(m.kind, TxnKind.transfer);
    expect(m.amount, 30000);
    expect(m.last4, '4321');
    expect(m.date, DateTime(2025, 11, 16, 14, 20));
  });

  test('dates in other orders', () {
    final now = DateTime(2025, 11, 18);
    expect(parseBankSms('شراء بطاقة *1234 بمبلغ 10 SAR في 16/11/2025', now: now)!.date, DateTime(2025, 11, 16));
    expect(
      parseBankSms('شراء بطاقة *1234 بمبلغ 10 SAR في 2025-11-15 08:05', now: now)!.date,
      DateTime(2025, 11, 15, 8, 5),
    );
    expect(parseBankSms('Purchase card *1234 SAR 10 on 17/11/25', now: now)!.date, DateTime(2025, 11, 17));
    expect(parseBankSms('شراء بطاقة *1234 بمبلغ 10 SAR', now: now)!.date, isNull);
  });

  test('transfer between my accounts keeps both numbers; codes are ignored', () {
    final m = parseBankSms('حوالة داخلية صادرة\nمن:4321\nمبلغ:SAR 500\nالى:8765')!;
    expect(m.transfer, isTrue);
    expect(m.last4, '4321');
    expect(m.otherLast4, '8765');
    expect(parseBankSms('رمز التحقق: 5521 لعملية بمبلغ 200 SAR. لا تشارك الرمز'), isNull);
  });

  test('sums typed in the amount field', () {
    expect(parseMoney('35+12.5'), 4750);
    expect(parseMoney('120÷3'), 4000);
    expect(parseMoney('3×18.5−10'), 4550);
    expect(parseMoney('2+3*4'), 1400);
    expect(parseMoney('10/0'), isNull);
    expect(parseMoney('5-9'), isNull);
    expect(parseMoney('1,250.5'), 125050);
    expect(isCalculation('35+12'), isTrue);
    expect(isCalculation('35'), isFalse);
  });
  test('a verification code for a purchase is not a transaction', () {
    expect(parseBankSms('رمز التحقق 4821 لعملية شراء بمبلغ 150.00 SAR من متجر. لا تشاركه مع أحد'), isNull);
    expect(parseBankSms('OTP 991122 for purchase of SAR 80.00 at STORE'), isNull);
  });
  test('a place is the same at every branch', () {
    expect(placeKey('PANDA 0231'), placeKey('Panda  0457'));
    expect(placeKey('بنده ٠٢٣١'), 'بنده');
    expect(placeKey('1234'), isNull);
  });
  test('a notice of a payment still to come is not a transaction', () {
    expect(parseBankSms('دفعة قادمة بقيمة 47.58 SAR لطلبك من امازون مستحقة خلال يومين.'), isNull);
    expect(parseBankSms('Reminder: SAR 120.00 is due on 20/11 for your bill'), isNull);
    expect(parseBankSms('شراء عبر نقاط البيع\nبطاقة:4321;مدى\nمبلغ:SAR 47.58\nلدى:AMAZON'), isNotNull);
  });

  test('a message that names no card or account of mine is not a transaction', () {
    // Wording the word lists do not know still fails: no card or account is named.
    expect(parseBankSms('تم استلام طلبك، المبلغ المطلوب 89 ريال، سنرسل لك رابط الدفع'), isNull);
    expect(parseBankSms('خصم 30% على مشترياتك فوق 200 ريال'), isNull);
    expect(parseBankSms('Your Tabby payment of SAR 120 is coming up'), isNull);
    expect(parseBankSms('Purchase of SAR 19.99 at NETFLIX.COM with card *1111'), isNotNull);
  });

  test('top-ups, refunds and added money', () {
    expect(parseBankSms('اعادة مبلغ\nبطاقة:4321\nمبلغ:SAR 75\nمن:نون')!.kind, TxnKind.income);
    expect(parseBankSms('إضافة أموال\nمبلغ:SAR 200\nحساب:*5566')!.kind, TxnKind.income);
    expect(parseBankSms('تم شحن محفظتك بمبلغ 100 SAR من بطاقة *1234')!.kind, TxnKind.income);
    expect(parseBankSms('شحن محفظة STC Pay\nبطاقة:4321;مدى\nمبلغ:SAR 100')!.kind, TxnKind.expense);
    expect(parseBankSms('سيتم خصم القسط 450 SAR من حسابك *5566 بتاريخ 20/11'), isNull);
  });

  test('incoming internal transfer with a 3-digit account', () {
    final m = parseBankSms(
      'حوالة داخلية واردة\nبـ: 150 رس\nمن:محمد\nمن:848\nفي:19/11/26 21:23',
      now: DateTime(2026, 11, 19, 22),
    )!;
    expect(m.amount, 15000);
    expect(m.kind, TxnKind.income);
    expect(m.last4, '848');
    expect(m.date, DateTime(2026, 11, 19, 21, 23));
  });

  test('a sum after «من» is not an account', () {
    expect(parseBankSms('خصم 20% على مشترياتك بأكثر من 500 ريال'), isNull);
  });

  test('incoming transfer: «لـ» is my account, «من…; name» the sender', () {
    final m = parseBankSms(
      'حوالة داخلية واردة بـSR 750\nلـ3842\nمن2155; فلان الفلاني\n26/11/22 22:09',
      now: DateTime(2026, 11, 22, 22, 14),
    )!;
    expect(m.amount, 75000);
    expect(m.kind, TxnKind.income);
    expect(m.transfer, isTrue);
    expect(m.last4, '3842');
    expect(m.otherLast4, '2155');
    expect(m.merchant, 'فلان الفلاني');
    expect(m.date, DateTime(2026, 11, 22, 22, 9));
  });
}
