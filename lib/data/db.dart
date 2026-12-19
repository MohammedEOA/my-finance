import 'dart:convert';

import 'package:flutter/foundation.dart' show mapEquals;
import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../util/format.dart';
import 'models.dart';
import 'purchases.dart';

/// Every table carries space_id / updated_at / deleted so the cloud sync
/// (personal + family spaces) can be added later without migrating data.
const personalSpace = 'personal';

const syncedTables = [
  'accounts',
  'categories',
  'transactions',
  'debts',
  'installments',
  'budgets',
  'recurring',
  'goals',
  'shop_items',
  'shop_brands',
  'wishlist',
  'car_parts',
  'car_logs',
  'shop_history',
  AppDatabase.kvTable,
];

const _sync =
    '''
      space_id TEXT NOT NULL DEFAULT '$personalSpace',
      created_at TEXT NOT NULL,
      updated_at TEXT NOT NULL,
      deleted INTEGER NOT NULL DEFAULT 0''';

class AppDatabase {
  final Database db;
  AppDatabase._(this.db);

  static Future<AppDatabase> open({DatabaseFactory? factory, String? path}) async {
    final f = factory ?? databaseFactory;
    final dbPath = path ?? p.join(await f.getDatabasesPath(), 'my_finance.db');
    final db = await f.openDatabase(
      dbPath,
      options: OpenDatabaseOptions(
        version: 19,
        onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
        onCreate: (db, _) async {
          await _createSchema(db);
          await _createDebtSchema(db);
          await _createSyncSchema(db, const ['accounts', 'categories', 'transactions', 'debts', 'installments']);
          await _createV4Schema(db);
          await _createV5Schema(db);
          await _createV6Schema(db);
          await _createV7Schema(db);
          await _createV8Schema(db);
          await _createV9Schema(db);
          await db.execute('ALTER TABLE recurring ADD COLUMN end_date TEXT');
          await db.execute('ALTER TABLE debts ADD COLUMN pay_weekday INTEGER');
          await _createV12Schema(db);
          await _createV13Schema(db);
          await _createV14Schema(db);
          await _createV15Schema(db);
          await _createV16Schema(db);
          await _createV17Schema(db);
          await _createV18Schema(db);
          await _createV19Schema(db);
          await seedSpace(db, personalSpace);
        },
        onUpgrade: (db, from, to) async {
          if (from < 2) await _createDebtSchema(db);
          if (from < 3) {
            await _createSyncSchema(db, const ['accounts', 'categories', 'transactions', 'debts', 'installments']);
          }
          if (from < 4) await _createV4Schema(db);
          if (from < 5) await _createV5Schema(db);
          if (from < 6) await _createV6Schema(db);
          if (from < 7) await _createV7Schema(db);
          if (from < 8) await _createV8Schema(db);
          if (from < 9) await _createV9Schema(db);
          if (from < 10) await db.execute('ALTER TABLE recurring ADD COLUMN end_date TEXT');
          if (from < 11) await db.execute('ALTER TABLE debts ADD COLUMN pay_weekday INTEGER');
          if (from < 12) await _createV12Schema(db);
          if (from < 13) await _createV13Schema(db);
          if (from < 14) await _createV14Schema(db);
          if (from < 15) await _createV15Schema(db);
          if (from < 16) await _createV16Schema(db);
          if (from < 17) await _createV17Schema(db);
          if (from < 18) await _createV18Schema(db);
          if (from < 19) await _createV19Schema(db);
        },
      ),
    );
    final out = AppDatabase._(db);
    out.kvSpace = await out.getMeta('kv_ready');
    return out;
  }

  static Future<void> _createSchema(Database db) async {
    const sync = _sync;
    await db.execute('''
      CREATE TABLE accounts (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        type TEXT NOT NULL,
        opening_balance INTEGER NOT NULL DEFAULT 0,
        color INTEGER NOT NULL,
        archived INTEGER NOT NULL DEFAULT 0,
        $sync)''');
    await db.execute('''
      CREATE TABLE categories (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        kind TEXT NOT NULL,
        icon TEXT NOT NULL,
        color INTEGER NOT NULL,
        $sync)''');
    await db.execute('''
      CREATE TABLE transactions (
        id TEXT PRIMARY KEY,
        kind TEXT NOT NULL,
        amount INTEGER NOT NULL CHECK (amount > 0),
        account_id TEXT NOT NULL REFERENCES accounts(id),
        to_account_id TEXT REFERENCES accounts(id),
        category_id TEXT REFERENCES categories(id),
        date TEXT NOT NULL,
        note TEXT NOT NULL DEFAULT '',
        debt_id TEXT,
        $sync)''');
    await db.execute('CREATE INDEX idx_txn_date ON transactions(date)');
  }

  static Future<void> _createDebtSchema(Database db) async {
    await db.execute('''
      CREATE TABLE debts (
        id TEXT PRIMARY KEY,
        direction TEXT NOT NULL,
        person TEXT NOT NULL,
        amount INTEGER NOT NULL CHECK (amount > 0),
        mode TEXT NOT NULL,
        start_date TEXT NOT NULL,
        due_date TEXT,
        note TEXT NOT NULL DEFAULT '',
        $_sync)''');
    await db.execute('''
      CREATE TABLE installments (
        id TEXT PRIMARY KEY,
        debt_id TEXT NOT NULL REFERENCES debts(id),
        seq INTEGER NOT NULL,
        due_date TEXT NOT NULL,
        amount INTEGER NOT NULL,
        $_sync)''');
  }

  /// dirty = changed on this phone and not yet uploaded. Existing rows start
  /// dirty so they are uploaded on the first sync.
  static Future<void> _createSyncSchema(Database db, List<String> tables) async {
    for (final t in tables) {
      await db.execute('ALTER TABLE $t ADD COLUMN dirty INTEGER NOT NULL DEFAULT 1');
    }
    await db.execute('CREATE TABLE meta (key TEXT PRIMARY KEY, value TEXT)');
    await db.execute(
      'CREATE TABLE spaces (id TEXT PRIMARY KEY, name TEXT NOT NULL, kind TEXT NOT NULL, '
      "invite_code TEXT, members TEXT NOT NULL DEFAULT '')",
    );
    await db.insert('spaces', {'id': personalSpace, 'name': 'شخصي', 'kind': 'personal'});
  }

  /// Budgets, recurring transactions, savings goals and receipt photos.
  static Future<void> _createV4Schema(Database db) async {
    await db.execute("ALTER TABLE transactions ADD COLUMN receipt TEXT");
    await db.execute('''
      CREATE TABLE budgets (
        id TEXT PRIMARY KEY,
        category_id TEXT NOT NULL,
        amount INTEGER NOT NULL,
        $_sync,
        dirty INTEGER NOT NULL DEFAULT 1)''');
    await db.execute('''
      CREATE TABLE recurring (
        id TEXT PRIMARY KEY,
        kind TEXT NOT NULL,
        amount INTEGER NOT NULL,
        account_id TEXT NOT NULL,
        to_account_id TEXT,
        category_id TEXT,
        note TEXT NOT NULL DEFAULT '',
        frequency TEXT NOT NULL,
        start_date TEXT NOT NULL,
        next_date TEXT NOT NULL,
        active INTEGER NOT NULL DEFAULT 1,
        $_sync,
        dirty INTEGER NOT NULL DEFAULT 1)''');
    await db.execute('''
      CREATE TABLE goals (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        target INTEGER NOT NULL,
        saved INTEGER NOT NULL DEFAULT 0,
        target_date TEXT,
        account_id TEXT,
        icon TEXT NOT NULL,
        color INTEGER NOT NULL,
        $_sync,
        dirty INTEGER NOT NULL DEFAULT 1)''');
  }

  static Future<void> _createV5Schema(Database db) async {
    await db.execute('ALTER TABLE recurring ADD COLUMN confirm INTEGER NOT NULL DEFAULT 0');
    await db.execute('ALTER TABLE recurring ADD COLUMN snooze_date TEXT');
  }

  static Future<void> _createV6Schema(Database db) async {
    await db.execute('ALTER TABLE recurring ADD COLUMN partial INTEGER NOT NULL DEFAULT 0');
    await db.execute('ALTER TABLE recurring ADD COLUMN arrears INTEGER NOT NULL DEFAULT 0');
  }

  /// Purchases: shopping list, brands, wishlist and car maintenance.
  static Future<void> _createV7Schema(Database db) async {
    const tail = '$_sync,\n        dirty INTEGER NOT NULL DEFAULT 1';
    await db.execute('''
      CREATE TABLE shop_items (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        section TEXT NOT NULL DEFAULT '',
        subsection TEXT NOT NULL DEFAULT '',
        needed INTEGER NOT NULL DEFAULT 0,
        in_cart INTEGER NOT NULL DEFAULT 0,
        qty TEXT NOT NULL DEFAULT '',
        note TEXT NOT NULL DEFAULT '',
        $tail)''');
    await db.execute('''
      CREATE TABLE shop_brands (
        id TEXT PRIMARY KEY,
        item_id TEXT NOT NULL,
        brand TEXT NOT NULL DEFAULT '',
        size TEXT NOT NULL DEFAULT '',
        store TEXT NOT NULL DEFAULT '',
        price INTEGER,
        prev_price INTEGER,
        price_date TEXT,
        rating INTEGER NOT NULL DEFAULT 0,
        comment TEXT NOT NULL DEFAULT '',
        barcode TEXT NOT NULL DEFAULT '',
        preferred INTEGER NOT NULL DEFAULT 0,
        $tail)''');
    await db.execute('''
      CREATE TABLE wishlist (
        id TEXT PRIMARY KEY,
        category TEXT NOT NULL DEFAULT '',
        name TEXT NOT NULL,
        detail TEXT NOT NULL DEFAULT '',
        price INTEGER,
        bought INTEGER NOT NULL DEFAULT 0,
        bought_date TEXT,
        $tail)''');
    await db.execute('''
      CREATE TABLE car_parts (
        id TEXT PRIMARY KEY,
        name TEXT NOT NULL,
        interval_km INTEGER,
        interval_months INTEGER,
        price INTEGER,
        note TEXT NOT NULL DEFAULT '',
        $tail)''');
    await db.execute('''
      CREATE TABLE car_logs (
        id TEXT PRIMARY KEY,
        kind TEXT NOT NULL,
        part_id TEXT,
        title TEXT NOT NULL DEFAULT '',
        km INTEGER,
        date TEXT NOT NULL,
        cost INTEGER,
        note TEXT NOT NULL DEFAULT '',
        txn_id TEXT,
        $tail)''');
  }

  /// Custom order of shopping sections and products.
  static Future<void> _createV8Schema(Database db) async {
    await db.execute('ALTER TABLE shop_items ADD COLUMN pos INTEGER NOT NULL DEFAULT 0');
    await db.execute('ALTER TABLE shop_items ADD COLUMN section_pos INTEGER NOT NULL DEFAULT 0');
  }

  /// Who asked for a shopping item or a wish (shared family lists).
  static Future<void> _createV9Schema(Database db) async {
    await db.execute("ALTER TABLE shop_items ADD COLUMN requested_by TEXT NOT NULL DEFAULT ''");
    await db.execute("ALTER TABLE wishlist ADD COLUMN requested_by TEXT NOT NULL DEFAULT ''");
  }

  /// Custom order of wishlist categories and items.
  static Future<void> _createV12Schema(Database db) async {
    await db.execute('ALTER TABLE wishlist ADD COLUMN pos INTEGER NOT NULL DEFAULT 0');
    await db.execute('ALTER TABLE wishlist ADD COLUMN cat_pos INTEGER NOT NULL DEFAULT 0');
    await db.execute('ALTER TABLE car_parts ADD COLUMN pos INTEGER NOT NULL DEFAULT 0');
  }

  /// Quantities, the brand picked for this trip, subsection order and category order.
  static Future<void> _createV13Schema(Database db) async {
    await db.execute('ALTER TABLE shop_items ADD COLUMN sub_pos INTEGER NOT NULL DEFAULT 0');
    await db.execute('ALTER TABLE shop_items ADD COLUMN std_qty INTEGER NOT NULL DEFAULT 1');
    await db.execute('ALTER TABLE shop_items ADD COLUMN need_qty INTEGER NOT NULL DEFAULT 0');
    await db.execute('ALTER TABLE shop_items ADD COLUMN brand_id TEXT');
    await db.execute('ALTER TABLE categories ADD COLUMN pos INTEGER NOT NULL DEFAULT 0');
  }

  /// Purchase history and monthly debt plans.
  static Future<void> _createV14Schema(Database db) async {
    const tail = '$_sync,\n        dirty INTEGER NOT NULL DEFAULT 1';
    await db.execute('''
      CREATE TABLE shop_history (
        id TEXT PRIMARY KEY,
        item_id TEXT NOT NULL DEFAULT '',
        name TEXT NOT NULL DEFAULT '',
        brand TEXT NOT NULL DEFAULT '',
        qty INTEGER NOT NULL DEFAULT 1,
        unit TEXT NOT NULL DEFAULT '',
        price INTEGER,
        date TEXT NOT NULL,
        bought_by TEXT NOT NULL DEFAULT '',
        $tail)''');
    await db.execute('ALTER TABLE debts ADD COLUMN plan TEXT');
  }

  /// Bills paid by the expenses recorded in their category.
  static Future<void> _createV15Schema(Database db) async {
    await db.execute('ALTER TABLE recurring ADD COLUMN from_category INTEGER NOT NULL DEFAULT 0');
  }

  /// The month a transaction counts for, when not its date's.
  /// The phone's own data (settings, trips) kept in the cloud too, in the personal space only.
  static Future<void> _createV19Schema(Database db) async {
    await db.execute('''
      CREATE TABLE $kvTable (
        id TEXT PRIMARY KEY,
        value TEXT,
        $_sync,
        dirty INTEGER NOT NULL DEFAULT 1)''');
  }

  /// Debts kept for someone (أمانة): kind = 'trust'.
  static Future<void> _createV18Schema(Database db) async {
    await db.execute('ALTER TABLE debts ADD COLUMN kind TEXT');
  }

  static Future<void> _createV17Schema(Database db) async {
    await db.execute('ALTER TABLE transactions ADD COLUMN for_month TEXT');
  }

  /// History of edited and deleted transactions on this phone (not synced).
  static Future<void> _createV16Schema(Database db) async {
    await db.execute('''
      CREATE TABLE txn_log (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        txn_id TEXT NOT NULL,
        action TEXT NOT NULL,
        at TEXT NOT NULL,
        before TEXT,
        after TEXT)''');
  }

  /// Default cash account and categories for a new space.
  static Future<void> seedSpace(DatabaseExecutor db, String spaceId) async {
    final now = nowIso();
    Map<String, Object?> stamp(Map<String, Object?> m) => {
      ...m,
      'space_id': spaceId,
      'created_at': now,
      'updated_at': now,
    };

    await db.insert(
      'accounts',
      stamp(
        Account(id: newId(), name: 'النقدي', type: AccountType.cash, openingBalance: 0, color: appColors[0]).toMap(),
      ),
    );

    const income = [
      ['الراتب', 'salary'],
      ['عمل حر', 'freelance'],
      ['أرباح', 'profit'],
      ['هدية', 'gift'],
      ['دخل آخر', 'other_in'],
    ];
    const expense = [
      ['مطاعم', 'food'],
      ['بقالة', 'grocery'],
      ['مواصلات', 'transport'],
      ['وقود', 'fuel'],
      ['سكن', 'home'],
      ['فواتير', 'bills'],
      ['اتصالات', 'phone'],
      ['صحة', 'health'],
      ['تعليم', 'education'],
      ['ملابس', 'clothes'],
      ['العائلة', 'family'],
      ['ترفيه', 'fun'],
      ['سفر', 'travel'],
      ['صدقات', 'charity'],
      ['اشتراكات', 'subscription'],
      ['مصروف آخر', 'other_out'],
    ];
    var i = 0;
    for (final c in income) {
      await db.insert(
        'categories',
        stamp(
          Category(
            id: newId(),
            name: c[0],
            kind: TxnKind.income,
            icon: c[1],
            color: appColors[i++ % appColors.length],
          ).toMap(),
        ),
      );
    }
    for (final c in expense) {
      await db.insert(
        'categories',
        stamp(
          Category(
            id: newId(),
            name: c[0],
            kind: TxnKind.expense,
            icon: c[1],
            color: appColors[i++ % appColors.length],
          ).toMap(),
        ),
      );
    }
  }

  // ---------- generic helpers ----------
  /// New rows go into [spaceId]; existing rows keep their space.
  Future<void> _upsert(String table, Map<String, Object?> row, String spaceId) async {
    final now = nowIso();
    var updated = await db.update(
      table,
      {...row, 'updated_at': now, 'dirty': 1},
      where: 'id = ? AND deleted = 0',
      whereArgs: [row['id']],
    );
    // Saved again after being deleted (an item bought again with the same id): alive and new.
    if (updated == 0) {
      updated = await db.update(
        table,
        {...row, 'deleted': 0, 'created_at': row['created_at'] ?? now, 'updated_at': now, 'dirty': 1},
        where: 'id = ?',
        whereArgs: [row['id']],
      );
    }
    if (updated == 0) {
      await db.insert(table, {
        ...row,
        'space_id': spaceId,
        'created_at': row['created_at'] ?? now,
        'updated_at': now,
        'dirty': 1,
      });
    }
  }

  Future<void> _softDelete(String table, String id) =>
      db.update(table, {'deleted': 1, 'updated_at': nowIso(), 'dirty': 1}, where: 'id = ?', whereArgs: [id]);

  /// Undoes [_softDelete].
  Future<void> restoreRow(String table, String id) => db.update(
    table,
    {'deleted': 0, 'updated_at': nowIso(), 'dirty': 1},
    where: 'id = ? AND deleted = 1',
    whereArgs: [id],
  );

  // ---------- spaces & meta ----------
  Future<String?> getMeta(String key) async {
    final r = await db.query('meta', where: 'key = ?', whereArgs: [key]);
    return r.isEmpty ? null : r.first['value'] as String?;
  }

  /// Settings and trips go up to the cloud too (see [syncKv]).
  Future<void> setMeta(String key, String? value) async {
    final space = kvSpace;
    final mirrored = space != null && (key == 'prefs' || key == 'mishwar' || _kvOwn(key));
    final old = mirrored && key == 'prefs' ? await getMeta(key) : null;
    await _setMetaHere(key, value);
    if (mirrored) await _mirror(space, key, old, value);
  }

  Future<void> _setMetaHere(String key, String? value) => value == null
      ? db.delete('meta', where: 'key = ?', whereArgs: [key])
      : db.insert('meta', {'key': key, 'value': value}, conflictAlgorithm: ConflictAlgorithm.replace);

  // ---------- the phone's own data in the cloud ----------

  /// Settings (prefs, one row each) and trips (one row), in the personal space
  /// only, so the family never sees them. Bank statements and messages never
  /// go: they stay on the phone. Nor does the maps key (a secret).
  static const kvTable = 'device_kv';

  /// The personal space this phone's own data goes up to; null until the
  /// first sync brought what the cloud already had.
  String? kvSpace;

  static bool _cloudPref(String k) => !k.startsWith('stmt_');

  static Map<String, String> _prefsOf(String? raw) {
    if (raw == null) return {};
    try {
      return {for (final e in (jsonDecode(raw) as Map).entries) '${e.key}': '${e.value}'};
    } catch (_) {
      return {};
    }
  }

  /// Trips as they go up: without the maps key.
  static String? _tripsForCloud(String? raw) {
    if (raw == null) return null;
    try {
      return jsonEncode(Map<String, dynamic>.from(jsonDecode(raw) as Map)..remove('maps_key'));
    } catch (_) {
      return null;
    }
  }

  static String _kvId(String space, String key) => '$space|$key';

  Future<void> _putKv(String space, String key, String? value) async {
    final id = _kvId(space, key);
    if (value == null) {
      await _softDelete(kvTable, id);
    } else {
      final cur = await db.query(kvTable, where: 'id = ? AND deleted = 0', whereArgs: [id]);
      if (cur.isNotEmpty && cur.first['value'] == value) return;
      await _upsert(kvTable, {'id': id, 'value': value}, space);
    }
  }

  Future<void> _mirror(String space, String key, String? old, String? value) async {
    if (_kvOwn(key)) return _putKv(space, key, value);
    if (key == 'mishwar') {
      final v = _tripsForCloud(value);
      if (value == null || v != null) await _putKv(space, 'mishwar', v);
      return;
    }
    final a = _prefsOf(old), b = _prefsOf(value);
    for (final k in {...a.keys, ...b.keys}) {
      if (_cloudPref(k) && a[k] != b[k]) await _putKv(space, 'pref:$k', b[k]);
    }
  }

  /// Brings the settings and trips here in line with the cloud copy (after a
  /// pull). The first time on this phone, what the cloud has wins and what
  /// only this phone has goes up. Returns whether anything here changed.
  Future<bool> syncKv(String space) async {
    final first = kvSpace != space;
    final rows = await db.query(kvTable, where: 'space_id = ?', whereArgs: [space]);
    final cloud = <String, String?>{
      for (final r in rows)
        (r['id'] as String).substring(space.length + 1): r['deleted'] == 1 ? null : r['value'] as String?,
    };
    var changed = false;

    final localPrefs = _prefsOf(await getMeta('prefs'));
    final prefs = Map.of(localPrefs);
    cloud.forEach((k, v) {
      if (!k.startsWith('pref:')) return;
      final key = k.substring(5);
      if (v == null) {
        prefs.remove(key);
      } else {
        prefs[key] = v;
      }
    });
    if (first) {
      for (final e in localPrefs.entries) {
        if (_cloudPref(e.key) && !cloud.containsKey('pref:${e.key}')) await _putKv(space, 'pref:${e.key}', e.value);
      }
    }
    if (!mapEquals(prefs, localPrefs)) {
      await _setMetaHere('prefs', jsonEncode(prefs));
      changed = true;
    }

    final localTrips = await getMeta('mishwar');
    final cloudTrips = cloud['mishwar'];
    if (cloudTrips != null && cloudTrips != _tripsForCloud(localTrips)) {
      final m = Map<String, dynamic>.from(jsonDecode(cloudTrips) as Map);
      final key = localTrips == null ? null : (jsonDecode(localTrips) as Map)['maps_key'];
      if (key != null) m['maps_key'] = key;
      await _setMetaHere('mishwar', jsonEncode(m));
      changed = true;
      onTripsFromCloud?.call();
    } else if (first && cloudTrips == null && localTrips != null && !cloud.containsKey('mishwar')) {
      await _putKv(space, 'mishwar', _tripsForCloud(localTrips));
    }

    // Specs guides: one row a product, the cloud's copy wins.
    final fix = await getMeta('tr_fix');
    final localSpecs = {...await specRows(), 'tr_fix': ?fix};
    for (final e in cloud.entries) {
      if (!_kvOwn(e.key) || localSpecs[e.key] == e.value) continue;
      if (e.value == null && !localSpecs.containsKey(e.key)) continue;
      await _setMetaHere(e.key, e.value);
      changed = true;
    }
    if (first) {
      for (final e in localSpecs.entries) {
        if (!cloud.containsKey(e.key)) await _putKv(space, e.key, e.value);
      }
    }

    if (first) {
      await _setMetaHere('kv_ready', space);
      kvSpace = space;
    }
    return changed;
  }

  /// Meta keys that go up as they are, one row each: specs guides and
  /// translations corrected by hand.
  static bool _kvOwn(String key) => key.startsWith('spec:') || key == 'tr_fix';

  /// The specs guides kept here: meta key (`spec:<id>`) → JSON.
  Future<Map<String, String>> specRows() async {
    final rows = await db.query('meta', where: "key LIKE 'spec:%'");
    return {for (final r in rows) r['key'] as String: (r['value'] as String?) ?? ''};
  }

  /// Called when trips came from the cloud, so the trips screen reads them again.
  static void Function()? onTripsFromCloud;

  Future<List<Space>> spaces() async =>
      (await db.query('spaces', orderBy: 'kind DESC, rowid')).map(Space.fromMap).toList(); // server order: oldest first

  Future<void> replaceSpaces(List<Space> list) => db.transaction((tx) async {
    await tx.delete('spaces');
    for (final sp in list) {
      await tx.insert('spaces', sp.toMap());
    }
  });

  Future<void> addSpace(Space sp) => db.insert('spaces', sp.toMap(), conflictAlgorithm: ConflictAlgorithm.replace);

  Future<void> seedNewSpace(String spaceId) => seedSpace(db, spaceId);

  /// Moves rows made before signing in to the real personal space id.
  Future<void> reassignSpace(String from, String to) => db.transaction((tx) async {
    for (final t in syncedTables) {
      await tx.update(t, {'space_id': to, 'dirty': 1}, where: 'space_id = ?', whereArgs: [from]);
    }
  });

  /// Removes a space's rows from this phone only (after leaving it).
  Future<void> dropSpaceLocally(String spaceId) => db.transaction((tx) async {
    for (final t in syncedTables.reversed) {
      await tx.delete(t, where: 'space_id = ?', whereArgs: [spaceId]);
    }
    await tx.delete('spaces', where: 'id = ?', whereArgs: [spaceId]);
  });

  Future<bool> hasUserData() async {
    for (final t in ['transactions', 'debts']) {
      if ((await db.query(t, limit: 1)).isNotEmpty) return true;
    }
    return false;
  }

  Future<int> dirtyCount() async {
    var n = 0;
    for (final t in syncedTables) {
      n += Sqflite.firstIntValue(await db.rawQuery('SELECT COUNT(*) FROM $t WHERE dirty = 1')) ?? 0;
    }
    return n;
  }

  /// Back to a fresh install (used on sign-out; the data is safe in the cloud).
  Future<void> resetAll() => db.transaction((tx) async {
    for (final t in syncedTables.reversed) {
      await tx.delete(t);
    }
    await tx.delete('meta');
    kvSpace = null;
    await tx.delete('txn_log');
    await tx.delete('spaces');
    await tx.insert('spaces', {'id': personalSpace, 'name': 'شخصي', 'kind': 'personal'});
    await seedSpace(tx, personalSpace);
  });

  /// Removes the starter rows of a fresh install (before pulling an existing account).
  Future<void> clearSpace(String spaceId) => db.transaction((tx) async {
    for (final t in syncedTables.reversed) {
      await tx.delete(t, where: 'space_id = ?', whereArgs: [spaceId]);
    }
  });

  // ---------- sync plumbing ----------
  Future<List<Map<String, Object?>>> dirtyRows(String table) => db.query(table, where: 'dirty = 1');

  /// Clears the flag only if the row was not edited again while uploading.
  Future<void> markClean(String table, String id, String updatedAt) =>
      db.update(table, {'dirty': 0}, where: 'id = ? AND updated_at = ?', whereArgs: [id, updatedAt]);

  /// Applies a row from the cloud unless this phone holds a newer unsent edit.
  Future<bool> applyRemote(String table, Map<String, Object?> row) async {
    final local = await db.query(table, where: 'id = ?', whereArgs: [row['id']]);
    if (local.isEmpty) {
      await db.insert(table, {...row, 'dirty': 0}, conflictAlgorithm: ConflictAlgorithm.replace);
      return true;
    }
    final l = local.first;
    if (l['dirty'] == 1 && (l['updated_at'] as String).compareTo(row['updated_at'] as String) > 0) return false;
    // A server without a newer column (receipt, for_month) sends rows without
    // it: the value here is kept, and stays waiting to be sent once it has it.
    final waiting = l['dirty'] == 1 && l.keys.any((k) => k != 'dirty' && !row.containsKey(k) && l[k] != null);
    final merged = {...l, ...row, 'dirty': waiting ? 1 : 0};
    if (mapEquals(l, merged)) return false;
    await db.insert(table, merged, conflictAlgorithm: ConflictAlgorithm.replace);
    return true;
  }

  // ---------- accounts ----------
  Future<List<Account>> accounts() async =>
      (await db.query('accounts', where: 'deleted = 0', orderBy: 'created_at')).map(Account.fromMap).toList();
  Future<void> saveAccount(Account a, String spaceId) => _upsert('accounts', a.toMap(), spaceId);
  Future<bool> accountInUse(String id) async => (await db.query(
    'transactions',
    where: 'deleted = 0 AND (account_id = ? OR to_account_id = ?)',
    whereArgs: [id, id],
    limit: 1,
  )).isNotEmpty;
  Future<void> deleteAccount(String id) => _softDelete('accounts', id);

  // ---------- categories ----------
  Future<List<Category>> categories() async =>
      (await db.query('categories', where: 'deleted = 0', orderBy: 'pos, created_at')).map(Category.fromMap).toList();
  Future<void> saveCategory(Category c, String spaceId) => _upsert('categories', c.toMap(), spaceId);
  Future<void> deleteCategory(String id) => _softDelete('categories', id);

  // ---------- transactions ----------
  Future<List<Txn>> transactions() async => (await db.query(
    'transactions',
    where: 'deleted = 0',
    orderBy: 'date DESC, created_at DESC',
  )).map(Txn.fromMap).toList();
  Future<void> saveTxn(Txn t, String spaceId) async {
    final old = await _liveTxnRow(t.id);
    final row = t.toMap();
    if (old != null && _txnFields.any((k) => '${old[k] ?? ''}' != '${row[k] ?? ''}')) {
      await _logTxn(t.id, 'edit', old, row);
    }
    await _upsert('transactions', row, spaceId);
  }

  Future<void> deleteTxn(String id) async {
    final old = await _liveTxnRow(id);
    if (old != null) await _logTxn(id, 'delete', old, null);
    await _softDelete('transactions', id);
  }

  /// Undoes a deletion. Nothing happens when the row is not deleted.
  Future<void> restoreTxn(String id) => db.update(
    'transactions',
    {'deleted': 0, 'updated_at': nowIso(), 'dirty': 1},
    where: 'id = ? AND deleted = 1',
    whereArgs: [id],
  );

  static const _txnFields = [
    'kind',
    'amount',
    'account_id',
    'to_account_id',
    'category_id',
    'date',
    'note',
    'debt_id',
    'for_month',
  ];

  Future<Map<String, Object?>?> _liveTxnRow(String id) async {
    final r = await db.query('transactions', where: 'id = ? AND deleted = 0', whereArgs: [id]);
    return r.isEmpty ? null : r.first;
  }

  Future<void> _logTxn(
    String id,
    String action,
    Map<String, Object?> before,
    Map<String, Object?>? after, {
    DatabaseExecutor? executor,
  }) => (executor ?? db).insert('txn_log', {
    'txn_id': id,
    'action': action,
    'at': DateTime.now().toUtc().toIso8601String(),
    'before': jsonEncode(before),
    'after': after == null ? null : jsonEncode(after),
  });

  /// Edits and deletions, newest first. Deletions made before the log existed
  /// (or that arrived from another phone) come from the deleted rows.
  Future<List<TxnChange>> txnChanges() async {
    final out = <TxnChange>[];
    for (final r in await db.query('txn_log', orderBy: 'id DESC')) {
      Txn? parse(Object? s) => s == null ? null : Txn.fromMap(jsonDecode(s as String) as Map<String, Object?>);
      out.add(
        TxnChange(
          txnId: r['txn_id'] as String,
          deleted: r['action'] == 'delete',
          at: DateTime.parse(r['at'] as String).toLocal(),
          before: parse(r['before'])!,
          after: parse(r['after']),
        ),
      );
    }
    final logged = {for (final c in out.where((c) => c.deleted)) c.txnId};
    for (final r in await db.query('transactions', where: 'deleted = 1')) {
      if (logged.contains(r['id'])) continue;
      out.add(
        TxnChange(
          txnId: r['id'] as String,
          deleted: true,
          at: DateTime.parse(r['updated_at'] as String).toLocal(),
          before: Txn.fromMap(r),
        ),
      );
    }
    out.sort((a, b) => b.at.compareTo(a.at));
    return out;
  }

  // ---------- debts ----------
  Future<List<Debt>> debts() async => (await db.query(
    'debts',
    where: 'deleted = 0',
    orderBy: 'start_date DESC, created_at DESC',
  )).map(Debt.fromMap).toList();

  Future<List<Installment>> installments() async =>
      (await db.query('installments', where: 'deleted = 0', orderBy: 'debt_id, seq')).map(Installment.fromMap).toList();

  /// Saves the debt and replaces its installment schedule in one transaction.
  /// Updates the debt row only, leaving its schedule untouched.
  Future<void> saveDebtRow(Debt d, String spaceId) => _upsert('debts', d.toMap(), spaceId);

  Future<void> saveDebt(Debt d, List<Installment> schedule, String spaceId, {bool clearPlan = false}) async {
    await _upsert('debts', {...d.toMap(), if (clearPlan) 'plan': null}, spaceId);
    final now = nowIso();
    await db.update(
      'installments',
      {'deleted': 1, 'updated_at': now, 'dirty': 1},
      where: 'debt_id = ? AND deleted = 0',
      whereArgs: [d.id],
    );
    for (final i in schedule) {
      await _upsert('installments', i.toMap(), spaceId);
    }
  }

  /// Deletes the debt, its schedule and every transaction linked to it.
  Future<void> deleteDebt(String id) => db.transaction((tx) async {
    final gone = {'deleted': 1, 'updated_at': nowIso(), 'dirty': 1};
    final linked = await tx.query(
      'transactions',
      where: "deleted = 0 AND (debt_id = ? OR id IN (SELECT 'fee-' || id FROM transactions WHERE debt_id = ?))",
      whereArgs: [id, id],
    );
    for (final row in linked) {
      final txnId = row['id'] as String;
      await _logTxn(txnId, 'delete', row, null, executor: tx);
      await tx.update('transactions', gone, where: 'id = ?', whereArgs: [txnId]);
    }
    await tx.update('installments', gone, where: 'debt_id = ?', whereArgs: [id]);
    await tx.update('debts', gone, where: 'id = ?', whereArgs: [id]);
  });

  // ---------- budgets / recurring / goals ----------
  Future<List<Budget>> budgets() async =>
      (await db.query('budgets', where: 'deleted = 0', orderBy: 'created_at')).map(Budget.fromMap).toList();
  Future<void> saveBudget(Budget b, String spaceId) => _upsert('budgets', b.toMap(), spaceId);
  Future<void> deleteBudget(String id) => _softDelete('budgets', id);

  Future<List<Recurring>> recurring() async =>
      (await db.query('recurring', where: 'deleted = 0', orderBy: 'created_at')).map(Recurring.fromMap).toList();
  Future<void> saveRecurring(Recurring r, String spaceId) => _upsert('recurring', r.settled().toMap(), spaceId);
  Future<void> deleteRecurring(String id) => _softDelete('recurring', id);

  Future<List<Goal>> goals() async =>
      (await db.query('goals', where: 'deleted = 0', orderBy: 'created_at')).map(Goal.fromMap).toList();
  Future<void> saveGoal(Goal g, String spaceId) => _upsert('goals', g.toMap(), spaceId);
  Future<void> deleteGoal(String id) => _softDelete('goals', id);

  // ---------- purchases ----------
  Future<List<Map<String, Object?>>> _live(String table, String order) =>
      db.query(table, where: 'deleted = 0', orderBy: order);
  Future<List<ShopItem>> shopItems() async => (await _live(
    'shop_items',
    'section_pos, section, sub_pos, subsection, pos, name',
  )).map(ShopItem.fromMap).toList();
  Future<List<ShopBrand>> shopBrands() async =>
      (await _live('shop_brands', 'created_at')).map(ShopBrand.fromMap).toList();
  Future<List<WishItem>> wishlist() async =>
      (await _live('wishlist', 'cat_pos, category, pos, created_at')).map(WishItem.fromMap).toList();
  Future<List<CarPart>> carParts() async => (await _live('car_parts', 'pos, created_at')).map(CarPart.fromMap).toList();
  Future<List<ShopPurchase>> shopHistory() async =>
      (await _live('shop_history', 'date DESC, created_at DESC')).map(ShopPurchase.fromMap).toList();
  Future<List<CarLog>> carLogs() async =>
      (await _live('car_logs', 'date DESC, created_at DESC')).map(CarLog.fromMap).toList();

  /// Saves any purchases row (table name + its map).
  Future<void> saveRow(String table, Map<String, Object?> row, String spaceId) => _upsert(table, row, spaceId);
  Future<void> deleteRow(String table, String id) => _softDelete(table, id);

  /// Moves the shopping list (products and brands) of one space into another.
  Future<void> moveLists(String from, String to) => db.transaction((tx) async {
    final now = nowIso();
    for (final t in ['shop_items', 'shop_brands']) {
      await tx.update(t, {'space_id': to, 'updated_at': now, 'dirty': 1}, where: 'space_id = ?', whereArgs: [from]);
    }
  });

  /// Updates many existing rows in one transaction (used when reordering).
  Future<void> updateRows(String table, List<Map<String, Object?>> rows) => db.transaction((tx) async {
    final now = nowIso();
    for (final r in rows) {
      await tx.update(table, {...r, 'updated_at': now, 'dirty': 1}, where: 'id = ?', whereArgs: [r['id']]);
    }
  });

  /// Inserts many new rows in one transaction (used by the list import).
  Future<void> insertRows(String table, List<Map<String, Object?>> rows, String spaceId) => db.transaction((tx) async {
    final now = nowIso();
    for (final r in rows) {
      await tx.insert(table, {...r, 'space_id': spaceId, 'created_at': now, 'updated_at': now, 'dirty': 1});
    }
  });

  /// Inserts a generated transaction unless it already exists (ids are
  /// deterministic, so two family phones never create the same one twice).
  Future<bool> insertTxnIfMissing(Txn t, String spaceId) async {
    final exists = await db.query('transactions', columns: ['id'], where: 'id = ?', whereArgs: [t.id]);
    if (exists.isNotEmpty) return false;
    final now = nowIso();
    await db.insert('transactions', {
      ...t.toMap(),
      'space_id': spaceId,
      'created_at': now,
      'updated_at': now,
      'dirty': 1,
    });
    return true;
  }

  /// Full dump of this phone's data, for a backup file.
  Future<Map<String, Object?>> dumpAll() async {
    final trips = await getMeta('mishwar');
    return {
      for (final t in syncedTables)
        if (t != kvTable) t: await db.query(t),
      'spaces': await db.query('spaces'),
      // Trips (المشاوير) live on this phone only, but go into the backup.
      if (trips != null) 'mishwar': jsonDecode(trips),
      // The budget written by hand and the months wishlist items are planned
      // for (settings of this phone). Bank statements are never in a backup.
      'plan': await _planPrefs(),
    };
  }

  static bool _isPlanPref(String k) =>
      k.startsWith('plan_') ||
      k.startsWith('wish_at_') ||
      k.startsWith('wish_plan_') ||
      k.startsWith('wish_auto_') ||
      k.startsWith('bill_salary_') ||
      k == 'wish_order';

  Future<Map<String, String>> _planPrefs() async {
    final raw = await getMeta('prefs');
    if (raw == null) return {};
    try {
      return {
        for (final e in (jsonDecode(raw) as Map).entries)
          if (_isPlanPref('${e.key}')) '${e.key}': '${e.value}',
      };
    } catch (_) {
      return {};
    }
  }

  /// Restores a backup file: rows are merged (newer edit wins) and marked for upload.
  Future<int> restoreDump(Map<String, dynamic> dump) async {
    var n = 0;
    await db.transaction((tx) async {
      for (final t in syncedTables) {
        final rows = (dump[t] as List?) ?? const [];
        for (final r in rows.cast<Map<String, dynamic>>()) {
          final local = await tx.query(t, columns: ['updated_at'], where: 'id = ?', whereArgs: [r['id']]);
          if (local.isNotEmpty && (local.first['updated_at'] as String).compareTo(r['updated_at'] as String) >= 0) {
            continue;
          }
          await tx.insert(t, {...r, 'dirty': 1}, conflictAlgorithm: ConflictAlgorithm.replace);
          n++;
        }
      }
      for (final sp in ((dump['spaces'] as List?) ?? const []).cast<Map<String, dynamic>>()) {
        await tx.insert('spaces', sp, conflictAlgorithm: ConflictAlgorithm.ignore);
      }
    });
    // Trips come back only to a phone that has none (never mixed with newer ones).
    if (dump['mishwar'] is Map && await getMeta('mishwar') == null) {
      await setMeta('mishwar', jsonEncode(dump['mishwar']));
      n++;
    }
    // The budget plan: what this phone has set itself stays (older backups have none).
    if (dump['plan'] is Map) {
      Map<String, Object?> prefs = {};
      try {
        prefs = Map<String, Object?>.from(jsonDecode(await getMeta('prefs') ?? '{}') as Map);
      } catch (_) {}
      var added = 0;
      (dump['plan'] as Map).forEach((k, v) {
        if (_isPlanPref('$k') && !prefs.containsKey('$k')) {
          prefs['$k'] = '$v';
          added++;
        }
      });
      if (added > 0) {
        await setMeta('prefs', jsonEncode(prefs));
        n += added;
      }
    }
    return n;
  }

  Future<void> close() => db.close();
}
