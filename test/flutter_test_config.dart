import 'dart:async';
import 'dart:io';

import 'package:my_finance/mishwar/store.dart';
import 'package:my_finance/state/statement.dart';

/// Every test keeps bank statements in a fresh temporary folder, never in the
/// machine's real app folder.
Future<void> testExecutable(FutureOr<void> Function() testMain) async {
  StatementStore.dir = Directory.systemTemp.createTempSync('stmt');
  MishwarStore.autoMeasure = false;
  await testMain();
}
