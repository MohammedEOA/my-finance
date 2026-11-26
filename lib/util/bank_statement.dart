/// Reading the operations out of a bank statement (a PDF turned into words
/// with their places on the page). Only the date and the amount of each
/// operation matter: descriptions, headers, and anything outside the table
/// are left alone. Works on what any bank prints: the day in any common
/// order, debit/credit/balance columns in any order or language, and amounts
/// written with a point for decimals (4.000 is four riyals) and commas for
/// thousands.
library;

import 'arabic_forms.dart';

/// One word of the statement and where it is (page units, y grows down).
class StmtWord {
  final String text;
  final double left, top, right, bottom;
  final int page;
  const StmtWord(this.text, this.left, this.top, this.right, this.bottom, {this.page = 0});
  double get x => (left + right) / 2;
  double get y => (top + bottom) / 2;
  double get h => bottom - top;
}

/// One operation of the statement: [amount] in halalas, + into the account, − out of it.
class StmtRow {
  final DateTime date;
  final int amount;
  final int? balance;
  const StmtRow(this.date, this.amount, {this.balance});

  String get day => '${date.year}-${date.month.toString().padLeft(2, '0')}-${date.day.toString().padLeft(2, '0')}';

  Map<String, Object?> toJson() => {'d': day, 'a': amount, if (balance != null) 'b': balance};
  factory StmtRow.fromJson(Map<String, dynamic> m) =>
      StmtRow(DateTime.parse(m['d'] as String), m['a'] as int, balance: m['b'] as int?);

  @override
  String toString() => '$day ${amount / 100} ${balance == null ? '' : '(${balance! / 100})'}';
}

const _arabicDigits = '٠١٢٣٤٥٦٧٨٩';
const _persianDigits = '۰۱۲۳۴۵۶۷۸۹';

String _latin(String s) {
  final b = StringBuffer();
  for (final ch in plainArabic(s).runes) {
    final c = String.fromCharCode(ch);
    final i = _arabicDigits.indexOf(c), j = _persianDigits.indexOf(c);
    b.write(i >= 0 ? '$i' : (j >= 0 ? '$j' : (c == '٫' ? '.' : (c == '٬' ? ',' : c))));
  }
  return b.toString();
}

final _amountRe = RegExp(r'^\(?([-−+]?)\(?((?:\d{1,3}(?:,\d{3})+)|\d+)\.(\d{1,3})\)?([-−]?)\)?$');

/// An amount in halalas, or null when [text] is not one. A decimal point is
/// required (reference and card numbers have none); commas are thousands.
/// `4.000` is 4 riyals, `-1.00` and `1.00-` are minus one.
int? parseStmtAmount(String text) {
  var t = _latin(text).trim().replaceAll(RegExp(r'(SAR|SR|ر\.?س\.?|ريال)', caseSensitive: false), '').trim();
  if (t.isEmpty) return null;
  final m = _amountRe.firstMatch(t);
  if (m == null) return null;
  final whole = int.parse(m.group(2)!.replaceAll(',', ''));
  final frac = m.group(3)!;
  // To halalas: the first two decimals; a third one (4.000) is rounded.
  final f = int.parse(frac.padRight(3, '0'));
  final v = whole * 100 + (f / 10).round();
  final neg = m.group(1) == '-' || m.group(1) == '−' || m.group(4)!.isNotEmpty || t.startsWith('(');
  return neg ? -v : v;
}

final _ymd = RegExp(r'(\d{4})[-/.](\d{1,2})[-/.](\d{1,2})');
final _dmy = RegExp(r'(\d{1,2})[-/.](\d{1,2})[-/.](\d{4})');

const _months = {
  'jan': 1,
  'feb': 2,
  'mar': 3,
  'apr': 4,
  'may': 5,
  'jun': 6,
  'jul': 7,
  'aug': 8,
  'sep': 9,
  'oct': 10,
  'nov': 11,
  'dec': 12,
  'يناير': 1,
  'فبراير': 2,
  'مارس': 3,
  'أبريل': 4,
  'ابريل': 4,
  'إبريل': 4,
  'مايو': 5,
  'يونيو': 6,
  'يوليو': 7,
  'أغسطس': 8,
  'اغسطس': 8,
  'سبتمبر': 9,
  'أكتوبر': 10,
  'اكتوبر': 10,
  'نوفمبر': 11,
  'ديسمبر': 12,
};
final _monthNames = _months.keys.join('|');
// 22 Nov 2026, 22-NOV-26, 22نوفمبر2026; Nov 22, 2026.
final _dMonY = RegExp(
  '(\\d{1,2})[\\s\\-/.,]*($_monthNames)[a-z]*[\\s\\-/.,]*(\\d{4}|\\d{2})(?!\\d)',
  caseSensitive: false,
);
final _monDY = RegExp('($_monthNames)[a-z]*[\\s\\-/.,]*(\\d{1,2})[\\s,]+(\\d{4})(?!\\d)', caseSensitive: false);

int _year(String y) => y.length == 2 ? 2000 + int.parse(y) : int.parse(y);

/// A Gregorian date in [text] (hijri ones, two-digit years and times are not,
/// except with the month's name: 22-Nov-26).
DateTime? parseStmtDate(String text) {
  final t = _latin(text);
  for (final m in _dMonY.allMatches(t)) {
    final d = _date(_year(m.group(3)!), _months[m.group(2)!.toLowerCase()]!, int.parse(m.group(1)!));
    if (d != null) return d;
  }
  for (final m in _monDY.allMatches(t)) {
    final d = _date(int.parse(m.group(3)!), _months[m.group(1)!.toLowerCase()]!, int.parse(m.group(2)!));
    if (d != null) return d;
  }
  for (final m in _ymd.allMatches(t)) {
    final d = _date(int.parse(m.group(1)!), int.parse(m.group(2)!), int.parse(m.group(3)!));
    if (d != null) return d;
  }
  for (final m in _dmy.allMatches(t)) {
    final a = int.parse(m.group(1)!), b = int.parse(m.group(2)!), y = int.parse(m.group(3)!);
    // Day first, as Saudi banks print it; month first only when it can't be a month.
    final d = b > 12 ? _date(y, a, b) : _date(y, b, a);
    if (d != null) return d;
  }
  return null;
}

final _shortDmy = RegExp(r'^(\d{1,2})[-/.](\d{1,2})[-/.](\d{2})$');

/// A day with a two-digit year (22/11/26), taken only as a whole word on a
/// line of the table that has amounts, and only when no full date is found.
DateTime? parseShortStmtDate(String text) {
  final m = _shortDmy.firstMatch(_latin(text).trim());
  if (m == null) return null;
  final a = int.parse(m.group(1)!), b = int.parse(m.group(2)!), y = 2000 + int.parse(m.group(3)!);
  return b > 12 ? _date(y, a, b) : _date(y, b, a);
}

final _wholeRe = RegExp(r'^\(?([-−+]?)((?:\d{1,3}(?:,\d{3})+)|\d{1,6})([-−]?)\)?$');

/// A whole amount without decimals (1,250, 50, -50, +75), only trusted under a money column.
int? _wholeAmount(String text) {
  final t = _latin(text).trim().replaceAll(RegExp(r'(SAR|SR|ر\.?س\.?|ريال)', caseSensitive: false), '').trim();
  final m = _wholeRe.firstMatch(t);
  if (m == null) return null;
  final v = int.parse(m.group(2)!.replaceAll(',', '')) * 100;
  final neg = m.group(1) == '-' || m.group(1) == '−' || m.group(3)!.isNotEmpty || t.startsWith('(');
  return neg ? -v : v;
}

DateTime? _date(int y, int m, int d) {
  if (y < 2000 || y > 2100 || m < 1 || m > 12 || d < 1 || d > 31) return null;
  final v = DateTime(y, m, d);
  return v.month == m ? v : null;
}

enum _Col { debit, credit, balance, amount }

bool _arabic(String k) => k.runes.any((c) => c >= 0x600 && c <= 0x6FF);

/// The Arabic letters of [w] but lam, sorted (hamza forms of alef as alef).
String _letters(String w) {
  final l = [
    for (final c in w.replaceAll(RegExp('[أإآ]'), 'ا').runes)
      if (c >= 0x621 && c <= 0x64A && c != 0x644) c,
  ]..sort();
  return String.fromCharCodes(l);
}

_Col? _header(String w) {
  final t = plainArabic(w).toLowerCase().replaceAll('ـ', '').replaceAll(RegExp(r'[^a-z؀-ۿ]'), '');
  if (t.isEmpty) return null;
  final r = String.fromCharCodes(t.runes.toList().reversed); // Arabic may come out reversed
  // Some PDFs give an Arabic word's letters out of order, with the lam lost to
  // a stray glyph (ﺍǄﺒﻤǁﻎ for المبلغ): the same letters but lam, in any order.
  final loose = _letters(t);
  bool has(List<String> keys) => keys.any(
    (k) =>
        t == k || r == k || t.startsWith(k) && k.length > 4 || loose.length >= 3 && _arabic(k) && loose == _letters(k),
  );
  if (has([
    'debit',
    'debits',
    'withdrawal',
    'withdrawals',
    'مدين',
    'سحب',
    'المدين',
    'السحب',
    'سحوبات',
    'مسحوبات',
    'المسحوبات',
    'السحوبات',
  ])) {
    return _Col.debit;
  }
  if (has([
    'credit',
    'credits',
    'deposit',
    'deposits',
    'دائن',
    'إيداع',
    'ايداع',
    'الدائن',
    'الإيداع',
    'الايداع',
    'إيداعات',
    'الإيداعات',
    'الايداعات',
    'ايداعات',
  ])) {
    return _Col.credit;
  }
  if (has(['balance', 'الرصيد', 'رصيد'])) return _Col.balance;
  // One column for both ways, with a sign (or fixed by the balances).
  if (has(['amount', 'المبلغ', 'مبلغ'])) return _Col.amount;
  return null;
}

_Col? _twoWords(String w) => switch (w.toLowerCase().replaceAll(RegExp(r'[^a-z]'), '')) {
  'moneyin' || 'paidin' => _Col.credit,
  'moneyout' || 'paidout' => _Col.debit,
  _ => null,
};

/// [w] sits under one of the money columns (within a third of the gap between two).
bool _nearColumn(Map<_Col, double> cols, StmtWord w) {
  final xs = cols.values.toList()..sort();
  var gap = double.infinity;
  for (var i = 1; i < xs.length; i++) {
    if (xs[i] - xs[i - 1] < gap) gap = xs[i] - xs[i - 1];
  }
  final near = cols.values.map((cx) => (cx - w.x).abs()).reduce((a, b) => a < b ? a : b);
  return gap.isFinite && near < gap / 3;
}

/// A minus printed apart from its number («- 33.75», or after it in Arabic):
/// joined to the amount it touches on the same line.
List<StmtWord> _joinSigns(List<StmtWord> words) {
  final out = <StmtWord>[];
  final used = <int>{};
  final signs = <int>[];
  for (var i = 0; i < words.length; i++) {
    final t = words[i].text.trim();
    if (t == '-' || t == '−') signs.add(i);
  }
  if (signs.isEmpty) return words;
  final negated = <int>{};
  for (final i in signs) {
    final m = words[i];
    final gap = m.h * 0.5 + 1;
    for (var j = 0; j < words.length; j++) {
      final w = words[j];
      if (j == i || negated.contains(j) || w.page != m.page || (w.y - m.y).abs() > m.h * 0.6) continue;
      final touches = (w.left - m.right).abs() <= gap || (m.left - w.right).abs() <= gap;
      final v = parseStmtAmount(w.text);
      if (touches && v != null && v > 0) {
        negated.add(j);
        used.add(i);
        break;
      }
    }
  }
  for (var i = 0; i < words.length; i++) {
    if (used.contains(i)) continue;
    final w = words[i];
    out.add(negated.contains(i) ? StmtWord('-${w.text.trim()}', w.left, w.top, w.right, w.bottom, page: w.page) : w);
  }
  return out;
}

/// The operations of a statement, in the order printed.
///
/// [skipped] gets how many dated lines between the first and the last
/// operation had no amount that could be read (a statement read only in part).
///
/// [missingPages] gets the pages (from 1, of [pageCount]) with no operation
/// read and fewer than three lines of text where the table sits on the other
/// pages (a header, a footer, a watermark), so the table is likely a picture. A page of terms
/// (text across the page) is not one.
List<StmtRow> parseStatement(
  List<StmtWord> words0, {
  void Function(int skipped)? skipped,
  int pageCount = 0,
  void Function(List<int> pages)? missingPages,
}) {
  if (words0.isEmpty) return const [];
  final words = _joinSigns(words0);
  // Lines: words whose middles are at the same height on the same page.
  final sorted = [...words]..sort((a, b) => a.page != b.page ? a.page - b.page : a.y.compareTo(b.y));
  final lines = <List<StmtWord>>[];
  for (final w in sorted) {
    final last = lines.isEmpty ? null : lines.last;
    if (last != null &&
        last.first.page == w.page &&
        (w.y - last.first.y).abs() < (w.h < last.first.h ? w.h : last.first.h) * 0.6) {
      last.add(w);
    } else {
      lines.add([w]);
    }
  }

  // The columns, from the header (kept for the following pages too). When the
  // statement has a header, nothing before it is read (a summary at the top:
  // the period, the opening balance).
  // A column's name may be two words («Money In», «Paid Out»).
  Map<_Col, double> headsOf(List<StmtWord> line) {
    final heads = <_Col, double>{};
    final byX = [...line]..sort((a, b) => a.left.compareTo(b.left));
    for (var i = 0; i < byX.length; i++) {
      final w = byX[i];
      final c = _header(w.text);
      if (c != null) {
        heads.putIfAbsent(c, () => w.x);
      } else if (i + 1 < byX.length) {
        final n = byX[i + 1];
        final two = _twoWords('${w.text}${n.text}') ?? _twoWords('${n.text}${w.text}');
        if (two != null) heads.putIfAbsent(two, () => (w.left + n.right) / 2);
      }
    }
    return heads;
  }

  final headerPages = {
    for (final l in lines)
      if (headsOf(l).length >= 2) l.first.page,
  };
  final hasHeader = headerPages.isNotEmpty;
  // On a page that prints the header again, what is above it (the bank's name,
  // «Statement period: 01/11 - 30/11») is not the table.
  int? page;
  var headerHere = false;
  final cols = <_Col, double>{};
  // Every line of the table: its date (if any) and its numbers in the money columns.
  final found =
      <
        ({
          int page,
          double y,
          double h,
          DateTime? date,
          double? dx,
          double dw,
          List<(double, int)> nums,
          Map<_Col, double> cols,
        })
      >[];
  for (final line in lines) {
    if (line.first.page != page) {
      page = line.first.page;
      headerHere = false;
    }
    final heads = headsOf(line);
    if (heads.length >= 2) {
      cols
        ..clear()
        ..addAll(heads);
      headerHere = true;
      continue;
    }
    if (hasHeader && cols.isEmpty) continue;
    if (headerPages.contains(page) && !headerHere) continue;
    DateTime? date;
    StmtWord? dateWord; // where the date is: the table's date column
    for (final w in line) {
      if (date != null) break;
      date = parseStmtDate(w.text);
      if (date != null) dateWord = w;
    }
    // A date split into words ("2026 / 10 / 05")?
    date ??= parseStmtDate((line.toList()..sort((a, b) => a.left.compareTo(b.left))).map((w) => w.text).join());
    final nums = <(double, int)>[];
    for (final w in line) {
      var v = parseStmtAmount(w.text);
      if (v == null && cols.length >= 2) {
        // Whole riyals without decimals: only right under a money column.
        final whole = _wholeAmount(w.text);
        if (whole != null && _nearColumn(cols, w)) v = whole;
      }
      if (v == null) continue;
      // With columns known, a number far from all of them is not in the table.
      if (cols.length >= 2) {
        final xs = cols.values.toList()..sort();
        var gap = double.infinity;
        for (var i = 1; i < xs.length; i++) {
          if (xs[i] - xs[i - 1] < gap) gap = xs[i] - xs[i - 1];
        }
        final near = cols.values.map((cx) => (cx - w.x).abs()).reduce((a, b) => a < b ? a : b);
        if (gap.isFinite && near > gap * 1.2) continue;
      }
      nums.add((w.x, v));
    }
    if (date == null && nums.isNotEmpty) {
      for (final w in line) {
        date ??= parseShortStmtDate(w.text);
      }
    }
    if (date == null && (nums.isEmpty || cols.length < 2)) continue; // a description going on, a footer
    final h = line.map((w) => w.h).reduce((a, b) => a > b ? a : b);
    found.add((
      page: line.first.page,
      y: line.first.y,
      h: h,
      date: date,
      dx: dateWord?.x,
      dw: dateWord == null ? 0 : dateWord.right - dateWord.left,
      nums: nums,
      cols: Map.of(cols),
    ));
  }
  // A row taller than one line: its amounts may sit a line or two away from
  // its date (centred in the row). They go with the nearest date.
  final extra = <int, List<(double, int)>>{};
  for (var i = 0; i < found.length; i++) {
    final f = found[i];
    if (f.date != null) continue;
    int? best;
    var dist = double.infinity;
    for (var j = 0; j < found.length; j++) {
      final g = found[j];
      if (g.date == null || g.page != f.page) continue;
      final d = (g.y - f.y).abs();
      if (d < dist) {
        dist = d;
        best = j;
      }
    }
    if (best != null && dist < f.h * 4) extra.putIfAbsent(best, () => []).addAll(f.nums);
  }
  final rows = <({int seq, DateTime date, List<(double, int)> nums, Map<_Col, double> cols})>[];
  // Dated lines of the table whose amount could not be read: an empty one (no
  // number) or one with only its balance.
  final missed = <({int seq, bool empty})>[];
  for (var i = 0; i < found.length; i++) {
    final f = found[i];
    if (f.date == null) continue;
    final nums = [...f.nums, ...?extra[i]];
    if (nums.isEmpty) {
      missed.add((seq: i, empty: true));
      continue;
    }
    rows.add((seq: i, date: f.date!, nums: nums, cols: f.cols));
  }

  // Each number to its column (the nearest header), else guessed below.
  final out = <({DateTime date, int? amount, int? balance, List<int> raw})>[];
  final readSeq = <int>[];
  for (final r in rows) {
    int? amount, balance;
    if (r.cols.length >= 2) {
      for (final (x, v) in r.nums) {
        _Col? best;
        var dist = double.infinity;
        r.cols.forEach((c, cx) {
          if ((cx - x).abs() < dist) {
            dist = (cx - x).abs();
            best = c;
          }
        });
        switch (best) {
          case _Col.balance:
            balance = v;
          case _Col.debit:
            if (v != 0) amount = -v.abs();
          case _Col.credit:
            if (v != 0) amount = v.abs();
          case _Col.amount:
            if (v != 0) amount = v;
          case null:
            break;
        }
      }
    }
    // Under known columns, a row with only its balance read has no amount to
    // guess: the balance is never taken for the operation.
    if (r.cols.length >= 2 && amount == null) {
      if (balance != null) missed.add((seq: r.seq, empty: false));
      continue;
    }
    readSeq.add(r.seq);
    out.add((date: r.date, amount: amount, balance: balance, raw: [for (final n in r.nums) n.$2]));
  }
  if (missingPages != null) {
    final readPages = {for (final k in readSeq) found[k].page};
    final ys = [for (final k in readSeq) found[k].y];
    final out = <int>[];
    if (ys.isNotEmpty) {
      final h = found[readSeq.first].h;
      final top = ys.reduce((a, b) => a < b ? a : b) - h * 2, bottom = ys.reduce((a, b) => a > b ? a : b) + h * 2;
      for (var p = 0; p < pageCount; p++) {
        if (readPages.contains(p)) continue;
        // Lines of text in the table's band: a watermark or a stamp is one or
        // two; a table or a page of terms has many.
        final inTable = lines.where(
          (l) => l.first.page == p && l.any((w) => w.text.trim().isNotEmpty) && l.first.y >= top && l.first.y <= bottom,
        );
        if (inTable.length < 3) out.add(p + 1);
      }
    }
    missingPages(out);
  }
  if (skipped != null) {
    // A missed line counts between two operations; at either end of the table
    // only an empty one with its date in the date column (not the opening or
    // closing balance line, nor the printed-on day of the footer).
    // The date column: where the read operations have their dates.
    final xs = [
      for (final k in readSeq)
        if (found[k].dx != null) found[k].dx!,
    ]..sort();
    final dateX = xs.isEmpty ? null : xs[xs.length ~/ 2];
    var n = 0;
    for (final m in missed) {
      final between = readSeq.isNotEmpty && readSeq.first < m.seq && readSeq.last > m.seq;
      final f = found[m.seq];
      // At an end: an empty line whose date is in the table's date column.
      final inColumn = dateX != null && f.dx != null && (f.dx! - dateX).abs() < f.dw / 2;
      // A line with only its balance, between two operations; an empty one only
      // with its date in the date column (not a «printed on» day in a footer).
      if (m.empty ? inColumn : between) n++;
    }
    skipped(n);
  }

  // Rows the columns could not explain: [amount, balance] in one order or the other.
  final unknown = out.where((r) => r.amount == null).length;
  if (unknown > 0) {
    // Which of two numbers is the balance: the choice where balances follow amounts more often.
    int fits(bool balanceLast) {
      var n = 0;
      int? prev;
      for (final r in out) {
        if (r.raw.length < 2) continue;
        final bal = balanceLast ? r.raw.last : r.raw.first;
        final amt = balanceLast ? r.raw.first : r.raw.last;
        if (prev != null && ((bal - prev).abs() == amt.abs())) n++;
        prev = bal;
      }
      return n;
    }

    final balanceLast = fits(true) >= fits(false);
    for (var i = 0; i < out.length; i++) {
      final r = out[i];
      if (r.amount != null) continue;
      if (r.raw.length >= 2) {
        out[i] = (
          date: r.date,
          amount: balanceLast ? r.raw.first : r.raw.last,
          balance: balanceLast ? r.raw.last : r.raw.first,
          raw: r.raw,
        );
      } else {
        out[i] = (date: r.date, amount: r.raw.single, balance: null, raw: r.raw);
      }
    }
  }

  // The balances say which way money went: newest first or oldest first,
  // the change between two balances is the operation (this fixes the sign).
  final list = [
    for (final r in out)
      if (r.amount != null && r.amount != 0) r,
  ];
  int score(bool newestFirst) {
    var n = 0;
    for (var i = 1; i < list.length; i++) {
      final a = list[i - 1], b = list[i];
      if (a.balance == null || b.balance == null) continue;
      final change = newestFirst ? a.balance! - b.balance! : b.balance! - a.balance!;
      final amt = newestFirst ? a.amount! : b.amount!;
      if (change.abs() == amt.abs() && change != 0) n++;
    }
    return n;
  }

  final newestFirst = score(true) > score(false);
  final result = <StmtRow>[];
  for (var i = 0; i < list.length; i++) {
    final r = list[i];
    var amount = r.amount!;
    final j = newestFirst ? i + 1 : i - 1;
    if (j >= 0 && j < list.length && r.balance != null && list[j].balance != null) {
      final change = r.balance! - list[j].balance!;
      if (change.abs() == amount.abs() && change != 0) amount = change;
    }
    result.add(StmtRow(r.date, amount, balance: r.balance));
  }
  return result;
}

/// What the reader saw in a statement it could not read, without its amounts
/// or descriptions (for the error log on the phone): counts and column names.
String statementShape(List<StmtWord> words) {
  final heads = {for (final w in words) ?_header(w.text)};
  final dates = words.where((w) => parseStmtDate(w.text) != null || parseShortStmtDate(w.text) != null).length;
  final amounts = words.where((w) => parseStmtAmount(w.text) != null).length;
  final presentation = words.any((w) => w.text.runes.any((r) => r >= 0xFB50 && r <= 0xFEFF));
  return 'words ${words.length}, pages ${{for (final w in words) w.page}.length}, dates $dates, amounts $amounts, '
      'columns ${heads.map((c) => c.name).join('/')}${presentation ? ', arabic forms' : ''}';
}
