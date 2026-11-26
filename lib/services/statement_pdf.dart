import 'dart:isolate';
import 'dart:typed_data';

import 'package:syncfusion_flutter_pdf/pdf.dart';

import '../util/bank_statement.dart';

/// Thrown when the statement is locked with a password (or the one given is wrong).
class StatementLocked implements Exception {}

/// Nothing read; [shape] says what was seen (no amounts or descriptions).
class StatementUnread implements Exception {
  final String shape;
  StatementUnread(this.shape);
  @override
  String toString() => 'statement not read: $shape';
}

/// The operations of a bank statement PDF, read on the phone (nothing leaves it).
/// Pure Dart: run it with `Isolate.run` so a long statement doesn't freeze the screen.
///
/// [skipped]: dated lines inside the table whose amount could not be read.
/// [blankPages]: pages (from 1) with next to no text and no date, likely a
/// scanned picture of the table, so not read.
({List<StmtRow> rows, int skipped, List<int> blankPages}) readStatementPdf(Uint8List bytes, {String? password}) {
  final PdfDocument doc;
  try {
    doc = PdfDocument(inputBytes: bytes, password: password);
  } catch (e) {
    if ('$e'.toLowerCase().contains('password') || '$e'.toLowerCase().contains('encrypt')) throw StatementLocked();
    rethrow;
  }
  try {
    final words = <StmtWord>[];
    for (final line in PdfTextExtractor(doc).extractTextLines()) {
      for (final w in line.wordCollection) {
        final b = w.bounds;
        // Some right-to-left words come with their right edge as «left» and their width as «right».
        final (l, r) = b.right < b.left ? (b.left - b.right, b.left) : (b.left, b.right);
        words.add(StmtWord(w.text, l, b.top, r, b.bottom, page: line.pageIndex));
      }
    }
    var skipped = 0;
    final rows = parseStatement(words, skipped: (n) => skipped = n);
    if (rows.isEmpty) throw StatementUnread(statementShape(words));
    // A page whose table is a picture: hardly any text (a page number or a
    // footer may be text) and no date at all. A page of terms has many words.
    final count = <int, int>{};
    final dated = <int>{};
    for (final w in words) {
      if (w.text.trim().isEmpty) continue;
      count[w.page] = (count[w.page] ?? 0) + 1;
      if (parseStmtDate(w.text) != null) dated.add(w.page);
    }
    final blank = [
      for (var p = 0; p < doc.pages.count; p++)
        if ((count[p] ?? 0) < 15 && !dated.contains(p)) p + 1,
    ];
    return (rows: rows, skipped: skipped, blankPages: blank);
  } finally {
    doc.dispose();
  }
}

/// [readStatementPdf] in another isolate, so a long statement doesn't freeze
/// the screen. Top-level on purpose: a closure made inside a screen's method
/// carries the screen with it, which can't be sent («object is unsendable»).
Future<({List<StmtRow> rows, int skipped, List<int> blankPages})> readStatementPdfInBackground(
  Uint8List bytes, {
  String? password,
}) => Isolate.run(() => readStatementPdf(bytes, password: password));
