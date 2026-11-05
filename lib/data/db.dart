import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../util/format.dart';
import 'models.dart';

/// Every table carries space_id / updated_at / deleted so the cloud sync
/// (personal + family spaces) can be added later without migrating data.
const personalSpace = 'personal';

const syncedTables = ['accounts', 'categories', 'transactions', 'debts', 'installments'];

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
        version: 3,
        onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
        onCreate: (db, _) async {
          await _createSchema(db);
          await _createDebtSchema(db);
          await _createSyncSchema(db);
          await seedSpace(db, personalSpace);
        },
        onUpgrade: (db, from, to) async {
          if (from < 2) await _createDebtSchema(db);
          if (from < 3) await _createSyncSchema(db);
        },
      ),
    );
    return AppDatabase._(db);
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
  static Future<void> _createSyncSchema(Database db) async {
    for (final t in syncedTables) {
      await db.execute('ALTER TABLE $t ADD COLUMN dirty INTEGER NOT NULL DEFAULT 1');
    }
    await db.execute('CREATE TABLE meta (key TEXT PRIMARY KEY, value TEXT)');
    await db.execute(
      'CREATE TABLE spaces (id TEXT PRIMARY KEY, name TEXT NOT NULL, kind TEXT NOT NULL, '
      "invite_code TEXT, members TEXT NOT NULL DEFAULT '')",
    );
    await db.insert('spaces', {'id': personalSpace, 'name': 'شخصي', 'kind': 'personal'});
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
    final updated = await db.update(
      table,
      {...row, 'updated_at': now, 'dirty': 1},
      where: 'id = ?',
      whereArgs: [row['id']],
    );
    if (updated == 0) {
      await db.insert(table, {...row, 'space_id': spaceId, 'created_at': now, 'updated_at': now, 'dirty': 1});
    }
  }

  Future<void> _softDelete(String table, String id) =>
      db.update(table, {'deleted': 1, 'updated_at': nowIso(), 'dirty': 1}, where: 'id = ?', whereArgs: [id]);

  // ---------- spaces & meta ----------
  Future<String?> getMeta(String key) async {
    final r = await db.query('meta', where: 'key = ?', whereArgs: [key]);
    return r.isEmpty ? null : r.first['value'] as String?;
  }

  Future<void> setMeta(String key, String? value) => value == null
      ? db.delete('meta', where: 'key = ?', whereArgs: [key])
      : db.insert('meta', {'key': key, 'value': value}, conflictAlgorithm: ConflictAlgorithm.replace);

  Future<List<Space>> spaces() async =>
      (await db.query('spaces', orderBy: 'kind DESC, name')).map(Space.fromMap).toList();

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
  Future<void> applyRemote(String table, Map<String, Object?> row) async {
    final local = await db.query(table, columns: ['dirty', 'updated_at'], where: 'id = ?', whereArgs: [row['id']]);
    if (local.isNotEmpty &&
        local.first['dirty'] == 1 &&
        (local.first['updated_at'] as String).compareTo(row['updated_at'] as String) > 0) {
      return;
    }
    await db.insert(table, {...row, 'dirty': 0}, conflictAlgorithm: ConflictAlgorithm.replace);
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
      (await db.query('categories', where: 'deleted = 0', orderBy: 'created_at')).map(Category.fromMap).toList();
  Future<void> saveCategory(Category c, String spaceId) => _upsert('categories', c.toMap(), spaceId);
  Future<void> deleteCategory(String id) => _softDelete('categories', id);

  // ---------- transactions ----------
  Future<List<Txn>> transactions() async => (await db.query(
    'transactions',
    where: 'deleted = 0',
    orderBy: 'date DESC, created_at DESC',
  )).map(Txn.fromMap).toList();
  Future<void> saveTxn(Txn t, String spaceId) => _upsert('transactions', t.toMap(), spaceId);
  Future<void> deleteTxn(String id) => _softDelete('transactions', id);

  // ---------- debts ----------
  Future<List<Debt>> debts() async => (await db.query(
    'debts',
    where: 'deleted = 0',
    orderBy: 'start_date DESC, created_at DESC',
  )).map(Debt.fromMap).toList();

  Future<List<Installment>> installments() async =>
      (await db.query('installments', where: 'deleted = 0', orderBy: 'debt_id, seq')).map(Installment.fromMap).toList();

  /// Saves the debt and replaces its installment schedule in one transaction.
  Future<void> saveDebt(Debt d, List<Installment> schedule, String spaceId) async {
    await _upsert('debts', d.toMap(), spaceId);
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
  Future<void> deleteDebt(String id) async {
    final now = nowIso();
    final gone = {'deleted': 1, 'updated_at': now, 'dirty': 1};
    await db.update('transactions', gone, where: 'debt_id = ?', whereArgs: [id]);
    await db.update('installments', gone, where: 'debt_id = ?', whereArgs: [id]);
    await _softDelete('debts', id);
  }

  Future<void> close() => db.close();
}
