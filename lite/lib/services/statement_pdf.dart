import 'dart:typed_data';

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

/// The light edition has no PDF reader (its button is hidden).
Future<({List<StmtRow> rows, int skipped, List<int> blankPages})> readStatementPdfInBackground(
  Uint8List bytes, {
  String? password,
}) async => throw StatementUnread('light edition');
