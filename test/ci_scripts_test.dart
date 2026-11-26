import 'dart:io';

import 'package:flutter_test/flutter_test.dart';

/// The publish step's scripts (bash + perl, as on the GitHub runner).
void main() {
  final skip = Platform.isWindows ? 'bash scripts: run on Linux/macOS' : null;

  bool required(String msg) => Process.runSync('bash', ['.github/scripts/is_required.sh', msg]).exitCode == 0;
  String min(String prev, String msg, int build) =>
      '${Process.runSync('bash', ['.github/scripts/min_build.sh', prev, msg, '$build']).stdout}'.trim();

  test('only «إلزامي» on the first line makes an update required', () {
    expect(required('v0.9.26 إلزامي'), isTrue);
    expect(required('[إلزامي] v0.9.26'), isTrue);
    expect(required('v0.9.26 غير إلزامي'), isFalse);
    expect(required(''), isFalse);
    expect(required('v0.9.26\n\nإصلاح وصف زر تحديث إلزامي'), isFalse);
    expect(required('v0.9.26 الإلزامية'), isFalse);
  }, skip: skip);

  test('an optional release after a required one keeps its min_build', () {
    expect(min('• شيء\n\nmin_build: 72', 'v0.9.26', 73), '72');
    expect(min('• شيء\n\nmin_build: 72', 'v0.9.26 إلزامي', 73), '73');
    expect(min('• شيء', 'v0.9.26 غير إلزامي', 73), '');
    expect(min('', '', 73), '');
  }, skip: skip);
}
