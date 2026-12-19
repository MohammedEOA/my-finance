import 'dart:async';
import 'dart:convert';

import 'package:flutter/foundation.dart';

/// The app's language: Arabic as written in the code, or English.
///
/// Every Arabic text on screen goes through [tr]: the interface's own words
/// come from the English list (assets/i18n/en.json, keys are the Arabic as
/// written, `{}` stands for a part that changes), and anything else (names of
/// specialists, products, notes) is translated on the phone by [DataTranslator]
/// and kept, so it is translated once. A translation corrected by hand wins.
class Lang {
  /// 'ar' or 'en'.
  static final ValueNotifier<String> code = ValueNotifier('ar');
  static bool get en => code.value == 'en';

  /// Bumped whenever new translations arrive, so texts on screen read them.
  static final ValueNotifier<int> version = ValueNotifier(0);

  static Map<String, String> _exact = {};
  static List<(RegExp, String)> _patterns = [];

  /// Translations of data (kept), and those corrected by hand.
  static Map<String, String> cache = {};
  static Map<String, String> fixes = {};
  static final Map<String, String> _memo = {};

  /// Asks for the translation of a text not in the lists (null: none on this phone).
  static void Function(String text)? onMissing;

  /// Saves [cache] and [fixes] (set by the app).
  static void Function()? onSaved;

  static void loadUi(String json) {
    final m = Map<String, dynamic>.from(jsonDecode(json) as Map);
    _exact = {};
    _patterns = [];
    for (final e in m.entries) {
      final v = '${e.value}';
      if (v.isEmpty) continue;
      if (e.key.contains('{}')) {
        final parts = e.key.split('{}').map(RegExp.escape).toList();
        _patterns.add((RegExp('^${parts.join('(.+?)')}\$', dotAll: true), v));
      } else {
        _exact[e.key] = v;
      }
    }
    // Longer keys first: «{} منتج» must not take what «{} منتج جديد» means.
    _patterns.sort((a, b) => b.$1.pattern.length.compareTo(a.$1.pattern.length));
    _memo.clear();
  }

  static void set(String lang) {
    if (code.value == lang) return;
    code.value = lang;
    _memo.clear();
  }

  /// A translation corrected by hand ('' takes it back).
  static void fix(String ar, String en) {
    if (en.trim().isEmpty) {
      fixes.remove(ar);
    } else {
      fixes[ar] = en.trim();
    }
    _memo.clear();
    version.value++;
    onSaved?.call();
  }

  /// A translation from [DataTranslator].
  static void learned(String ar, String en) {
    if (en.trim().isEmpty || cache[ar] == en) return;
    cache[ar] = en.trim();
    _memo.clear();
    _bump();
  }

  static Timer? _later;
  static void _bump() {
    _later?.cancel();
    _later = Timer(const Duration(milliseconds: 150), () {
      version.value++;
      onSaved?.call();
    });
  }

  static final _arabic = RegExp('[\u0620-\u065F\u066E-\u06D3]');
  static bool hasArabic(String s) => _arabic.hasMatch(s);

  static String of(String s) {
    if (!en || s.isEmpty || !hasArabic(s)) return s;
    final m = _memo[s];
    if (m != null) return m;
    final out = _find(s, 0);
    _memo[s] = out;
    return out;
  }

  static String _find(String s, int depth) {
    final fixed = fixes[s];
    if (fixed != null) return fixed;
    final exact = _exact[s];
    if (exact != null) return exact;
    final t = s.trim();
    if (t != s && t.isNotEmpty) {
      final inner = _find(t, depth);
      if (inner != t) return s.replaceFirst(t, inner);
    }
    if (depth < 3) {
      for (final (re, en) in _patterns) {
        final m = re.firstMatch(s);
        if (m == null) continue;
        var i = 1;
        return en.replaceAllMapped('{}', (_) {
          final part = i <= m.groupCount ? (m.group(i++) ?? '') : '';
          return hasArabic(part) ? _find(part, depth + 1) : part;
        });
      }
      // Several lines, or parts joined by « · »: each one on its own.
      for (final sep in const ['\n', ' · ', '، ']) {
        if (s.contains(sep)) {
          final parts = s.split(sep);
          if (parts.length > 1) {
            return parts.map((p) => hasArabic(p) ? _find(p, depth + 1) : p).join(sep == '، ' ? ', ' : sep);
          }
        }
      }
    }
    final known = cache[s];
    if (known != null) return known;
    if (hasArabic(s)) onMissing?.call(s);
    return s;
  }

  /// Every text known so far and its English (for the corrections screen).
  static Map<String, String> get learnedAll => {...cache, ...fixes};
}

/// The English of [s] when the app is in English; [s] itself otherwise.
String tr(String s) => Lang.of(s);
String? trn(String? s) => s == null ? null : Lang.of(s);
