import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:my_finance/services/statement_pdf.dart';

/// Three-page statements made with PyMuPDF (tool/generate_external_statements.py,
/// by Codex): English, newest first, Arabic with Arabic digits and the minus
/// apart, password, scanned, one scanned page in the middle (also with a text
/// page number), and a page of terms. Read through
/// the same background call as the phone. Skipped when the files weren't made.
void main() {
  for (final dir in ['statement_samples', 'statement_samples_period']) {
    final skip = Directory(dir).existsSync() ? null : 'run tool/generate_external_statements.py first';
    for (final name in [
      'standard',
      'reverse',
      'arabic',
      'protected',
      'wrong-password',
      'scan',
      'mixed',
      'mixed-footer',
      'mixed-printed',
      'mixed-longfooter',
      'mixed-watermark',
      'terms',
    ]) {
      test('$dir: $name', () async {
        final file = name == 'wrong-password' ? 'protected' : name;
        final bytes = await File('$dir/$file.pdf').readAsBytes();
        final expected = jsonDecode(await File('$dir/expected.json').readAsString()) as List;
        final pw = name == 'protected' ? 'sample-reader' : (name == 'wrong-password' ? 'wrong' : null);
        final result = readStatementPdfInBackground(bytes, password: pw);
        if (name == 'wrong-password') return expectLater(result, throwsA(isA<StatementLocked>()));
        if (name == 'scan') return expectLater(result, throwsA(isA<StatementUnread>()));
        final read = await result;
        final actual = read.rows.map((r) => [r.day, r.amount, r.balance]).toList();
        final wanted = name == 'reverse' ? expected.reversed.toList() : expected;
        if (name.startsWith('mixed')) {
          expect(jsonEncode(actual), jsonEncode([...expected.take(8), ...expected.skip(16)]));
          expect(read.blankPages, [2], reason: 'the scanned page is named so the match is not trusted');
        } else {
          expect(jsonEncode(actual), jsonEncode(wanted));
          expect(read.blankPages, isEmpty, reason: 'a page of terms is not a missing table');
        }
        expect(read.skipped, 0, reason: 'no period line or footer counted');
      }, skip: skip);
    }
  }
}
