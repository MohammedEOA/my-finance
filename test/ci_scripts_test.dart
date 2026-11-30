import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:my_finance/services/updater.dart';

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

  test('optional popup is requested only by a first-line suffix', () {
    String prompt(String msg) => Process.runSync('bash', ['.github/scripts/prompt_update.sh', msg]).stdout.toString().trim();
    expect(prompt('v0.9.30'), '0');
    expect(prompt('v0.9.30 بنافذة منبثقة'), '1');
    expect(prompt('v0.9.30 إلزامي'), '0');
    expect(prompt('v0.9.30\n\nبنافذة منبثقة'), '0');
  }, skip: skip);

  test('update notes keep the required build and hide popup metadata', () {
    const silent = UpdateInfo(73, '0.9.30', '', '• إصلاح\n\nprompt_update: 0\n\nmin_build: 72');
    expect(silent.promptUpdate, isFalse);
    expect(silent.minBuild, 72);
    expect(silent.shownNotes, '• إصلاح');
    expect(const UpdateInfo(73, '0.9.30', '', 'prompt_update: 1').promptUpdate, isTrue);
    expect(const UpdateInfo(72, '0.9.29', '').promptUpdate, isNull);
  });

  test('an optional release after a required one keeps its min_build', () {
    expect(min('• شيء\n\nmin_build: 72', 'v0.9.26', 73), '72');
    expect(min('• شيء\n\nmin_build: 72', 'v0.9.26 إلزامي', 73), '73');
    expect(min('• شيء', 'v0.9.26 غير إلزامي', 73), '');
    expect(min('', '', 73), '');
  }, skip: skip);
}
