import 'dart:typed_data';

import 'package:syncfusion_flutter_pdf/pdf.dart';

import '../util/bank_statement.dart';

/// Thrown when the statement is locked with a password (or the one given is wrong).
class StatementLocked implements Exception {}

/// The operations of a bank statement PDF, read on the phone (nothing leaves it).
/// Pure Dart: run it with `Isolate.run` so a long statement doesn't freeze the screen.
List<StmtRow> readStatementPdf(Uint8List bytes, {String? password}) {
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
        words.add(StmtWord(w.text, b.left, b.top, b.right, b.bottom, page: line.pageIndex));
      }
    }
    return parseStatement(words);
  } finally {
    doc.dispose();
  }
}
