import 'dart:math';

import 'package:flutter/material.dart';
import 'package:intl/intl.dart';

import '../i18n/tr.dart';

/// The eye button on the home screen: hides every amount on screen.
bool amountsHidden = false;

final _money = NumberFormat('#,##0.##', 'en');

/// Amounts are stored as halalas (1 SAR = 100 halalas) to avoid rounding errors.
///
/// While [amountsHidden] is on, amounts shown on screen are replaced by dots;
/// pass `mask: false` for text that leaves the screen (exports, messages).
String formatMoney(int halalas, {bool withCurrency = true, bool mask = true}) {
  if (amountsHidden && mask && withCurrency) return '••••';
  final text = _money.format(halalas / 100);
  return withCurrency ? (Lang.en && mask ? '$text SAR' : '$text ر.س') : text;
}

String normalizeMoneyInput(String input) {
  const arabic = '٠١٢٣٤٥٦٧٨٩';
  var s = input.trim();
  for (var i = 0; i < 10; i++) {
    s = s.replaceAll(arabic[i], '$i');
  }
  return s.replaceAll('٫', '.').replaceAll('٬', '').replaceAll(',', '');
}

/// Parses user input such as "1,250.5" or Arabic digits "١٢٥٠٫٥" into halalas.
int? parseMoney(String input) {
  final s = normalizeMoneyInput(input);
  final value = double.tryParse(s) ?? _calc(s);
  if (value == null || value <= 0 || value.isNaN || value.isInfinite) return null;
  return (value * 100).round();
}

/// True when [input] is a sum to work out ("35+12.5"), not a plain number.
bool isCalculation(String input) => RegExp(r'\d\s*[-+*/×÷−xX]\s*\d').hasMatch(input);

/// Works out "35+12.5", "120÷3" or "3×18.5−10" (× and ÷ before + and −).
double? _calc(String input) {
  final s = input
      .replaceAll('×', '*')
      .replaceAll(RegExp('[xX]'), '*')
      .replaceAll('÷', '/')
      .replaceAll('−', '-')
      .replaceAll(' ', '');
  if (!RegExp(r'^\d+(\.\d+)?([-+*/]\d+(\.\d+)?)+$').hasMatch(s)) return null;
  final nums = RegExp(r'\d+(\.\d+)?').allMatches(s).map((m) => double.parse(m.group(0)!)).toList();
  final ops = RegExp(r'[-+*/]').allMatches(s).map((m) => m.group(0)!).toList();
  final terms = <double>[nums.first];
  final signs = <String>[];
  for (var i = 0; i < ops.length; i++) {
    final n = nums[i + 1];
    switch (ops[i]) {
      case '*':
        terms[terms.length - 1] *= n;
      case '/':
        if (n == 0) return null;
        terms[terms.length - 1] /= n;
      default:
        signs.add(ops[i]);
        terms.add(n);
    }
  }
  var total = terms.first;
  for (var i = 0; i < signs.length; i++) {
    total += signs[i] == '+' ? terms[i + 1] : -terms[i + 1];
  }
  return total;
}

/// The locale of dates and month names: the app's language.
String get uiLocale => Lang.code.value;

final _day = DateFormat('yyyy-MM-dd');
String dateKey(DateTime d) => _day.format(d);
DateTime parseDateKey(String s) => _day.parse(s);

String formatDayHeader(DateTime d) {
  final today = DateTime.now();
  final t = DateTime(today.year, today.month, today.day);
  final diff = t.difference(DateTime(d.year, d.month, d.day)).inDays;
  if (diff == 0) return 'اليوم';
  if (diff == 1) return 'أمس';
  return DateFormat('EEEE d MMMM y', uiLocale).format(d);
}

String formatMonth(DateTime d) => DateFormat('MMMM y', uiLocale).format(d);
String formatShortDate(DateTime d) => DateFormat('d MMMM y', uiLocale).format(d);
String formatTime(DateTime d) => DateFormat('h:mm a', uiLocale).format(d);

final _rnd = Random.secure();

/// Random 128-bit id, so records created on different phones never collide when syncing.
String newId() {
  final b = List<int>.generate(16, (_) => _rnd.nextInt(256));
  return b.map((x) => x.toRadixString(16).padLeft(2, '0')).join();
}

String nowIso() => DateTime.now().toUtc().toIso8601String();

/// Fixed icon set (constant IconData keeps release builds tree-shakable).
const Map<String, IconData> appIcons = {
  'salary': Icons.work,
  'freelance': Icons.laptop,
  'gift': Icons.card_giftcard,
  'profit': Icons.trending_up,
  'other_in': Icons.add_card,
  'food': Icons.restaurant,
  'grocery': Icons.shopping_cart,
  'transport': Icons.directions_car,
  'fuel': Icons.local_gas_station,
  'home': Icons.home,
  'bills': Icons.receipt_long,
  'phone': Icons.phone_android,
  'health': Icons.local_hospital,
  'education': Icons.school,
  'clothes': Icons.checkroom,
  'family': Icons.family_restroom,
  'fun': Icons.celebration,
  'travel': Icons.flight,
  'charity': Icons.volunteer_activism,
  'subscription': Icons.subscriptions,
  'other_out': Icons.more_horiz,
  'cash': Icons.payments,
  'bank': Icons.account_balance,
  'card': Icons.credit_card,
  'wallet': Icons.account_balance_wallet,
  'savings': Icons.savings,
  'car': Icons.directions_car_filled,
  'house': Icons.house,
  'umbrella': Icons.beach_access,
  'emergency': Icons.health_and_safety,
  'ring': Icons.diamond,
  'kaaba': Icons.mosque,
};

IconData iconFor(String key) => appIcons[key] ?? Icons.category;

const List<int> appColors = [
  0xFF2E7D32,
  0xFF1565C0,
  0xFFC62828,
  0xFFEF6C00,
  0xFF6A1B9A,
  0xFF00838F,
  0xFFAD1457,
  0xFF4E342E,
  0xFF558B2F,
  0xFF283593,
  0xFFF9A825,
  0xFF37474F,
];

final _tashkeel = RegExp('[ً-ْٰـ]');

/// Arabic text folded for searching: ignores diacritics and treats ة/ه,
/// أ/إ/آ/ا, ى/ي and the hamza forms as the same letter.
String foldAr(String s) => s
    .replaceAll(_tashkeel, '')
    .replaceAll(RegExp('[أإآٱ]'), 'ا')
    .replaceAll('ة', 'ه')
    .replaceAll('ى', 'ي')
    .replaceAll('ؤ', 'و')
    .replaceAll('ئ', 'ي')
    .replaceAll('ء', '')
    .toLowerCase()
    .trim();

/// True when [text] contains [query], ignoring the differences [foldAr] ignores.
bool matchesAr(String text, String query) => foldAr(text).contains(foldAr(query));

/// Short amount for chart axes: 950, 5.4k, 1.2M (in riyals).
String formatCompact(num sar) {
  final a = sar.abs();
  final sign = sar < 0 ? '-' : '';
  String trim(double v) => v >= 100 || v == v.roundToDouble() ? v.round().toString() : v.toStringAsFixed(1);
  if (a >= 1000000) return '$sign${trim(a / 1000000)}M';
  if (a >= 1000) return '$sign${trim(a / 1000)}k';
  return '$sign${a.round()}';
}

/// A round step that splits [range] into about [parts] pieces (1, 2 or 5 × 10ⁿ).
double niceStep(double range, [int parts = 4]) {
  if (range <= 0) return 1;
  final raw = range / parts;
  var mag = 1.0;
  while (mag * 10 <= raw) {
    mag *= 10;
  }
  while (mag > raw) {
    mag /= 10;
  }
  for (final m in [1, 2, 5, 10]) {
    if (mag * m >= raw) return mag * m;
  }
  return mag * 10;
}
