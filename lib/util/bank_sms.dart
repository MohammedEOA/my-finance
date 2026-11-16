import '../data/models.dart';

/// What could be read from a bank's text message.
class BankSms {
  final int amount; // halalas
  final TxnKind? kind;
  final String merchant;

  /// Last four digits of the card or account, when the message has them.
  final String? last4;
  const BankSms(this.amount, this.kind, this.merchant, this.last4);
}

const _income = [
  'ايداع',
  'وارده',
  'راتب',
  'استرداد',
  'مسترد',
  'اضافه',
  'deposit',
  'received',
  'credit',
  'refund',
  'salary',
];
const _expense = [
  'شراء',
  'خصم',
  'سحب',
  'صادره',
  'سداد',
  'مدفوعات',
  'دفع',
  'purchase',
  'withdraw',
  'debit',
  'payment',
  'pos',
  'paid',
];

String _digits(String s) {
  const arabic = '٠١٢٣٤٥٦٧٨٩';
  for (var i = 0; i < 10; i++) {
    s = s.replaceAll(arabic[i], '$i');
  }
  return s.replaceAll('٫', '.').replaceAll('٬', ',');
}

/// Reads a purchase, transfer or deposit message from a Saudi bank (Arabic or
/// English). Returns null when no amount in riyals is found.
BankSms? parseBankSms(String raw) {
  final text = _digits(raw).replaceAll('\r', '');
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

  final folded = text.toLowerCase().replaceAll(RegExp('[أإآ]'), 'ا').replaceAll('ة', 'ه').replaceAll('ى', 'ي');
  // The first lines say what happened; later ones may mention the balance.
  final head = folded.split('\n').take(2).join(' ');
  TxnKind? kindIn(String s) {
    if (_income.any(s.contains)) return TxnKind.income;
    if (_expense.any(s.contains)) return TxnKind.expense;
    return null;
  }

  final kind = kindIn(head) ?? kindIn(folded);

  var merchant = '';
  for (final p in [
    RegExp(r'(?:لدى|عند|لدي)\s*[:：]?\s*([^\n;]+)'),
    RegExp(r'\bat\s*[:：]?\s*([^\n;]+)', caseSensitive: false),
    RegExp(r'(?:الى|إلى|الي)\s*[:：]\s*([^\d\n;*][^\n;]*)'),
    RegExp(r'(?:من)\s*[:：]\s*([^\d\n;*][^\n;]*)'),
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

  final card = RegExp(
    r'(?:بطاقة|البطاقة|حساب|الحساب|من|card|account|acct|a/c)\s*[:：]?\s*(?:رقم\s*)?[*xX•.\s]{0,10}(\d{4})(?!\d)',
    caseSensitive: false,
  ).firstMatch(text);

  return BankSms((value * 100).round(), kind, merchant, card?.group(1));
}
