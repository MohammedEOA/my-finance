/// Reading the operations out of a bank statement (a PDF turned into words
/// with their places on the page). Only the date and the amount of each
/// operation matter: descriptions, headers, and anything outside the table
/// are left alone. Works on what any bank prints: the day in any common
/// order, debit/credit/balance columns in any order or language, and amounts
/// written with a point for decimals (4.000 is four riyals) and commas for
/// thousands.
library;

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
  for (final ch in s.runes) {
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

/// A Gregorian date in [text] (hijri ones, two-digit years and times are not).
DateTime? parseStmtDate(String text) {
  final t = _latin(text);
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

DateTime? _date(int y, int m, int d) {
  if (y < 2000 || y > 2100 || m < 1 || m > 12 || d < 1 || d > 31) return null;
  final v = DateTime(y, m, d);
  return v.month == m ? v : null;
}

enum _Col { debit, credit, balance }

_Col? _header(String w) {
  final t = w.toLowerCase().replaceAll(RegExp(r'[^a-z؀-ۿ]'), '');
  if (t.isEmpty) return null;
  final r = String.fromCharCodes(t.runes.toList().reversed); // Arabic may come out reversed
  bool has(List<String> keys) => keys.any((k) => t == k || r == k || t.startsWith(k) && k.length > 4);
  if (has(['debit', 'debits', 'withdrawal', 'withdrawals', 'مدين', 'سحب', 'المدين', 'السحب', 'سحوبات', 'مسحوبات'])) {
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
  ])) {
    return _Col.credit;
  }
  if (has(['balance', 'الرصيد', 'رصيد'])) return _Col.balance;
  return null;
}

/// The operations of a statement, in the order printed.
List<StmtRow> parseStatement(List<StmtWord> words) {
  if (words.isEmpty) return const [];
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
  bool isHeader(List<StmtWord> line) => {for (final w in line) ?_header(w.text)}.length >= 2;
  final hasHeader = lines.any(isHeader);
  final cols = <_Col, double>{};
  // Every line of the table: its date (if any) and its numbers in the money columns.
  final found = <({int page, double y, double h, DateTime? date, List<(double, int)> nums, Map<_Col, double> cols})>[];
  for (final line in lines) {
    final heads = <_Col, double>{};
    for (final w in line) {
      final c = _header(w.text);
      if (c != null) heads.putIfAbsent(c, () => w.x);
    }
    if (heads.length >= 2) {
      cols
        ..clear()
        ..addAll(heads);
      continue;
    }
    if (hasHeader && cols.isEmpty) continue;
    DateTime? date;
    for (final w in line) {
      date ??= parseStmtDate(w.text);
    }
    // A date split into words ("2026 / 10 / 05")?
    date ??= parseStmtDate((line.toList()..sort((a, b) => a.left.compareTo(b.left))).map((w) => w.text).join());
    final nums = <(double, int)>[];
    for (final w in line) {
      final v = parseStmtAmount(w.text);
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
    if (date == null && (nums.isEmpty || cols.length < 2)) continue; // a description going on, a footer
    final h = line.map((w) => w.h).reduce((a, b) => a > b ? a : b);
    found.add((page: line.first.page, y: line.first.y, h: h, date: date, nums: nums, cols: Map.of(cols)));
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
  final rows = <({DateTime date, List<(double, int)> nums, Map<_Col, double> cols})>[];
  for (var i = 0; i < found.length; i++) {
    final f = found[i];
    if (f.date == null) continue;
    final nums = [...f.nums, ...?extra[i]];
    if (nums.isEmpty) continue;
    rows.add((date: f.date!, nums: nums, cols: f.cols));
  }

  // Each number to its column (the nearest header), else guessed below.
  final out = <({DateTime date, int? amount, int? balance, List<int> raw})>[];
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
          case null:
            break;
        }
      }
    }
    out.add((date: r.date, amount: amount, balance: balance, raw: [for (final n in r.nums) n.$2]));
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
