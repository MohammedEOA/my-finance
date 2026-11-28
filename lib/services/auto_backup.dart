import 'dart:convert';
import 'dart:io';

import 'package:flutter/foundation.dart';

import '../data/db.dart';
import '../data/models.dart';
import '../util/format.dart';

/// A daily copy of all data in the phone's public Documents/مالي folder.
/// Unlike the app's own storage, that folder survives uninstalling the app,
/// so the data can always be restored from "نسخة احتياطية ← استعادة من ملف".
class AutoBackup {
  static const folder = '/storage/emulated/0/Documents/مالي';
  static const keep = 7;

  /// Writes today's backup once per day. Returns the file path, or null.
  static Future<String?> runDaily(AppDatabase db, {bool force = false}) async {
    if (!Platform.isAndroid) return null;
    final today = dayString(DateTime.now());
    if (!force && await db.getMeta('auto_backup_day') == today) return null;
    if (!await db.hasUserData()) return null;
    try {
      final dir = Directory(folder);
      if (!await dir.exists()) await dir.create(recursive: true);
      final dump = await db.dumpAll();
      final json = jsonEncode({'app': 'my_finance', 'version': 1, 'created': nowIso(), 'data': dump});
      final path = '$folder/mali-backup-$today.json';
      final staging = await dir.createTemp('.backup-');
      try {
        final tmp = File('${staging.path}/backup.tmp');
        await tmp.writeAsString(json, flush: true);
        await tmp.rename(path);
      } finally {
        try {
          await staging.delete(recursive: true);
        } on FileSystemException {
          // The backup itself is independent of cleaning the temporary directory.
        }
      }
      await db.setMeta('auto_backup_day', today);
      await db.setMeta('auto_backup_path', path);
      await db.setMeta('auto_backup_error', null);
      await _prune(dir);
      return path;
    } catch (e) {
      debugPrint('auto backup failed: $e');
      await db.setMeta('auto_backup_error', '$e');
      return null;
    }
  }

  static Future<void> _prune(Directory dir) async {
    final files = await dir
        .list()
        .where((f) => f is File && f.path.contains('mali-backup-') && f.path.endsWith('.json'))
        .cast<File>()
        .toList();
    files.sort((a, b) => b.path.compareTo(a.path));
    for (final f in files.skip(keep)) {
      try {
        await f.delete();
      } catch (_) {
        // A file written by an earlier install of the app can't be deleted; harmless.
      }
    }
  }
}
