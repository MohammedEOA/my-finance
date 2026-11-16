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

  /// What changed, one line per item (may be empty).
  final String notes;
  const UpdateInfo(this.build, this.version, this.url, [this.notes = '']);
}

/// Checks the public releases repository for a newer build than this one.
class Updater {
  static const repo = 'MohammedEOA/my-finance-releases';

  /// The newer build, once found (null: none or not checked yet).
  static final available = ValueNotifier<UpdateInfo?>(null);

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
  /// [notify] is called once per new build.
  static Future<UpdateInfo?> check(AppDatabase db, {bool force = false, void Function(UpdateInfo u)? notify}) async {
    final now = DateTime.now();
    final last = DateTime.tryParse(await db.getMeta('update_checked') ?? '');
    if (!force && last != null && now.difference(last) < const Duration(hours: 6)) return available.value;
    await db.setMeta('update_checked', now.toIso8601String());
    final u = await latest();
    final mine = await currentBuild();
    if (u == null || mine == 0 || u.build <= mine) {
      if (u != null) available.value = null;
      return null;
    }
    available.value = u;
    if (await db.getMeta('update_notified') != '${u.build}') {
      await db.setMeta('update_notified', '${u.build}');
      notify?.call(u);
    }
    return u;
  }
}
