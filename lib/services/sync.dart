import 'dart:convert';

import 'package:flutter/foundation.dart';
import 'package:supabase_flutter/supabase_flutter.dart';

import '../config.dart';
import '../data/db.dart';
import '../data/models.dart';
import '../state/app_state.dart';
import '../util/error_log.dart';
import '../util/format.dart';
import 'push.dart';
import 'receipts.dart';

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

  /// The last sync failed only for want of a connection (it tries again by itself).
  bool offline = false;
  static const offlineText = 'انقطع الاتصال بالإنترنت أثناء المزامنة. تُرفع بياناتك تلقائياً حين يعود الاتصال.';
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

  static final _emailPattern = RegExp(r'^[^@\s]+@[^@\s]+\.[^@\s]+$');

  /// Returns an error message, or null on success.
  Future<String?> register(String username, String email, String password) async {
    username = username.trim().toLowerCase();
    email = email.trim().toLowerCase();
    final invalid = validate(username, password);
    if (invalid != null) return invalid;
    if (!_emailPattern.hasMatch(email)) return 'اكتب بريداً إلكترونياً صحيحاً';
    try {
      bool taken = false;
      try {
        taken = await _c.rpc('username_taken', params: {'p_username': username}) == true;
      } on PostgrestException {
        // Older server without the check; setup_account still rejects duplicates.
      }
      if (taken) return 'اسم المستخدم محجوز، اختر اسماً آخر';
      final res = await _c.auth.signUp(email: email, password: password, data: {'username': username});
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

  /// Email for a login name: an email as typed, or the one behind a username.
  Future<String?> _resolveEmail(String login) async {
    login = login.trim().toLowerCase();
    if (login.contains('@')) return login;
    try {
      return await _c.rpc('login_email', params: {'p_username': login}) as String?;
    } on PostgrestException {
      return null; // server not updated yet: fall back to the synthetic address
    }
  }

  /// [login] is an email or a username.
  Future<String?> login(String login, String password) async {
    try {
      final email = await _resolveEmail(login) ?? emailFor(login.trim().toLowerCase());
      final res = await _c.auth.signInWithPassword(email: email, password: password);
      final username = res.user?.userMetadata?['username'] as String? ?? login.trim().toLowerCase();
      await _afterSignIn(username);
      return null;
    } on AuthException catch (e) {
      return _authMessage(e);
    } catch (e) {
      return _networkMessage(e);
    }
  }

  // ---------------- password recovery by email ----------------

  /// Step 1: emails a one-time code. Returns the email used, or throws a message.
  Future<(String?, String?)> sendRecoveryCode(String login) async {
    try {
      final email = await _resolveEmail(login);
      if (email == null || email.endsWith('@users.myfinance.app')) {
        return (null, 'لا يوجد بريد مرتبط بهذا الحساب. اطلب من مدير المشروع تعيين رمز جديد.');
      }
      await _c.auth.resetPasswordForEmail(email);
      return (email, null);
    } on AuthException catch (e) {
      return (null, _authMessage(e));
    } catch (e) {
      return (null, _networkMessage(e));
    }
  }

  /// Step 2: the code from the email plus the new password.
  Future<String?> resetWithCode(String email, String code, String newPassword) async {
    if (newPassword.length < 6) return 'الرمز 6 خانات على الأقل';
    try {
      final res = await _c.auth.verifyOTP(type: OtpType.recovery, email: email, token: code.trim());
      if (res.session == null) return 'الكود غير صحيح أو انتهت صلاحيته';
      await _c.auth.updateUser(UserAttributes(password: newPassword));
      await _afterSignIn(res.user?.userMetadata?['username'] as String? ?? email.split('@').first);
      return null;
    } on AuthException catch (e) {
      return e.message.toLowerCase().contains('expired') || e.message.toLowerCase().contains('invalid')
          ? 'الكود غير صحيح أو انتهت صلاحيته'
          : _authMessage(e);
    } catch (e) {
      return _networkMessage(e);
    }
  }

  /// The real email of the signed-in account, or null for username-only accounts.
  String? get email {
    final e = configured ? _c.auth.currentUser?.email : null;
    return e == null || e.endsWith('@users.myfinance.app') ? null : e;
  }

  /// Adds or changes the recovery email: sends a confirmation code to it.
  Future<String?> requestEmailChange(String newEmail) async {
    newEmail = newEmail.trim().toLowerCase();
    if (!_emailPattern.hasMatch(newEmail)) return 'اكتب بريداً إلكترونياً صحيحاً';
    try {
      await _c.auth.updateUser(UserAttributes(email: newEmail));
      return null;
    } on AuthException catch (e) {
      return _authMessage(e);
    } catch (e) {
      return _networkMessage(e);
    }
  }

  Future<String?> confirmEmailChange(String newEmail, String code) async {
    try {
      await _c.auth.verifyOTP(type: OtpType.emailChange, email: newEmail.trim().toLowerCase(), token: code.trim());
      await _c.auth.refreshSession();
      notifyListeners();
      return null;
    } on AuthException catch (e) {
      return e.message.toLowerCase().contains('expired') || e.message.toLowerCase().contains('invalid')
          ? 'الكود غير صحيح أو انتهت صلاحيته'
          : _authMessage(e);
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
    await Push.register(state);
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
    await Push.unregister(state);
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

  /// Renames a family space for all its members.
  Future<String?> renameFamily(String id, String name) async {
    try {
      await _c.rpc('rename_space', params: {'p_id': id, 'p_name': name.trim()});
      await _refreshSpaces();
      await state.load();
      return null;
    } on PostgrestException catch (e) {
      return e.code == 'PGRST202' ? 'شغّل ملف التحديث في Supabase أولاً' : e.message;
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

  Future<void> sync({bool onlyReloadOnChange = false}) async {
    if (!signedIn || syncing) return;
    syncing = true;
    notifyListeners();
    var changed = false;
    try {
      serverOutdated = false;
      changed = await _refreshSpaces();
      await _refreshPeople();
      await _push();
      changed = await _pull() || changed;
      // Settings and trips: in line with the cloud copy, and what changed here goes up.
      final personal = await _db.getMeta('personal_space');
      if (personal != null && !_kvMissing) {
        changed = await _db.syncKv(personal) || changed;
        await _push();
      }
      if (await state.runRecurring(onChanged: () => changed = true) > 0) await _push();
      try {
        await Receipts.uploadPending(_db, state.allTxns);
      } catch (e) {
        debugPrint('receipt upload failed: $e');
      }
      lastSync = DateTime.now();
      await _db.setMeta('last_sync', lastSync!.toIso8601String());
      error = null;
      offline = false;
    } catch (e) {
      changed = true;
      debugPrint('sync failed: $e');
      error = _networkMessage(e);
      offline = error == offlineText;
    } finally {
      pending = await _db.dirtyCount();
      syncing = false;
      if (!onlyReloadOnChange || changed) await state.load();
      notifyListeners();
    }
  }

  Future<bool> _refreshSpaces() async {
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
    if (list.isEmpty) return false;
    final previous = await _db.spaces();
    String snapshot(List<Space> spaces) => jsonEncode(spaces.map((s) => s.toMap()).toList());
    if (snapshot(previous) == snapshot(list)) return false;
    final ids = list.map((s) => s.id).toSet();
    for (final old in previous) {
      if (!ids.contains(old.id)) await _db.dropSpaceLocally(old.id);
    }
    final previousIds = previous.map((s) => s.id).toSet();
    if (list.any((s) => !previousIds.contains(s.id))) {
      // A membership added on another device can expose rows older than the cursor.
      // Reset before persisting the spaces so a failed refresh can safely retry.
      for (final t in syncedTables) {
        await _db.setMeta('rev_$t', null);
      }
    }
    await _db.replaceSpaces(list);
    return true;
  }

  /// Display names of me and the people I share spaces with.
  Future<void> _refreshPeople() async {
    try {
      final rows = (await _c.rpc('my_people')) as List;
      await state.setPeople({
        for (final r in rows.cast<Map<String, dynamic>>())
          r['username'] as String: (r['display_name'] as String?) ?? '',
      });
    } on PostgrestException catch (e) {
      debugPrint('my_people unavailable: ${e.message}');
      serverOutdated = true;
    }
  }

  /// Changes the name the family sees (the username used to sign in stays).
  Future<String?> setDisplayName(String name) async {
    if (!signedIn) return 'سجّل الدخول أولاً';
    try {
      await _c.rpc('set_display_name', params: {'p_name': name.trim()});
      await _refreshPeople();
      return null;
    } on PostgrestException catch (e) {
      return e.code == 'PGRST202' ? 'شغّل ملف التحديث في Supabase أولاً' : e.message;
    } catch (e) {
      return _networkMessage(e);
    }
  }

  /// True when the server lacks tables or columns this version uses.
  bool serverOutdated = false;

  static bool _missingTable(PostgrestException e) =>
      e.code == 'PGRST205' || e.code == '42P01' || e.message.contains('Could not find the table');

  /// The column a PGRST204 error names ("Could not find the 'x' column of ...").
  static String? missingColumn(PostgrestException e) =>
      e.code == 'PGRST204' ? RegExp(r"'([A-Za-z0-9_]+)' column").firstMatch(e.message)?.group(1) : null;

  Future<void> _push() async {
    final spaceIds = (await _db.spaces()).map((s) => s.id).toSet();
    for (final t in syncedTables) {
      final rows = (await _db.dirtyRows(t)).where((r) => spaceIds.contains(r['space_id'])).toList();
      // Newer columns the server doesn't have yet: the rest of a row goes
      // anyway, and a row with a value in one of them stays waiting for it.
      final missing = <String>{};
      chunks:
      for (var i = 0; i < rows.length; i += 200) {
        final chunk = rows.sublist(i, i + 200 > rows.length ? rows.length : i + 200);
        while (true) {
          final payload = [
            for (final r in chunk) Map.of(r)..removeWhere((k, _) => k == 'dirty' || missing.contains(k)),
          ];
          try {
            await _c.from(t).upsert(payload);
            break;
          } on PostgrestException catch (e) {
            if (_missingTable(e)) {
              serverOutdated = true;
              break chunks; // keep the rows dirty until the server has the table
            }
            if (e.code != 'PGRST204') rethrow;
            serverOutdated = true;
            final col = missingColumn(e);
            if (col == null || col == 'id' || missing.contains(col) || !chunk.first.containsKey(col)) {
              break chunks; // can't tell which column: keep everything waiting
            }
            missing.add(col);
          }
        }
        for (final r in chunk) {
          if (missing.any((k) => r[k] != null)) continue;
          await _db.markClean(t, r['id'] as String, r['updated_at'] as String);
        }
      }
    }
  }

  /// The server has no table for settings and trips yet (its update not run).
  bool _kvMissing = false;

  Future<bool> _pull() async {
    var changed = false;
    _kvMissing = false;
    for (final t in syncedTables) {
      var last = int.tryParse(await _db.getMeta('rev_$t') ?? '') ?? 0;
      // A small overlap catches writes that committed out of order.
      final previousRev = last;
      var from = last > 50 ? last - 50 : 0;
      while (true) {
        List rows;
        try {
          rows = (await _c.from(t).select().gt('rev', from).order('rev').limit(1000)) as List;
        } on PostgrestException catch (e) {
          if (!_missingTable(e)) rethrow;
          serverOutdated = true;
          if (t == AppDatabase.kvTable) _kvMissing = true;
          break;
        }
        for (final r in rows.cast<Map<String, dynamic>>()) {
          final rev = (r['rev'] as num).toInt();
          if (rev > last) last = rev;
          changed =
              await _db.applyRemote(
                t,
                Map<String, Object?>.of(r)
                  ..remove('rev')
                  ..remove('created_by'),
              ) ||
              changed;
        }
        if (rows.length < 1000) break;
        from = last;
      }
      if (last != previousRev) await _db.setMeta('rev_$t', '$last');
    }
    // A personal space that is still empty after the first pull gets starter rows.
    final personal = await _db.getMeta('personal_space');
    if (personal != null) {
      final hasAccounts = await _db.db.query('accounts', where: 'space_id = ?', whereArgs: [personal], limit: 1);
      if (hasAccounts.isEmpty) {
        await _db.seedNewSpace(personal);
        changed = true;
        await _push();
      }
    }
    return changed;
  }

  String _authMessage(AuthException e) {
    final m = e.message.toLowerCase();
    if (m.contains('invalid login')) return 'اسم المستخدم أو الرمز غير صحيح';
    if (m.contains('already registered') || m.contains('already exists')) return 'هذا البريد مسجّل من قبل، جرّب الدخول';
    if (m.contains('rate limit') || m.contains('too many')) return 'محاولات كثيرة، انتظر قليلاً ثم حاول';
    if (m.contains('smtp') || m.contains('sending')) {
      return 'تعذّر إرسال البريد. تأكد من إعداد البريد (SMTP) في Supabase.';
    }
    if (m.contains('password')) return 'الرمز ضعيف، استخدم 6 خانات على الأقل';
    return 'تعذّر الدخول: ${e.message}';
  }

  String _networkMessage(Object e) => friendlyError(e);

  /// Words for the person instead of the technical error (kept in the error log).
  static String friendlyError(Object e) {
    logError('sync', e);
    final m = e.toString().toLowerCase();
    const net = [
      'socket',
      'failed host',
      'network',
      'timed out',
      'timeout',
      'connection',
      'clientexception',
      'handshake',
      'unreachable',
      'no address',
      'broken pipe',
    ];
    if (net.any(m.contains)) {
      return offlineText;
    }
    if (m.contains('jwt') || m.contains('token') || m.contains('401') || m.contains('unauthorized')) {
      return 'انتهت جلسة الدخول. سجّل الدخول مرة أخرى لتُرفع بياناتك.';
    }
    if (RegExp(r'\b5\d\d\b').hasMatch(m) || m.contains('service unavailable') || m.contains('bad gateway')) {
      return 'الخادم مشغول الآن. ستُعاد المحاولة تلقائياً بعد قليل.';
    }
    return 'تعذّرت المزامنة هذه المرة، وستُعاد المحاولة تلقائياً. بياناتك محفوظة في الجوال.';
  }
}
