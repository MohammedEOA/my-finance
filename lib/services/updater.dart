import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';
import 'package:package_info_plus/package_info_plus.dart';

import '../data/db.dart';

/// A newer build published for in-app updates.
class UpdateInfo {
  final int build;
  final String version;
  final String url;

  /// What changed, one line per item (may be empty), with a last
  /// «min_build: N» line when build N or later is required.
  final String notes;
  const UpdateInfo(this.build, this.version, this.url, [this.notes = '']);

  static final _min = RegExp(r'\n*min_build: *(\d+)\s*$');

  /// The lowest build still allowed to run (0 = any).
  int get minBuild => int.tryParse(_min.firstMatch(notes)?.group(1) ?? '') ?? 0;

  static final _prompt = RegExp(r'^prompt_update: *([01])[ \t]*

  /// Nothing in it for everyone: its notes were all about the freelance work
  /// (left out of the public notes, CI then writes «نسخة X من تطبيق مالي»).
  bool get nothingPublic => shownNotes.isEmpty || RegExp(r'^نسخة [\d.]+ من تطبيق مالي$').hasMatch(shownNotes);
}

/// Checks the public releases repository for a newer build than this one.
class Updater {
  static const repo = 'MohammedEOA/my-finance-releases';

  /// The newer build, once found (null: none or not checked yet).
  static final available = ValueNotifier<UpdateInfo?>(null);

  /// The last check reached the releases (so a newer build can be downloaded now).
  static bool reached = false;

  static Future<int> currentBuild() async {
    try {
      return int.tryParse((await PackageInfo.fromPlatform()).buildNumber) ?? 0;
    } catch (_) {
      return 0;
    }
  }

  /// Latest published build, or null when it can't be reached.
  static Future<UpdateInfo?> latest() async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      final req = await client.getUrl(Uri.parse('https://api.github.com/repos/$repo/releases/latest'));
      req.headers.set('Accept', 'application/vnd.github+json');
      final res = await req.close().timeout(const Duration(seconds: 15));
      if (res.statusCode != 200) return null;
      final j = jsonDecode(await res.transform(utf8.decoder).join()) as Map<String, dynamic>;
      final build = int.tryParse(RegExp(r'(\d+)').firstMatch('${j['tag_name']}')?.group(1) ?? '');
      final assets = (j['assets'] as List?) ?? const [];
      final apk = assets.cast<Map<String, dynamic>>().where((a) => '${a['name']}'.endsWith('.apk')).firstOrNull;
      if (build == null || apk == null) return null;
      final title = '${j['name'] ?? ''}';
      final version = RegExp(r'^[\d.]+').firstMatch(title)?.group(0) ?? '';
      return UpdateInfo(build, version, '${apk['browser_download_url']}', '${j['body'] ?? ''}'.trim());
    } catch (e) {
      debugPrint('update check failed: $e');
      return null;
    } finally {
      client.close(force: true);
    }
  }

  /// Looks for a newer build (at most every 6 hours unless [force]); returns it.
  /// One small request each time, only when the app is opened or brought back.
  /// What was found is kept, so the «المزيد» banner shows after a restart too.
  /// [notify] is called once per new build.
  static Future<UpdateInfo?> check(AppDatabase db, {bool force = false, void Function(UpdateInfo u)? notify}) async {
    final now = DateTime.now();
    final mine = await currentBuild();
    final last = DateTime.tryParse(await db.getMeta('update_checked') ?? '');
    if (!force && last != null && now.difference(last) < const Duration(hours: 6)) {
      available.value ??= _stored(await db.getMeta('update_found'), mine);
      return available.value;
    }
    await db.setMeta('update_checked', now.toIso8601String());
    final u = await latest();
    reached = u != null;
    if (u == null) {
      // Offline: keep what was found before.
      available.value ??= _stored(await db.getMeta('update_found'), mine);
      return available.value;
    }
    if (mine == 0 || u.build <= mine) {
      available.value = null;
      await db.setMeta('update_found', null);
      return null;
    }
    available.value = u;
    await db.setMeta(
      'update_found',
      jsonEncode({'build': u.build, 'version': u.version, 'url': u.url, 'notes': u.notes}),
    );
    if (await db.getMeta('update_notified') != '${u.build}') {
      await db.setMeta('update_notified', '${u.build}');
      notify?.call(u);
    }
    return u;
  }

  static UpdateInfo? _stored(String? raw, int mine) {
    if (raw == null) return null;
    try {
      final j = jsonDecode(raw) as Map<String, dynamic>;
      final u = UpdateInfo(j['build'] as int, '${j['version']}', '${j['url']}', '${j['notes'] ?? ''}');
      return mine > 0 && u.build > mine ? u : null;
    } catch (_) {
      return null;
    }
  }
}
, multiLine: true);

  /// Whether this release explicitly asks to show the optional update dialog.
  bool? get promptUpdate => switch (_prompt.firstMatch(notes)?.group(1)) {
    '0' => false,
    '1' => true,
    _ => null,
  };

  /// The notes to show.
  String get shownNotes => notes.replaceAll(_min, '').replaceAll(_prompt, '').trim();

  /// Nothing in it for everyone: its notes were all about the freelance work
  /// (left out of the public notes, CI then writes «نسخة X من تطبيق مالي»).
  bool get nothingPublic => shownNotes.isEmpty || RegExp(r'^نسخة [\d.]+ من تطبيق مالي$').hasMatch(shownNotes);
}

/// Checks the public releases repository for a newer build than this one.
class Updater {
  static const repo = 'MohammedEOA/my-finance-releases';

  /// The newer build, once found (null: none or not checked yet).
  static final available = ValueNotifier<UpdateInfo?>(null);

  /// The last check reached the releases (so a newer build can be downloaded now).
  static bool reached = false;

  static Future<int> currentBuild() async {
    try {
      return int.tryParse((await PackageInfo.fromPlatform()).buildNumber) ?? 0;
    } catch (_) {
      return 0;
    }
  }

  /// Latest published build, or null when it can't be reached.
  static Future<UpdateInfo?> latest() async {
    final client = HttpClient()..connectionTimeout = const Duration(seconds: 10);
    try {
      final req = await client.getUrl(Uri.parse('https://api.github.com/repos/$repo/releases/latest'));
      req.headers.set('Accept', 'application/vnd.github+json');
      final res = await req.close().timeout(const Duration(seconds: 15));
      if (res.statusCode != 200) return null;
      final j = jsonDecode(await res.transform(utf8.decoder).join()) as Map<String, dynamic>;
      final build = int.tryParse(RegExp(r'(\d+)').firstMatch('${j['tag_name']}')?.group(1) ?? '');
      final assets = (j['assets'] as List?) ?? const [];
      final apk = assets.cast<Map<String, dynamic>>().where((a) => '${a['name']}'.endsWith('.apk')).firstOrNull;
      if (build == null || apk == null) return null;
      final title = '${j['name'] ?? ''}';
      final version = RegExp(r'^[\d.]+').firstMatch(title)?.group(0) ?? '';
      return UpdateInfo(build, version, '${apk['browser_download_url']}', '${j['body'] ?? ''}'.trim());
    } catch (e) {
      debugPrint('update check failed: $e');
      return null;
    } finally {
      client.close(force: true);
    }
  }

  /// Looks for a newer build (at most every 6 hours unless [force]); returns it.
  /// One small request each time, only when the app is opened or brought back.
  /// What was found is kept, so the «المزيد» banner shows after a restart too.
  /// [notify] is called once per new build.
  static Future<UpdateInfo?> check(AppDatabase db, {bool force = false, void Function(UpdateInfo u)? notify}) async {
    final now = DateTime.now();
    final mine = await currentBuild();
    final last = DateTime.tryParse(await db.getMeta('update_checked') ?? '');
    if (!force && last != null && now.difference(last) < const Duration(hours: 6)) {
      available.value ??= _stored(await db.getMeta('update_found'), mine);
      return available.value;
    }
    await db.setMeta('update_checked', now.toIso8601String());
    final u = await latest();
    reached = u != null;
    if (u == null) {
      // Offline: keep what was found before.
      available.value ??= _stored(await db.getMeta('update_found'), mine);
      return available.value;
    }
    if (mine == 0 || u.build <= mine) {
      available.value = null;
      await db.setMeta('update_found', null);
      return null;
    }
    available.value = u;
    await db.setMeta(
      'update_found',
      jsonEncode({'build': u.build, 'version': u.version, 'url': u.url, 'notes': u.notes}),
    );
    if (await db.getMeta('update_notified') != '${u.build}') {
      await db.setMeta('update_notified', '${u.build}');
      notify?.call(u);
    }
    return u;
  }

  static UpdateInfo? _stored(String? raw, int mine) {
    if (raw == null) return null;
    try {
      final j = jsonDecode(raw) as Map<String, dynamic>;
      final u = UpdateInfo(j['build'] as int, '${j['version']}', '${j['url']}', '${j['notes'] ?? ''}');
      return mine > 0 && u.build > mine ? u : null;
    } catch (_) {
      return null;
    }
  }
}
