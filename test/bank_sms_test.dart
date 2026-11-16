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
}
