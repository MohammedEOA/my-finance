import 'dart:convert';
import 'dart:io';

import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:my_finance/services/updater.dart';
import 'package:my_finance/ui/update_screen.dart';
import 'package:package_info_plus/package_info_plus.dart';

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

  test('a required build is read from the release notes and kept out of them', () {
    const u = UpdateInfo(72, '0.9.25', '', '• شيء\n\nmin_build: 72');
    expect((u.minBuild, u.shownNotes), (72, '• شيء'));
    expect(const UpdateInfo(73, '', '', '• شيء').minBuild, 0);
    // All its notes were freelance: the public body is only the default line.
    expect(const UpdateInfo(76, '0.9.29', '', 'نسخة 0.9.29 من تطبيق مالي').nothingPublic, isTrue);
    expect(const UpdateInfo(76, '0.9.29', '', 'نسخة 0.9.29 من تطبيق مالي\n\nmin_build: 76').nothingPublic, isTrue);
    expect(const UpdateInfo(76, '0.9.29', '', '• شيء').nothingPublic, isFalse);
  });

  test('normal, optional popup and mandatory releases follow distinct rules', () {
    const normal = UpdateInfo(82, '0.9.32', '', '• إصلاح\n\nprompt_update: 0\n\nmin_build: 73');
    const optional = UpdateInfo(82, '0.9.32', '', 'prompt_update: 1');
    const mandatory = UpdateInfo(82, '0.9.32', '', 'prompt_update: 0\n\nmin_build: 82');
    expect(normal.shouldPromptOptional(freelanceVisible: true), isFalse);
    expect(normal.requiresUpdate(81), isFalse);
    expect(normal.requiresUpdate(72), isTrue);
    expect(optional.shouldPromptOptional(freelanceVisible: false), isTrue);
    expect(mandatory.requiresUpdate(81), isTrue);
    expect(mandatory.requiresUpdate(82), isFalse);
    expect(mandatory.requiresUpdate(0), isFalse);
  });

  testWidgets('build 81 cannot return from a confirmed required update to build 83', (t) async {
    PackageInfo.setMockInitialValues(
      appName: 'مالي',
      packageName: 'com.mohammedeoa.my_finance',
      version: '0.9.31',
      buildNumber: '81',
      buildSignature: '',
    );
    const required = UpdateInfo(83, '0.9.32', '', 'prompt_update: 0\n\nmin_build: 83');
    Updater.reached = true;
    Updater.available.value = required;
    addTearDown(() {
      Updater.reached = false;
      Updater.available.value = null;
    });

    final navigator = GlobalKey<NavigatorState>();
    await t.pumpWidget(MaterialApp(navigatorKey: navigator, home: const Scaffold(body: Text('الرئيسية'))));
    navigator.currentState!.push(MaterialPageRoute(builder: (_) => const UpdateScreen(initialUpdate: required)));
    await t.pumpAndSettle();
    expect(find.text('هذا التحديث مهم، ثبّته لمتابعة استخدام التطبيق.'), findsOneWidget);
    expect(find.byType(BackButton), findsNothing);
    await navigator.currentState!.maybePop();
    await t.pumpAndSettle();
    expect(find.text('هذا التحديث مهم، ثبّته لمتابعة استخدام التطبيق.'), findsOneWidget);

    Updater.available.value = const UpdateInfo(83, '0.9.32', '', 'prompt_update: 0\n\nmin_build: 81');
    await t.pumpAndSettle();
    expect(find.text('تحديث التطبيق'), findsOneWidget);
    await navigator.currentState!.maybePop();
    await t.pumpAndSettle();
    expect(find.text('الرئيسية'), findsOneWidget);
  });

  testWidgets('an optional update asks «حدّث الآن» or «لاحقاً»', (t) async {
    bool? picked;
    await t.pumpWidget(
      MaterialApp(
        home: Builder(
          builder: (c) => TextButton(
            onPressed: () async => picked = await showDialog<bool>(
              context: c,
              builder: (_) => const UpdateDialog(UpdateInfo(73, '0.9.26', '', '• شيء')),
            ),
            child: const Text('افتح'),
          ),
        ),
      ),
    );
    await t.tap(find.text('افتح'));
    await t.pumpAndSettle();
    expect(find.text('تحديث جديد 0.9.26'), findsOneWidget);
    expect(find.text('• شيء'), findsOneWidget);
    await t.tap(find.text('لاحقاً'));
    await t.pumpAndSettle();
    expect(picked, false);
    await t.tap(find.text('افتح'));
    await t.pumpAndSettle();
    await t.tap(find.text('حدّث الآن'));
    await t.pumpAndSettle();
    expect(picked, true);
  });
}
