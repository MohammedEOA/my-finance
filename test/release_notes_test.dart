import 'dart:convert';
import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:my_finance/ui/update_screen.dart';

void main() {
  test('freelance notes show only to whom sees the freelance work', () {
    expect(releaseNotes(['عام', '§المشاوير'], freelance: true), ['عام', 'المشاوير']);
    expect(releaseNotes(['عام', '§المشاوير'], freelance: false), ['عام']);
  });

  test('no note about the freelance work is left unmarked', () {
    final words = RegExp('العمل الحر|عمل حر|مشوار|مشاوير|مختص|الجلسة|اقتربت|الجهة الأولى|المندوب');
    final w = jsonDecode(File('assets/whats_new.json').readAsStringSync()) as Map<String, dynamic>;
    final h = (jsonDecode(File('assets/history.json').readAsStringSync()) as Map<String, dynamic>)['older'] as Map;
    final open = [
      for (final d in [w, h])
        for (final ls in d.values)
          for (final l in (ls as List).cast<String>())
            if (!l.startsWith('§') && words.hasMatch(l) && !l.contains('مشوار تسوق')) l,
    ];
    expect(open, isEmpty);
  });
}
