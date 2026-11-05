import 'package:path/path.dart' as p;
import 'package:sqflite/sqflite.dart';

import '../util/format.dart';
import 'models.dart';

/// Every table carries space_id / updated_at / deleted so the cloud sync
/// (personal + family spaces) can be added later without migrating data.
const personalSpace = 'personal';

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
        version: 2,
        onConfigure: (db) => db.execute('PRAGMA foreign_keys = ON'),
        onCreate: (db, _) async {
          await _createSchema(db);
          await _createDebtSchema(db);
          await _seed(db);
        },
        onUpgrade: (db, from, to) async {
          if (from < 2) await _createDebtSchema(db);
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

  static Future<void> _seed(Database db) async {
    final now = nowIso();
    Map<String, Object?> stamp(Map<String, Object?> m) => {...m, 'created_at': now, 'updated_at': now};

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
  Future<void> _upsert(String table, Map<String, Object?> row) async {
    final now = nowIso();
    final updated = await db.update(table, {...row, 'updated_at': now}, where: 'id = ?', whereArgs: [row['id']]);
    if (updated == 0) {
      await db.insert(table, {...row, 'created_at': now, 'updated_at': now});
    }
  }

  Future<void> _softDelete(String table, String id) =>
      db.update(table, {'deleted': 1, 'updated_at': nowIso()}, where: 'id = ?', whereArgs: [id]);

  // ---------- accounts ----------
  Future<List<Account>> accounts() async =>
      (await db.query('accounts', where: 'deleted = 0', orderBy: 'created_at')).map(Account.fromMap).toList();
  Future<void> saveAccount(Account a) => _upsert('accounts', a.toMap());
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
  Future<void> saveCategory(Category c) => _upsert('categories', c.toMap());
  Future<void> deleteCategory(String id) => _softDelete('categories', id);

  // ---------- transactions ----------
  Future<List<Txn>> transactions() async => (await db.query(
    'transactions',
    where: 'deleted = 0',
    orderBy: 'date DESC, created_at DESC',
  )).map(Txn.fromMap).toList();
  Future<void> saveTxn(Txn t) => _upsert('transactions', t.toMap());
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
  Future<void> saveDebt(Debt d, List<Installment> schedule) async {
    await _upsert('debts', d.toMap());
    final now = nowIso();
    await db.update(
      'installments',
      {'deleted': 1, 'updated_at': now},
      where: 'debt_id = ? AND deleted = 0',
      whereArgs: [d.id],
    );
    for (final i in schedule) {
      await _upsert('installments', i.toMap());
    }
  }

  /// Deletes the debt, its schedule and every transaction linked to it.
  Future<void> deleteDebt(String id) async {
    final now = nowIso();
    await db.update('transactions', {'deleted': 1, 'updated_at': now}, where: 'debt_id = ?', whereArgs: [id]);
    await db.update('installments', {'deleted': 1, 'updated_at': now}, where: 'debt_id = ?', whereArgs: [id]);
    await _softDelete('debts', id);
  }

  Future<void> close() => db.close();
}
