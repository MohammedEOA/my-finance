import 'dart:convert';
import 'dart:io';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_finance/services/statement_pdf.dart';

void main() {
  final fixtures = Directory('statement_samples');
  for (final name in ['standard','reverse','arabic','protected','wrong-password','scan','mixed']) {
    test(name, () async {
      final file = name == 'wrong-password' ? 'protected' : name;
      final bytes = await File('${fixtures.path}/$file.pdf').readAsBytes();
      final expected = jsonDecode(await File('${fixtures.path}/expected.json').readAsString()) as List;
      final result = readStatementPdfInBackground(bytes, password: name == 'protected' ? 'sample-reader' : name == 'wrong-password' ? 'wrong' : null);
      if (name == 'wrong-password') {
        await expectLater(result, throwsA(isA<StatementLocked>()));
        return;
      }
      if (name == 'scan') {
        await expectLater(result, throwsA(isA<StatementUnread>()));
        return;
      }
      final read = await result;
      final actual = read.rows.map((r) => [r.day,r.amount,r.balance]).toList();
      final wanted = name == 'reverse' ? expected.reversed.toList() : expected;
      final missing = wanted.where((e) => !actual.any((r) => jsonEncode(r) == jsonEncode(e))).length;
      print('CASE $name rows=${actual.length} missing=$missing skipped=${read.skipped} first=${actual.firstOrNull}');
      if (name == 'mixed' && actual.length < 24) {
        expect(actual, [...expected.take(8), ...expected.skip(16)]);
        expect(read.skipped, greaterThan(0), reason:'Incomplete statement needs a visible warning.');
      } else {
        expect(actual,wanted);
        expect(read.skipped,0);
      }
    });
  }
}
