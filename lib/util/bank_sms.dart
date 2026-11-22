import '../data/models.dart';

/// What could be read from a bank's text message.
class BankSms {
  final int amount; // halalas
  final TxnKind? kind;
  final String merchant;

  /// Last four digits of the card or account the money left or reached.
  final String? last4;

  /// Last four digits of the other side of a transfer (one of mine, maybe).
  final String? otherLast4;

  /// When the operation happened, when the message says so.
  final DateTime? date;

  /// Cash taken from an ATM: a transfer from the bank account to cash.
  final bool withdrawal;

  /// A transfer between accounts (in or out), not a purchase.
  final bool transfer;

  const BankSms(
    this.amount,
    this.kind,
    this.merchant,
    this.last4, {
    this.otherLast4,
    this.date,
    this.withdrawal = false,
    this.transfer = false,
  });
}

const _income = [
  'ايداع',
  'وارده',
  'راتب',
  'استرداد',
  'مسترد',
  'اعاده مبلغ',
  'اعاده اموال',
  'ارجاع',
  'اضافه اموال',
  'شحن محفظتك',
  'شحن رصيدك',
  'تم شحن حسابك',
  'reversal',
  'top up of your wallet',
  'اضافه',
  'deposit',
  'received',
  'credit',
  'refund',
  'salary',
  'incoming',
];
const _expense = [
  'شراء',
  'خصم',
  'صادره',
  'سداد',
  'مدفوعات',
  'دفع',
  'purchase',
  'debit',
  'payment',
  'pos',
  'paid',
  'outgoing',
  'شحن',
  'top up',
  'topup',
];
const _withdraw = ['سحب', 'صراف', 'withdraw', 'atm', 'cash'];

/// Notices about a payment that has not happened yet (an order, a bill due).
const _notices = [
  'قادمه',
  'مستحقه خلال',
  'مستحق خلال',
  'سيتم',
  'تذكير',
  'موعد استحقاق',
  'upcoming',
  'due in',
  'due on',
  'due date',
  'reminder',
  'will be',
];
final _account = RegExp(
  r'(\*+\s*\d{3,4}|\d{4}\s*\*|بطاقه|حساب|مدي|فيزا|ماستر|محفظه|card|account|acct|a/c|iban|mada|visa|mastercard|apple pay|wallet)',
);
const _codes = ['رمز التحقق', 'رمز التفعيل', 'otp', 'verification code'];
const _maybeCodes = ['كلمه المرور', 'لا تشارك'];

String _digits(String s) {
  const arabic = '٠١٢٣٤٥٦٧٨٩';
  for (var i = 0; i < 10; i++) {
    s = s.replaceAll(arabic[i], '$i');
  }
  return s.replaceAll('٫', '.').replaceAll('٬', ',');
}

String _fold(String s) => s.toLowerCase().replaceAll(RegExp('[أإآ]'), 'ا').replaceAll('ة', 'ه').replaceAll('ى', 'ي');

/// The date written in the message. Banks write it in different orders
/// (25-11-16, 16/11/2025, 2025-11-16 …): the reading closest to [now] that
/// is not in the future wins.
DateTime? _date(String text, DateTime now) {
  final m = RegExp(r'(\d{1,4})[-/.](\d{1,2})[-/.](\d{1,4})(?:\s*[,،]?\s*(?:في|at)?\s*(\d{1,2}):(\d{2}))?')
      .firstMatch(text);
  if (m == null) return null;
  final a = int.parse(m.group(1)!), b = int.parse(m.group(2)!), c = int.parse(m.group(3)!);
  final h = int.tryParse(m.group(4) ?? '') ?? 0, min = int.tryParse(m.group(5) ?? '') ?? 0;
  int year(int y) => y < 100 ? 2000 + y : y;
  final options = <DateTime>[
    if (m.group(1)!.length == 4 || a > 31) DateTime(year(a), b, c, h, min), // y-m-d
    if (m.group(3)!.length == 4 || c > 31) DateTime(year(c), b, a, h, min), // d-m-y
    if (m.group(1)!.length <= 2 && m.group(3)!.length <= 2) ...[
      DateTime(year(a), b, c, h, min),
      DateTime(year(c), b, a, h, min),
    ],
  ];
  DateTime? best;
  for (final d in options) {
    // DateTime rolls over bad values (month 13): keep only real dates.
    if (d.month != b || d.isAfter(now.add(const Duration(days: 1)))) continue;
    if (now.difference(d).inDays > 400) continue;
    if (best == null || now.difference(d).abs() < now.difference(best).abs()) best = d;
  }
  return best;
}

/// Reads a purchase, withdrawal, transfer or deposit message from a Saudi
/// bank (Arabic or English). Returns null when it is not one (no amount in
/// riyals, or a verification code).
BankSms? parseBankSms(String raw, {DateTime? now}) {
  final text = _digits(raw).replaceAll('\r', '');
  final folded = _fold(text);
  // A code for a purchase is still a code: never read it as a transaction.
  if (_codes.any(folded.contains)) return null;
  if (_maybeCodes.any(folded.contains) && !folded.contains('شراء') && !folded.contains('purchase')) return null;
  // «دفعة قادمة … مستحقة خلال يومين» announces a payment; nothing was paid yet.
  if (_notices.any(folded.contains)) return null;
  const cur = r'(?:SAR|SR|ر\.?\s?س\.?|ريال)';
  const num = r'(\d[\d,]*(?:\.\d+)?)';
  // The amount named as such wins over other sums (fees, balance).
  final patterns = [
    RegExp('(?:مبلغ|بمبلغ|المبلغ|amount|of)\\s*[:：]?\\s*$cur?\\s*$num', caseSensitive: false),
    RegExp('$cur\\s*$num', caseSensitive: false),
    RegExp('$num\\s*$cur', caseSensitive: false),
  ];
  double? value;
  for (final p in patterns) {
    final m = p.firstMatch(text);
    if (m == null) continue;
    value = double.tryParse(m.group(1)!.replaceAll(',', ''));
    if (value != null && value > 0) break;
  }
  if (value == null || value <= 0) return null;

  // The first lines say what happened; later ones may mention the balance.
  final head = folded.split('\n').take(2).join(' ');
  final withdrawal = _withdraw.any(head.contains) && !head.contains('ايداع') && !head.contains('deposit');
  final transfer = head.contains('حوال') || head.contains('تحويل') || head.contains('transfer');
  TxnKind? kindIn(String s) {
    if (_income.any(s.contains)) return TxnKind.income;
    if (_expense.any(s.contains)) return TxnKind.expense;
    return null;
  }

  final kind = withdrawal ? TxnKind.transfer : kindIn(head) ?? kindIn(folded);

  var merchant = '';
  if (!withdrawal) {
    for (final p in [
      RegExp(r'(?:لدى|عند|لدي)\s*[:：]?\s*([^\n;]+)'),
      RegExp(r'\bat\s*[:：]?\s*([^\n;]+)', caseSensitive: false),
      RegExp(r'(?:الى|إلى|الي|المستفيد)\s*[:：]\s*([^\d\n;*][^\n;]*)'),
      RegExp(r'(?:من|المرسل)\s*[:：]\s*([^\d\n;*][^\n;]*)'),
      // «من1234; فلان الفلاني»: the sender's name after their account.
      RegExp(r'(?:من|المرسل)\s*[:：]?\s*[\d*xX×•]{3,}\s*;\s*([^\d\n;*][^\n;]*)'),
      RegExp(r'\b(?:to|from)\s*[:：]\s*([^\d\n;*][^\n;]*)', caseSensitive: false),
    ]) {
      final m = p.firstMatch(text);
      if (m != null) {
        merchant = m.group(1)!.trim();
        break;
      }
    }
    // Drop what follows the name on the same line (date, card).
    merchant = merchant.split(RegExp(r'\s+(?:في|بتاريخ|on|with|ببطاقة|من بطاقة)\s')).first.trim();
    if (merchant.length > 40) merchant = merchant.substring(0, 40).trim();
  }

  // Card or account numbers: the first is mine; after «إلى/to» is the other side.
  const masked = r'[*xX×•.\s]{0,10}(\d{4})(?!\d)';
  // «لـ1234» at a line's start: the account the money reached (mine); «من»
  // is then the sender's.
  final reached = RegExp('(?:^|\n)\\s*لـ?\\s*[:：]?\\s*$masked').firstMatch(text);
  final mine0 =
      RegExp(
        '(?:بطاقة|البطاقة|مدى|حساب|الحساب|من|card|account|acct|a/c|from)\\s*[:：]?\\s*(?:رقم\\s*)?$masked',
        caseSensitive: false,
      ).firstMatch(text) ??
      // Some banks show only 3 digits of the account («من:848»); only after a colon,
      // so «أكثر من 500 ريال» is not taken for an account.
      RegExp(r'(?:من|حساب|بطاقة|from|account|card)\s*[:：]\s*(\d{3})(?!\d)', caseSensitive: false).firstMatch(text);
  final other0 = RegExp(
    '(?:الى|إلى|الي|لحساب|المستفيد|to)\\s*[:：]?\\s*(?:حساب\\s*)?(?:رقم\\s*)?$masked',
    caseSensitive: false,
  ).firstMatch(text);
  final mine = reached ?? mine0;
  final other = reached != null ? mine0 : other0;
  // A real bank transaction names the card or account it touched; a shop's or an
  // instalment app's notice (Amazon, Tabby …) does not, whatever its wording.
  if (mine == null && other == null && !_account.hasMatch(folded)) return null;

  return BankSms(
    (value * 100).round(),
    kind,
    merchant,
    mine?.group(1),
    otherLast4: other?.group(1) == mine?.group(1) ? null : other?.group(1),
    date: _date(text, now ?? DateTime.now()),
    withdrawal: withdrawal,
    transfer: transfer,
  );
}

/// The key a place is remembered by: letters only, so «PANDA 0231» and
/// «Panda 0457» (two branches) are the same place. Null when nothing is left.
String? placeKey(String merchant) {
  final k = _fold(_digits(merchant))
      .replaceAll(RegExp(r'[^a-z\u0621-\u064a ]'), ' ')
      .replaceAll(RegExp(r'\s+'), ' ')
      .trim();
  return k.length < 2 ? null : k;
}
