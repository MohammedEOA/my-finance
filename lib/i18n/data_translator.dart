import 'dart:async';
import 'dart:collection';
import 'dart:convert';

import 'package:google_mlkit_translation/google_mlkit_translation.dart';

import '../data/db.dart';
import '../util/error_log.dart';
import 'tr.dart';

/// Translates on the phone what is not in the interface's list (names,
/// products, notes), one text at a time, and keeps the results. The Arabic
/// to English model (about 30 MB) is downloaded by Google's ML Kit the first
/// time, then it works without the internet.
class DataTranslator {
  final AppDatabase db;
  DataTranslator(this.db);

  OnDeviceTranslator? _t;
  final _queue = Queue<String>();
  final _asked = <String>{};
  bool _busy = false;

  /// Whether the model is on the phone (null: not checked yet).
  static bool? modelReady;

  Future<void> attach() async {
    Lang.cache = _map(await db.getMeta('tr_cache'));
    Lang.fixes = _map(await db.getMeta('tr_fix'));
    Lang.onMissing = ask;
    Lang.onSaved = _save;
  }

  static Map<String, String> _map(String? raw) {
    if (raw == null) return {};
    try {
      return {for (final e in (jsonDecode(raw) as Map).entries) '${e.key}': '${e.value}'};
    } catch (_) {
      return {};
    }
  }

  Timer? _saveLater;
  void _save() {
    _saveLater?.cancel();
    _saveLater = Timer(const Duration(seconds: 2), () async {
      await db.setMeta('tr_cache', jsonEncode(Lang.cache));
      await db.setMeta('tr_fix', jsonEncode(Lang.fixes));
    });
  }

  void ask(String text) {
    if (text.length > 400 || !_asked.add(text)) return;
    _queue.add(text);
    if (!_busy) unawaited(_run());
  }

  Future<void> _run() async {
    _busy = true;
    try {
      _t ??= OnDeviceTranslator(sourceLanguage: TranslateLanguage.arabic, targetLanguage: TranslateLanguage.english);
      while (_queue.isNotEmpty) {
        final s = _queue.removeFirst();
        try {
          final out = await _t!.translateText(s);
          modelReady = true;
          Lang.learned(s, out);
        } catch (e, st) {
          modelReady = false;
          logError('translate', e, st);
          // No model yet and no internet: try again next time the text shows.
          _asked.remove(s);
          break;
        }
      }
    } finally {
      _busy = false;
    }
  }

  /// Downloads the model now (from the settings), so it works offline.
  static Future<bool> download() async {
    try {
      final mm = OnDeviceTranslatorModelManager();
      final ok =
          await mm.downloadModel(TranslateLanguage.arabic.bcpCode, isWifiRequired: false) &&
          await mm.downloadModel(TranslateLanguage.english.bcpCode, isWifiRequired: false);
      modelReady = ok;
      return ok;
    } catch (e, st) {
      logError('translate.model', e, st);
      return false;
    }
  }
}
