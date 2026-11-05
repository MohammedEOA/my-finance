import 'dart:io';

import 'package:image_picker/image_picker.dart';
import 'package:path_provider/path_provider.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config.dart';
import '../data/db.dart';
import '../data/models.dart';

/// Receipt photos: kept on the phone and copied to the private `receipts`
/// storage bucket under `<space id>/<file>`, so family members can see them.
class Receipts {
  static const bucket = 'receipts';
  static final _picker = ImagePicker();

  static Future<Directory> _dir() async {
    final d = Directory('${(await getApplicationDocumentsDirectory()).path}/receipts');
    if (!await d.exists()) await d.create(recursive: true);
    return d;
  }

  static Future<File> localFile(String name) async => File('${(await _dir()).path}/$name');

  /// Opens the camera or gallery; returns the new file name, or null if cancelled.
  static Future<String?> pick({required bool camera, required String txnId}) async {
    final x = await _picker.pickImage(
      source: camera ? ImageSource.camera : ImageSource.gallery,
      maxWidth: 1600,
      imageQuality: 70,
    );
    if (x == null) return null;
    final name = '$txnId-${DateTime.now().millisecondsSinceEpoch}.jpg';
    await File(x.path).copy((await localFile(name)).path);
    return name;
  }

  static bool get _cloud => cloudConfigured && Supabase.instance.client.auth.currentUser != null;

  /// Local copy if present, otherwise downloads it from the cloud.
  static Future<File?> open(Txn t) async {
    if (t.receipt == null) return null;
    final f = await localFile(t.receipt!);
    if (await f.exists()) return f;
    if (!_cloud) return null;
    try {
      final bytes = await Supabase.instance.client.storage.from(bucket).download('${t.spaceId}/${t.receipt}');
      await f.writeAsBytes(bytes, flush: true);
      return f;
    } catch (_) {
      return null;
    }
  }

  /// Uploads photos taken on this phone that are not in the cloud yet.
  static Future<void> uploadPending(AppDatabase db, List<Txn> txns) async {
    if (!_cloud) return;
    final storage = Supabase.instance.client.storage.from(bucket);
    for (final t in txns) {
      if (t.receipt == null || t.spaceId == personalSpace) continue;
      final key = 'uploaded:${t.receipt}';
      if (await db.getMeta(key) != null) continue;
      final f = await localFile(t.receipt!);
      if (!await f.exists()) continue;
      await storage.upload(
        '${t.spaceId}/${t.receipt}',
        f,
        fileOptions: const FileOptions(upsert: true, contentType: 'image/jpeg'),
      );
      await db.setMeta(key, '1');
    }
  }
}
