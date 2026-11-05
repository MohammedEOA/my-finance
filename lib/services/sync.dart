import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config.dart';
import '../data/db.dart';
import '../data/models.dart';
import '../state/app_state.dart';
import '../util/format.dart';

/// Sign-in plus two-way sync with Supabase.
///
/// Every local edit marks its row dirty. A sync uploads dirty rows, then pulls
/// every row the server changed since the last pull (tracked per table by the
/// server's `rev` counter). The phone keeps working offline; syncing simply
/// catches up whenever there is a connection.
class SyncService extends ChangeNotifier {
  final AppState state;
  SyncService(this.state);

  AppDatabase get _db => state.db;
  SupabaseClient get _c => Supabase.instance.client;

  bool syncing = false;
  DateTime? lastSync;
  String? error;
  int pending = 0;

  bool get configured => cloudConfigured;
  bool get signedIn => configured && _c.auth.currentUser != null;
  String? get username => configured ? (_c.auth.currentUser?.userMetadata?['username'] as String?) : null;

  static final _usernamePattern = RegExp(r'^[a-z0-9_]{3,20}$');
  static String emailFor(String username) => '$username@users.myfinance.app';

  Future<void> init() async {
    if (!configured) return;
    final last = await _db.getMeta('last_sync');
    lastSync = last == null ? null : DateTime.tryParse(last);
    pending = await _db.dirtyCount();
    notifyListeners();
  }

  // ---------------- account ----------------

  String? validate(String username, String password) {
    if (!_usernamePattern.hasMatch(username)) {
      return 'اسم المستخدم من 3 إلى 20 حرفاً إنجليزياً صغيراً أو أرقاماً أو _';
    }
    if (password.length < 6) return 'الرمز 6 خانات على الأقل';
    return null;
  }

  /// Returns an error message, or null on success.
  Future<String?> register(String username, String password) async {
    username = username.trim().toLowerCase();
    final invalid = validate(username, password);
    if (invalid != null) return invalid;
    try {
      final res = await _c.auth.signUp(email: emailFor(username), password: password, data: {'username': username});
      if (res.session == null) {
        return 'أُنشئ الحساب لكن «تأكيد البريد» مفعّل في Supabase. أطفئه ثم سجّل الدخول.';
      }
      await _afterSignIn(username);
      return null;
    } on AuthException catch (e) {
      return _authMessage(e);
    } catch (e) {
      return _networkMessage(e);
    }
  }

  Future<String?> login(String username, String password) async {
    username = username.trim().toLowerCase();
    try {
      await _c.auth.signInWithPassword(email: emailFor(username), password: password);
      await _afterSignIn(username);
      return null;
    } on AuthException catch (e) {
      return _authMessage(e);
    } catch (e) {
      return _networkMessage(e);
    }
  }

  Future<void> _afterSignIn(String username) async {
    final personalId = await _c.rpc('setup_account', params: {'p_username': username}) as String;
    if (await _db.hasUserData()) {
      // Keep what was recorded on this phone before signing in.
      await _db.reassignSpace(personalSpace, personalId);
    } else {
      // Fresh install: drop the starter rows; the account may already hold data.
      await _db.clearSpace(personalSpace);
    }
    for (final t in syncedTables) {
      await _db.setMeta('rev_$t', null);
    }
    await _db.setMeta('personal_space', personalId);
    await _db.setMeta('current_space', personalId);
    await sync();
  }

  Future<String?> changePassword(String password) async {
    if (password.length < 6) return 'الرمز 6 خانات على الأقل';
    try {
      await _c.auth.updateUser(UserAttributes(password: password));
      return null;
    } on AuthException catch (e) {
      return _authMessage(e);
    } catch (e) {
      return _networkMessage(e);
    }
  }

  /// Signs out and clears this phone (everything is already in the cloud).
  Future<String?> logout() async {
    await sync();
    if (await _db.dirtyCount() > 0) {
      return 'توجد تغييرات لم تُرفع بعد. اتصل بالإنترنت وحاول مرة أخرى.';
    }
    await _c.auth.signOut();
    await _db.resetAll();
    lastSync = null;
    pending = 0;
    await state.load();
    notifyListeners();
    return null;
  }

  // ---------------- family spaces ----------------

  Future<String?> createFamily(String name) async {
    try {
      final id = 'f-${newId()}';
      final code = await _c.rpc('create_family_space', params: {'p_id': id, 'p_name': name}) as String;
      await _db.addSpace(Space(id: id, name: name, kind: 'family', inviteCode: code, members: [username ?? '']));
      await _db.seedNewSpace(id);
      await _db.setMeta('current_space', id);
      await sync();
      return null;
    } catch (e) {
      return _networkMessage(e);
    }
  }

  Future<String?> joinFamily(String code) async {
    try {
      final id = await _c.rpc('join_space', params: {'p_code': code.trim().toUpperCase()}) as String;
      // The family's rows are older than our last pull, so pull everything again.
      for (final t in syncedTables) {
        await _db.setMeta('rev_$t', null);
      }
      await _db.setMeta('current_space', id);
      await sync();
      return null;
    } on PostgrestException catch (e) {
      return e.message.contains('invalid code') ? 'رمز الدعوة غير صحيح' : _networkMessage(e);
    } catch (e) {
      return _networkMessage(e);
    }
  }

  Future<String?> leaveFamily(String id) async {
    try {
      await sync();
      await _c.rpc('leave_space', params: {'p_id': id});
      await _db.dropSpaceLocally(id);
      await _db.setMeta('current_space', await _db.getMeta('personal_space'));
      await state.load();
      return null;
    } catch (e) {
      return _networkMessage(e);
    }
  }

  // ---------------- sync ----------------

  Future<void> sync() async {
    if (!signedIn || syncing) return;
    syncing = true;
    notifyListeners();
    try {
      await _refreshSpaces();
      await _push();
      await _pull();
      lastSync = DateTime.now();
      await _db.setMeta('last_sync', lastSync!.toIso8601String());
      error = null;
    } catch (e) {
      debugPrint('sync failed: $e');
      error = _networkMessage(e);
    } finally {
      pending = await _db.dirtyCount();
      syncing = false;
      await state.load();
      notifyListeners();
    }
  }

  Future<void> _refreshSpaces() async {
    final rows = (await _c.rpc('my_spaces')) as List;
    final list = [
      for (final r in rows.cast<Map<String, dynamic>>())
        Space(
          id: r['id'] as String,
          name: r['name'] as String,
          kind: r['kind'] as String,
          inviteCode: r['invite_code'] as String?,
          members: ((r['members'] as List?) ?? const []).cast<String>(),
        ),
    ];
    if (list.isEmpty) return;
    final ids = list.map((s) => s.id).toSet();
    for (final old in await _db.spaces()) {
      if (!ids.contains(old.id)) await _db.dropSpaceLocally(old.id);
    }
    await _db.replaceSpaces(list);
  }

  Future<void> _push() async {
    final spaceIds = (await _db.spaces()).map((s) => s.id).toSet();
    for (final t in syncedTables) {
      final rows = (await _db.dirtyRows(t)).where((r) => spaceIds.contains(r['space_id'])).toList();
      for (var i = 0; i < rows.length; i += 200) {
        final chunk = rows.sublist(i, i + 200 > rows.length ? rows.length : i + 200);
        await _c.from(t).upsert([for (final r in chunk) Map.of(r)..remove('dirty')]);
        for (final r in chunk) {
          await _db.markClean(t, r['id'] as String, r['updated_at'] as String);
        }
      }
    }
  }

  Future<void> _pull() async {
    for (final t in syncedTables) {
      var last = int.tryParse(await _db.getMeta('rev_$t') ?? '') ?? 0;
      // A small overlap catches writes that committed out of order.
      var from = last > 50 ? last - 50 : 0;
      while (true) {
        final rows = (await _c.from(t).select().gt('rev', from).order('rev').limit(1000)) as List;
        for (final r in rows.cast<Map<String, dynamic>>()) {
          final rev = (r['rev'] as num).toInt();
          if (rev > last) last = rev;
          await _db.applyRemote(
            t,
            Map<String, Object?>.of(r)
              ..remove('rev')
              ..remove('created_by'),
          );
        }
        if (rows.length < 1000) break;
        from = last;
      }
      await _db.setMeta('rev_$t', '$last');
    }
    // A personal space that is still empty after the first pull gets starter rows.
    final personal = await _db.getMeta('personal_space');
    if (personal != null) {
      final hasAccounts = await _db.db.query('accounts', where: 'space_id = ?', whereArgs: [personal], limit: 1);
      if (hasAccounts.isEmpty) {
        await _db.seedNewSpace(personal);
        await _push();
      }
    }
  }

  String _authMessage(AuthException e) {
    final m = e.message.toLowerCase();
    if (m.contains('invalid login')) return 'اسم المستخدم أو الرمز غير صحيح';
    if (m.contains('already registered') || m.contains('already exists')) return 'اسم المستخدم محجوز، اختر اسماً آخر';
    if (m.contains('password')) return 'الرمز ضعيف، استخدم 6 خانات على الأقل';
    return 'تعذّر الدخول: ${e.message}';
  }

  String _networkMessage(Object e) {
    final m = e.toString().toLowerCase();
    if (m.contains('socket') || m.contains('failed host') || m.contains('network') || m.contains('timed out')) {
      return 'لا يوجد اتصال بالإنترنت';
    }
    return 'حدث خطأ: $e';
  }
}
