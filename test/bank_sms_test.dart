import 'package:flutter_test/flutter_test.dart';
import 'package:my_finance/data/models.dart';
import 'package:my_finance/util/bank_sms.dart';
import 'package:my_finance/util/format.dart';

void main() {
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
    expect(parseBankSms('شراء بمبلغ ٤٥٫٥٠ ر.س لدى التميمي')!.amount, 4550);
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
    expect(parseBankSms('شراء بمبلغ 10 SAR في 16/11/2025', now: now)!.date, DateTime(2025, 11, 16));
    expect(parseBankSms('شراء بمبلغ 10 SAR في 2025-11-15 08:05', now: now)!.date, DateTime(2025, 11, 15, 8, 5));
    expect(parseBankSms('Purchase SAR 10 on 17/11/25', now: now)!.date, DateTime(2025, 11, 17));
    expect(parseBankSms('شراء بمبلغ 10 SAR', now: now)!.date, isNull);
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
}
