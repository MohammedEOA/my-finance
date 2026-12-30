// Helpers for the trips (مشاوير) part, ported from the standalone app.
import 'package:intl/intl.dart';
import '../util/format.dart' show uiLocale;

final _money = NumberFormat('#,##0.##', 'en');

/// Amounts in halalas, written the way the WhatsApp messages say them ("150 ريال").
String tripMoney(int halalas, {bool withCurrency = true}) {
  final text = _money.format(halalas / 100);
  return withCurrency ? '$text ريال' : text;
}

/// What WhatsApp puts before each copied message: «[٣٠/١٢، ٢٠:٤٢] الاسم: »
/// (with invisible direction marks, seconds or am/pm in some phones).
final _chatStamp = RegExp(
  '^[\\s\u200e\u200f\u202a-\u202e\u2066-\u2069]*'
  r'\[[^\]\n]*[\d٠-٩]+\s*[/.\-][^\]\n]*[\d٠-٩]{1,2}:[\d٠-٩]{2}[^\]\n]*\]'
  r'(?:[^:\n\[]{1,60}:(?=\s|$))?[^\S\n]*',
  multiLine: true,
);

/// A pasted chat without who sent each message and when.
String withoutChatStamps(String text) =>
    text.contains('[') && _chatStamp.hasMatch(text) ? text.replaceAll(_chatStamp, '\n').trim() : text;

/// Western digits for Arabic-Indic ones, so numbers can be read.
String westernDigits(String s) {
  final b = StringBuffer();
  for (final r in s.runes) {
    if (r >= 0x660 && r <= 0x669) {
      b.writeCharCode(r - 0x660 + 48);
    } else if (r >= 0x6F0 && r <= 0x6F9) {
      b.writeCharCode(r - 0x6F0 + 48);
    } else if (r == 0x66B) {
      b.write('.');
    } else if (r == 0x66C) {
      b.write(',');
    } else {
      b.writeCharCode(r);
    }
  }
  return b.toString();
}

String formatWhen(DateTime d) => '${DateFormat('EEEE d/M', uiLocale).format(d)} ${DateFormat('h:mm a', uiLocale).format(d)}'
    .replaceAllMapped(RegExp('[٠-٩]'), (m) => westernDigits(m[0]!));

/// «6:35 مساءً»: a time of day as the customer message says it.
String clockText(DateTime t) {
  final h = t.hour % 12 == 0 ? 12 : t.hour % 12;
  return '$h:${t.minute.toString().padLeft(2, '0')} ${t.hour < 12 ? 'صباحاً' : 'مساءً'}';
}
