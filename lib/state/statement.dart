import 'dart:convert';

import '../data/models.dart';
import '../util/bank_statement.dart';
import 'app_state.dart';

/// What the attached statements of an account say against the app.
class StatementCheck {
  /// Statement rows (by index in [rows]) matched, and the app operations they matched.
  final Map<int, List<String>> matched;

  /// App operations matched automatically (ticked in the reconcile screen).
  final Set<String> autoTicked;

  /// In the statement, not in the app.
  final List<StmtRow> missingInApp;

  /// In the app (within the statement's days), not in the statement.
  final List<List<Txn>> missingInStatement;

  /// A purchase and its refund on the same day (a card check): nothing to record.
  final List<StmtRow> cancelled;

  /// Rows before the account's first operation in the app: not compared.
  final int beforeStart;
  final DateTime? start;

  final List<StmtRow> rows;
  const StatementCheck({
    required this.rows,
    required this.matched,
    required this.autoTicked,
    required this.missingInApp,
    required this.missingInStatement,
    required this.cancelled,
    required this.beforeStart,
    required this.start,
  });

  /// The newest balance printed (and its day), to compare with the app.
  (DateTime, int)? get lastBalance {
    (DateTime, int)? out;
    for (final r in rows) {
      if (r.balance == null) continue;
      if (out == null || !r.date.isBefore(out.$1)) out = (r.date, r.balance!);
    }
    return out;
  }
}

/// The freelance record a transaction belongs to (`fl-<k>`, `pay-<d>-flr-<k>`, …).
final freelanceKeyRe = RegExp(r'(?:^|-)fl(?:r2|r|2)?-([0-9a-f]+)');

/// One freelance receipt is split into several operations in the app but is
/// one amount in the bank: such operations go together.
List<List<Txn>> groupedForBank(Iterable<Txn> list) {
  final byKey = <String, List<Txn>>{};
  final out = <List<Txn>>[];
  for (final t in list) {
    final k = freelanceKeyRe.firstMatch(t.id)?.group(1);
    if (k == null) {
      out.add([t]);
    } else {
      final g = byKey[k];
      if (g == null) {
        out.add(byKey[k] = [t]);
      } else {
        g.add(t);
      }
    }
  }
  return out;
}

/// How [t] moved account [id]: + in, − out.
int signedFor(Txn t, String id) => switch (t.kind) {
  TxnKind.income || TxnKind.debtIn => t.amount,
  TxnKind.expense || TxnKind.debtOut => -t.amount,
  TxnKind.transfer => t.toAccountId == id ? t.amount : -t.amount,
};

extension Statements on AppState {
  String _key(String accountId) => 'stmt_$accountId';

  /// The statement rows kept for an account (on this phone only).
  List<StmtRow> statementOf(String accountId) {
    final raw = prefs[_key(accountId)];
    if (raw == null) return const [];
    try {
      return [for (final m in jsonDecode(raw) as List) StmtRow.fromJson(m as Map<String, dynamic>)];
    } catch (_) {
      return const [];
    }
  }

  /// Adds the rows of one more statement file. Rows already there (a statement
  /// covering days attached before) are not added twice: (added, already there).
  Future<(int, int)> addStatement(String accountId, List<StmtRow> rows) async {
    final have = statementOf(accountId);
    String id(StmtRow r, int n) => '${r.day}|${r.amount}|${r.balance ?? ''}|$n';
    // The n-th time the same day, amount and balance come in one file.
    List<String> ids(List<StmtRow> l) {
      final count = <String, int>{};
      return [
        for (final r in l)
          () {
            final k = '${r.day}|${r.amount}|${r.balance ?? ''}';
            final n = count[k] = (count[k] ?? 0) + 1;
            return id(r, n);
          }(),
      ];
    }

    final known = ids(have).toSet();
    final fresh = ids(rows);
    final add = <StmtRow>[];
    for (var i = 0; i < rows.length; i++) {
      if (known.contains(fresh[i])) continue;
      add.add(rows[i]);
    }
    final all = [...have, ...add]..sort((a, b) => a.date.compareTo(b.date));
    await setPref(_key(accountId), jsonEncode([for (final r in all) r.toJson()]));
    return (add.length, rows.length - add.length);
  }

  Future<void> clearStatements(String accountId) => setPref(_key(accountId), null);

  /// Matches the statement against the app: the same day and the same amount
  /// (the hour doesn't matter). A freelance receipt split in the app counts as
  /// one amount; a bank fee and its VAT (two rows) can be one operation in the
  /// app, and the other way round.
  StatementCheck checkStatement(String accountId) {
    final rows = statementOf(accountId);
    final mine = txns.where((t) => t.accountId == accountId || t.toAccountId == accountId).toList();
    DateTime? start;
    for (final t in mine) {
      final d = DateTime(t.date.year, t.date.month, t.date.day);
      if (start == null || d.isBefore(start)) start = d;
    }
    String day(DateTime d) => StmtRow(d, 0).day;
    final units = groupedForBank(mine);
    int amountOf(List<Txn> g) => g.fold(0, (a, t) => a + signedFor(t, accountId));
    final unitDay = [for (final g in units) day(g.first.date)];
    final used = <int>{};
    final matched = <int, List<String>>{};
    final open = <int>[];
    var before = 0;
    for (var i = 0; i < rows.length; i++) {
      if (start == null || rows[i].date.isBefore(start)) {
        before++;
        continue;
      }
      open.add(i);
    }

    // 1. One row, one operation.
    for (final i in [...open]) {
      final r = rows[i];
      for (var u = 0; u < units.length; u++) {
        if (used.contains(u) || unitDay[u] != r.day || amountOf(units[u]) != r.amount) continue;
        used.add(u);
        matched[i] = [for (final t in units[u]) t.id];
        open.remove(i);
        break;
      }
    }
    // 2. Two rows of a day are one operation (a fee and its VAT).
    for (var u = 0; u < units.length; u++) {
      if (used.contains(u)) continue;
      final want = amountOf(units[u]);
      final sameDay = open.where((i) => rows[i].day == unitDay[u]).toList();
      pair:
      for (var a = 0; a < sameDay.length; a++) {
        for (var b = a + 1; b < sameDay.length; b++) {
          if (rows[sameDay[a]].amount + rows[sameDay[b]].amount != want) continue;
          used.add(u);
          final ids = [for (final t in units[u]) t.id];
          matched[sameDay[a]] = ids;
          matched[sameDay[b]] = ids;
          open
            ..remove(sameDay[a])
            ..remove(sameDay[b]);
          break pair;
        }
      }
    }
    // 3. One row is two operations of that day.
    for (final i in [...open]) {
      final r = rows[i];
      final cands = [
        for (var u = 0; u < units.length; u++)
          if (!used.contains(u) && unitDay[u] == r.day) u,
      ];
      pair:
      for (var a = 0; a < cands.length; a++) {
        for (var b = a + 1; b < cands.length; b++) {
          if (amountOf(units[cands[a]]) + amountOf(units[cands[b]]) != r.amount) continue;
          used.addAll([cands[a], cands[b]]);
          matched[i] = [
            for (final t in [...units[cands[a]], ...units[cands[b]]]) t.id,
          ];
          open.remove(i);
          break pair;
        }
      }
    }
    // A purchase and its refund the same day, both only in the bank.
    final cancelled = <StmtRow>[];
    for (var a = 0; a < open.length; a++) {
      for (var b = a + 1; b < open.length; b++) {
        final x = rows[open[a]], y = rows[open[b]];
        if (x.day == y.day && x.amount == -y.amount) {
          cancelled.addAll([x, y]);
          open
            ..removeAt(b)
            ..removeAt(a);
          a--;
          break;
        }
      }
    }

    // What the app has on the statement's days that the statement doesn't.
    final compared = [
      for (var i = 0; i < rows.length; i++)
        if (start != null && !rows[i].date.isBefore(start)) rows[i],
    ];
    DateTime? first, last;
    for (final r in compared) {
      if (first == null || r.date.isBefore(first)) first = r.date;
      if (last == null || r.date.isAfter(last)) last = r.date;
    }
    final notInStatement = <List<Txn>>[];
    if (first != null) {
      for (var u = 0; u < units.length; u++) {
        if (used.contains(u)) continue;
        final d = DateTime(units[u].first.date.year, units[u].first.date.month, units[u].first.date.day);
        if (d.isBefore(first) || d.isAfter(last!)) continue;
        if (amountOf(units[u]) == 0) continue; // passed through the account (in and out at once)
        notInStatement.add(units[u]);
      }
    }
    return StatementCheck(
      rows: rows,
      matched: matched,
      autoTicked: {for (final l in matched.values) ...l},
      missingInApp: [for (final i in open) rows[i]],
      missingInStatement: notInStatement,
      cancelled: cancelled,
      beforeStart: before,
      start: start,
    );
  }
}
