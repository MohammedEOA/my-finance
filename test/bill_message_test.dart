import 'package:flutter_test/flutter_test.dart';
import 'package:intl/date_symbol_data_local.dart';
import 'package:my_finance/data/db.dart';
import 'package:my_finance/data/models.dart';
import 'package:my_finance/state/app_state.dart';
import 'package:my_finance/state/bill_messages.dart';
import 'package:my_finance/util/bank_sms.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';

void main() {
  sqfliteFfiInit();
  setUpAll(() => initializeDateFormatting('ar'));

  late AppState s;
  late String cat, acc;
  setUp(() async {
    await databaseFactoryFfi.deleteDatabase(inMemoryDatabasePath);
    final db = await AppDatabase.open(factory: databaseFactoryFfi, path: inMemoryDatabasePath);
    s = AppState(db);
    await s.load();
    cat = s.categoriesOf(TxnKind.expense).first.id;
    acc = s.accounts.first.id;
  });

  final today = DateTime.now();
  final day = DateTime(today.year, today.month, today.day);
  final msg = parseBankSms('شراء عبر الإنترنت\nبطاقة:4321;مدى\nمبلغ:SAR 56.99\nلدى:NETFLIX.COM')!;

  test('a subscription recorded by itself is corrected, not doubled', () async {
    await s.saveRecurring(
      Recurring(
        id: 'nf',
        kind: TxnKind.expense,
        amount: 5699,
        accountId: acc,
        categoryId: cat,
        frequency: Frequency.monthly,
        startDate: day.subtract(const Duration(days: 1)),
        nextDate: day.subtract(const Duration(days: 1)),
        note: 'نتفلكس',
      ),
    );
    final before = s.txns.where((t) => t.id.startsWith('r-nf-')).length;
    expect(before, 1);
    final r = s.billForMessage(msg, day);
    expect(r?.id, 'nf');
    await s.payBillFromMessage(r!, 5699, acc, day, place: placeKey(msg.merchant));
    final after = s.txns.where((t) => t.id.startsWith('r-nf-')).toList();
    expect(after.length, 1);
    expect(after.single.date, day, reason: 'the bank date');
    expect(s.prefs['bill_${placeKey('NETFLIX.COM')}'], 'nf');
  });

  test('a bill waiting for «تم» is paid by the message', () async {
    await s.saveRecurring(
      Recurring(
        id: 'stc',
        kind: TxnKind.expense,
        amount: 5699,
        accountId: acc,
        categoryId: cat,
        frequency: Frequency.monthly,
        startDate: day.add(const Duration(days: 2)),
        nextDate: day.add(const Duration(days: 2)),
        confirm: true,
      ),
    );
    final r = s.billForMessage(msg, day)!;
    await s.payBillFromMessage(r, 5699, acc, day);
    final paid = s.recurring.firstWhere((x) => x.id == 'stc');
    expect(paid.nextDate.isAfter(day.add(const Duration(days: 20))), isTrue, reason: 'moved to next month');
    expect(s.txns.where((t) => t.id.startsWith('r-stc-')).length, 1);
  });
}
