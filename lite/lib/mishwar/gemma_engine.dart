import 'smart.dart' show SmartModel, SmartEngine;

/// The light edition has no on-phone model: nothing is installed and nothing is read.
class GemmaEngine implements SmartEngine {
  final SmartModel model;
  GemmaEngine(this.model);

  static Future<bool> installed(SmartModel m) async => false;

  static Future<void> install(SmartModel m, void Function(int) progress) async =>
      throw UnsupportedError('القراءة الذكية غير موجودة في هذه النسخة');

  static Future<void> remove(SmartModel m) async {}

  @override
  Future<String?> ask(String system, String prompt) async => null;
}
