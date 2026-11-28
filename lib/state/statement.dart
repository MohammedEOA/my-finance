import 'dart:convert';
import 'dart:io';

import 'package:path_provider/path_provider.dart';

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

  /// Matches that are likely but not certain (two amounts adding up to one, a
  /// purchase and its refund the same day): shown to be looked at, not ticked.
  final List<({List<StmtRow> rows, List<List<Txn>> ops, String why})> possible;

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
    required this.possible,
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

class StatementStorageException implements Exception {
  const StatementStorageException();
}

/// The statement rows of every account, in a file of their own that Android
/// leaves out of its backups and phone transfers (res/xml/backup_rules.xml),
/// like the bank messages: they never leave this phone, not even in a backup.
class StatementStore {
  static const fileName = 'bank_statements.json';

  /// Where the file is (the app's own files); set by tests.
  static Directory? dir;
  static Map<String, List<StmtRow>> _rows = {};

  /// The days each attached statement covers (first, last), per account: days
  /// between two statements are not "missing from the statement".
  static Map<String, List<(DateTime, DateTime)>> _periods = {};
  static bool _loaded = false;
  static Object? _owner;
  static Future<void> _pending = Future.value();

  static Future<T> _serialize<T>(Future<T> Function() action) {
    final operation = _pending.then((_) => action());
    _pending = operation.then<void>((_) {}, onError: (Object _, StackTrace _) {});
    return operation;
  }

  static Future<File?> _file() async {
    try {
      final d = dir ?? await getApplicationSupportDirectory();
      return File('${d.path}/$fileName');
    } catch (_) {
      return null;
    }
  }

  static Future<void> load() async {
    final f = await _file();
    _rows = {};
    _periods = {};
    try {
      if (f != null && f.existsSync()) {
        (jsonDecode(await f.readAsString()) as Map<String, dynamic>).forEach((k, v) {
          final m = v as Map<String, dynamic>;
          _rows[k] = [for (final r in m['rows'] as List) StmtRow.fromJson(r as Map<String, dynamic>)];
          _periods[k] = [
            for (final p in (m['periods'] as List?) ?? const []) (DateTime.parse('${p[0]}'), DateTime.parse('${p[1]}')),
          ];
        });
      }
    } catch (_) {}
    _loaded = true;
  }

  /// Writes the file whole through a temporary one (also kept out of
  /// backups), read back before it takes the old one's place: true when the
  /// rows are now in the file.
  static Future<bool> _save(
    Map<String, List<StmtRow>> rows,
    Map<String, List<(DateTime, DateTime)>> periods,
  ) async {
    final f = await _file();
    if (f == null) return false;
    final text = jsonEncode({
      for (final e in rows.entries)
        e.key: {
          'rows': [for (final r in e.value) r.toJson()],
          'periods': [
            for (final p in periods[e.key] ?? const <(DateTime, DateTime)>[])
              [StmtRow(p.$1, 0).day, StmtRow(p.$2, 0).day],
          ],
        },
    });
    try {
      final tmp = File('${f.path}.tmp');
      await tmp.writeAsString(text, flush: true);
      if (await tmp.readAsString() != text) return false;
      await tmp.rename(f.path);
      return true;
    } catch (_) {
      return false;
    }
  }
}

extension Statements on AppState {
  /// Reads the statements file, and moves rows an earlier version kept in the
  /// settings (which go into backups) to it.
  Future<void> loadStatements() => StatementStore._serialize(() async {
    // Read once per app start (load() runs after every edit).
    if (identical(StatementStore._owner, this)) return;
    StatementStore._owner = this;
    await StatementStore.load();
    final old = [
      for (final k in prefs.keys)
        if (k.startsWith('stmt_')) k,
    ];
    final moved = <String>[];
    for (final k in old) {
      try {
        final rows = [for (final m in jsonDecode(prefs[k]!) as List) StmtRow.fromJson(m as Map<String, dynamic>)];
        StatementStore._rows.putIfAbsent(k.substring(5), () => rows);
        if (rows.isNotEmpty) StatementStore._periods[k.substring(5)] = [(rows.first.date, rows.last.date)];
        moved.add(k);
      } catch (_) {} // unreadable: left in the settings, nothing is lost
    }
    // The settings let go of the rows only once the file surely holds them.
    if (moved.isNotEmpty && await StatementStore._save(StatementStore._rows, StatementStore._periods)) {
      for (final k in moved) {
        await setPref(k, null);
      }
    }
  });

  /// The statement rows kept for an account (on this phone only).
  List<StmtRow> statementOf(String accountId) => StatementStore._rows[accountId] ?? const [];

  /// Adds the rows of one more statement file. Rows already there (a statement
  /// covering days attached before) are not added twice: (added, already there).
  Future<(int, int)> addStatement(String accountId, List<StmtRow> rows) => StatementStore._serialize(() async {
    if (rows.isEmpty) return (0, 0);
    if (!StatementStore._loaded) await StatementStore.load();
    final have = statementOf(accountId);
    // The n-th time the same day, amount and balance come (in what is kept / in this file).
    List<String> ids(List<StmtRow> l) {
      final count = <String, int>{};
      return [
        for (final r in l)
          () {
            final k = '${r.day}|${r.amount}|${r.balance ?? ''}';
            final n = count[k] = (count[k] ?? 0) + 1;
            return '$k|$n';
          }(),
      ];
    }

    final known = ids(have).toSet();
    final fresh = ids(rows);
    final add = [
      for (var i = 0; i < rows.length; i++)
        if (!known.contains(fresh[i])) rows[i],
    ];
    var from = rows.first.date, to = rows.first.date;
    for (final r in rows) {
      if (r.date.isBefore(from)) from = r.date;
      if (r.date.isAfter(to)) to = r.date;
    }
    final periods = StatementStore._periods[accountId] ?? const <(DateTime, DateTime)>[];
    final period = (from, to);
    if (add.isEmpty && periods.contains(period)) return (0, rows.length);

    final allRows = {...StatementStore._rows, accountId: [...have, ...add]..sort((a, b) => a.date.compareTo(b.date))};
    final allPeriods = {
      ...StatementStore._periods,
      accountId: [...periods, if (!periods.contains(period)) period],
    };
    if (!await StatementStore._save(allRows, allPeriods)) throw const StatementStorageException();
    StatementStore._rows = allRows;
    StatementStore._periods = allPeriods;
    changed();
    return (add.length, rows.length - add.length);
  });

  Future<void> clearStatements(String accountId) => StatementStore._serialize(() async {
    if (!StatementStore._loaded) await StatementStore.load();
    final allRows = Map.of(StatementStore._rows)..remove(accountId);
    final allPeriods = Map.of(StatementStore._periods)..remove(accountId);
    if (!await StatementStore._save(allRows, allPeriods)) throw const StatementStorageException();
    StatementStore._rows = allRows;
    StatementStore._periods = allPeriods;
    changed();
  });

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

    final possible = <({List<StmtRow> rows, List<List<Txn>> ops, String why})>[];
    // 1. One row, one operation. More operations of that day and amount than
    // rows: which one the bank has is not sure, so they are only possible.
    final rowsBy = <String, List<int>>{}, unitsBy = <String, List<int>>{};
    for (final i in open) {
      (rowsBy['${rows[i].day}|${rows[i].amount}'] ??= []).add(i);
    }
    for (var u = 0; u < units.length; u++) {
      (unitsBy['${unitDay[u]}|${amountOf(units[u])}'] ??= []).add(u);
    }
    rowsBy.forEach((k, rs) {
      final us = unitsBy[k];
      if (us == null) return;
      if (us.length > rs.length) {
        possible.add((
          rows: [for (final i in rs) rows[i]],
          ops: [for (final u in us) units[u]],
          why: 'في التطبيق ${us.length} عمليات بنفس اليوم والمبلغ وفي الكشف ${rs.length}: أيها المقصودة؟',
        ));
        used.addAll(us);
        open.removeWhere(rs.contains);
        return;
      }
      for (var j = 0; j < us.length; j++) {
        used.add(us[j]);
        matched[rs[j]] = [for (final t in units[us[j]]) t.id];
        open.remove(rs[j]);
      }
    });
    // A bank fee and its VAT (15%): two rows in the bank, one fee in the app.
    // Ticked only when the app's side is a fee and no other pair fits.
    bool feeAndVat(int x, int y) {
      final big = x.abs() > y.abs() ? x.abs() : y.abs(), small = x.abs() > y.abs() ? y.abs() : x.abs();
      return x.sign == y.sign && (small - (big * 0.15).round()).abs() <= 1;
    }

    bool isFee(List<Txn> g) => g.every(
      (t) => t.id.startsWith('fee') || t.note == 'رسوم تحويل' || category(t.categoryId)?.name == 'رسوم بنكية',
    );

    // 2. Two rows of a day are one operation.
    for (var u = 0; u < units.length; u++) {
      if (used.contains(u)) continue;
      final want = amountOf(units[u]);
      final sameDay = open.where((i) => rows[i].day == unitDay[u]).toList();
      var pairs = 0;
      for (var a = 0; a < sameDay.length; a++) {
        for (var b = a + 1; b < sameDay.length; b++) {
          if (rows[sameDay[a]].amount + rows[sameDay[b]].amount == want) pairs++;
        }
      }
      pair:
      for (var a = 0; a < sameDay.length; a++) {
        for (var b = a + 1; b < sameDay.length; b++) {
          final x = rows[sameDay[a]], y = rows[sameDay[b]];
          if (x.amount + y.amount != want) continue;
          used.add(u);
          if (pairs == 1 && isFee(units[u]) && feeAndVat(x.amount, y.amount)) {
            final ids = [for (final t in units[u]) t.id];
            matched[sameDay[a]] = ids;
            matched[sameDay[b]] = ids;
          } else {
            possible.add((rows: [x, y], ops: [units[u]], why: 'مجموع عمليتين في الكشف يساوي هذه العملية'));
          }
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
      var pairs = 0;
      for (var a = 0; a < cands.length; a++) {
        for (var b = a + 1; b < cands.length; b++) {
          if (amountOf(units[cands[a]]) + amountOf(units[cands[b]]) == r.amount) pairs++;
        }
      }
      pair:
      for (var a = 0; a < cands.length; a++) {
        for (var b = a + 1; b < cands.length; b++) {
          final x = amountOf(units[cands[a]]), y = amountOf(units[cands[b]]);
          if (x + y != r.amount) continue;
          used.addAll([cands[a], cands[b]]);
          if (pairs == 1 && isFee(units[cands[a]]) && isFee(units[cands[b]]) && feeAndVat(x, y)) {
            matched[i] = [
              for (final t in [...units[cands[a]], ...units[cands[b]]]) t.id,
            ];
          } else {
            possible.add((
              rows: [r],
              ops: [units[cands[a]], units[cands[b]]],
              why: 'هذه العملية في الكشف تساوي مجموع عمليتين في التطبيق',
            ));
          }
          open.remove(i);
          break pair;
        }
      }
    }
    // A purchase and its refund the same day, both only in the bank (a card check?).
    for (var a = 0; a < open.length; a++) {
      for (var b = a + 1; b < open.length; b++) {
        final x = rows[open[a]], y = rows[open[b]];
        if (x.day == y.day && x.amount == -y.amount) {
          possible.add((
            rows: [x, y],
            ops: const [],
            why: 'خصم واسترجاع بنفس المبلغ في نفس اليوم: غالباً لا يحتاج تسجيلاً',
          ));
          open
            ..removeAt(b)
            ..removeAt(a);
          a--;
          break;
        }
      }
    }

    // What the app has on the days the statements cover that they don't.
    final periods = [...?StatementStore._periods[accountId]];
    if (periods.isEmpty && rows.isNotEmpty) periods.add((rows.first.date, rows.last.date));
    bool covered(DateTime d) => periods.any((p) => !d.isBefore(p.$1) && !d.isAfter(p.$2));
    final notInStatement = <List<Txn>>[];
    for (var u = 0; u < units.length; u++) {
      if (used.contains(u)) continue;
      final d = DateTime(units[u].first.date.year, units[u].first.date.month, units[u].first.date.day);
      if (!covered(d)) continue;
      if (amountOf(units[u]) == 0) continue; // passed through the account (in and out at once)
      notInStatement.add(units[u]);
    }
    return StatementCheck(
      rows: rows,
      matched: matched,
      autoTicked: {for (final l in matched.values) ...l},
      missingInApp: [for (final i in open) rows[i]],
      missingInStatement: notInStatement,
      possible: possible,
      beforeStart: before,
      start: start,
    );
  }
}
