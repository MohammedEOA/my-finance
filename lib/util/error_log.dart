import 'dart:convert';

import 'package:flutter/foundation.dart';

/// Errors the app recovered from, kept so they can be read (and sent) from
/// More → سجل الأخطاء instead of disappearing silently.
class ErrorLog {
  static const _keep = 60;
  static final entries = ValueNotifier<List<ErrorEntry>>(const []);
  static Future<void> Function(String json)? _save;

  /// Loads what was saved before and keeps saving through [save].
  static void attach(String? saved, Future<void> Function(String json) save) {
    _save = save;
    try {
      if (saved != null) {
        final old = [for (final e in jsonDecode(saved) as List) ErrorEntry.fromJson(e as Map<String, dynamic>)];
        entries.value = [...entries.value, ...old].take(_keep).toList();
      }
    } catch (_) {
      // A damaged log is simply started again.
    }
  }

  static void add(String where, Object error, [StackTrace? stack]) {
    debugPrint('[$where] $error');
    final lines = (stack?.toString() ?? '').split('\n').where((l) => l.trim().isNotEmpty).take(6).join('\n');
    final e = ErrorEntry(DateTime.now(), where, '$error', lines);
    final list = entries.value;
    // The same error repeating (a failing sync, say) is kept once.
    if (list.isNotEmpty && list.first.where == where && list.first.message == e.message) {
      entries.value = [e, ...list.skip(1)];
    } else {
      entries.value = [e, ...list].take(_keep).toList();
    }
    _save?.call(jsonEncode([for (final x in entries.value) x.toJson()])).catchError((_) {});
  }

  static Future<void> clear() async {
    entries.value = const [];
    await _save?.call('[]');
  }

  static String asText() => entries.value.map((e) => e.toString()).join('\n\n');
}

class ErrorEntry {
  final DateTime at;
  final String where;
  final String message;
  final String stack;
  const ErrorEntry(this.at, this.where, this.message, this.stack);

  factory ErrorEntry.fromJson(Map<String, dynamic> m) => ErrorEntry(
    DateTime.tryParse('${m['at']}') ?? DateTime.now(),
    '${m['where']}',
    '${m['message']}',
    '${m['stack'] ?? ''}',
  );

  Map<String, dynamic> toJson() => {'at': at.toIso8601String(), 'where': where, 'message': message, 'stack': stack};

  @override
  String toString() => '${at.toIso8601String()} [$where] $message${stack.isEmpty ? '' : '\n$stack'}';
}

/// Short form used across the app.
void logError(String where, Object error, [StackTrace? stack]) => ErrorLog.add(where, error, stack);
