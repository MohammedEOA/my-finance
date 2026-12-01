import 'dart:io';

import 'package:flutter_test/flutter_test.dart';
import 'package:my_finance/data/db.dart';
import 'package:my_finance/data/models.dart';
import 'package:my_finance/services/sync.dart';
import 'package:my_finance/state/app_state.dart';
import 'package:my_finance/util/format.dart';
import 'package:sqflite_common_ffi/sqflite_ffi.dart';
import 'package:supabase_flutter/supabase_flutter.dart' show PostgrestException;

void main() {
  sqfliteFfiInit();

  test('settings and trips go up to the personal space and come back on a new phone, without the maps key', () async {
    Future<AppDatabase> phone() => AppDatabase.open(
      factory: databaseFactoryFfi,
      path: '${Directory.systemTemp.createTempSync('kv').path}/p.db',
    );
    const space = 'p-me';
    // The old phone: data from before, the first sync finds the cloud empty.
    final a = await phone();
    await a.setMeta('prefs', '{"plan_c:x":"5000","close_acc":"2026-10","stmt_acc":"[1]"}');
    await a.setMeta('mishwar', '{"trips":[{"id":"t1"}],"maps_key":"SECRET"}');
    expect(await a.dirtyRows(AppDatabase.kvTable), isEmpty, reason: 'nothing goes before the first sync');
    expect(await a.syncKv(space), isFalse);
    final up = {for (final r in await a.dirtyRows(AppDatabase.kvTable)) r['id']: r['value']};
    expect(up.keys, containsAll(['$space|pref:plan_c:x', '$space|pref:close_acc', '$space|mishwar']));
    expect(up.keys.any((k) => '$k'.contains('stmt_')), isFalse, reason: 'bank statements stay on the phone');
    expect('${up['$space|mishwar']}', isNot(contains('SECRET')));
    // A change afterwards goes up at once.
    await a.setMeta('prefs', '{"plan_c:x":"7000","close_acc":"2026-10","stmt_acc":"[1]"}');
    final again = {for (final r in await a.dirtyRows(AppDatabase.kvTable)) r['id']: r['value']};
    expect(again['$space|pref:plan_c:x'], '7000');

    // The new phone: its own defaults, then the cloud rows arrive by the pull.
    final b = await phone();
    await b.setMeta('prefs', '{"theme":"dark"}');
    for (final r in await a.dirtyRows(AppDatabase.kvTable)) {
      await b.applyRemote(AppDatabase.kvTable, Map.of(r)..remove('dirty'));
    }
    expect(await b.syncKv(space), isTrue);
    final prefs = await b.getMeta('prefs');
    expect(prefs, contains('"plan_c:x":"7000"'));
    expect(prefs, contains('"close_acc":"2026-10"'));
    expect(prefs, contains('"theme":"dark"'));
    expect(await b.getMeta('mishwar'), contains('t1'));
    expect(await b.getMeta('mishwar'), isNot(contains('SECRET')));
    expect(b.kvSpace, space);
  });

  test('upgrading a version-2 database keeps data and marks it for upload', () async {
    final path = '${Directory.systemTemp.createTempSync('mf').path}/v2.db';
    final f = databaseFactoryFfi;
    final old = await f.openDatabase(
      path,
      options: OpenDatabaseOptions(
        version: 2,
        onCreate: (db, _) async {
          const sync =
              "space_id TEXT NOT NULL DEFAULT 'personal', created_at TEXT NOT NULL, updated_at TEXT NOT NULL, deleted INTEGER NOT NULL DEFAULT 0";
          await db.execute(
            'CREATE TABLE accounts (id TEXT PRIMARY KEY, name TEXT NOT NULL, type TEXT NOT NULL, opening_balance INTEGER NOT NULL DEFAULT 0, color INTEGER NOT NULL, archived INTEGER NOT NULL DEFAULT 0, $sync)',
          );
          await db.execute(
            'CREATE TABLE categories (id TEXT PRIMARY KEY, name TEXT NOT NULL, kind TEXT NOT NULL, icon TEXT NOT NULL, color INTEGER NOT NULL, $sync)',
          );
          await db.execute(
            "CREATE TABLE transactions (id TEXT PRIMARY KEY, kind TEXT NOT NULL, amount INTEGER NOT NULL, account_id TEXT NOT NULL, to_account_id TEXT, category_id TEXT, date TEXT NOT NULL, note TEXT NOT NULL DEFAULT '', debt_id TEXT, $sync)",
          );
          await db.execute(
            "CREATE TABLE debts (id TEXT PRIMARY KEY, direction TEXT NOT NULL, person TEXT NOT NULL, amount INTEGER NOT NULL, mode TEXT NOT NULL, start_date TEXT NOT NULL, due_date TEXT, note TEXT NOT NULL DEFAULT '', $sync)",
          );
          await db.execute(
            'CREATE TABLE installments (id TEXT PRIMARY KEY, debt_id TEXT NOT NULL, seq INTEGER NOT NULL, due_date TEXT NOT NULL, amount INTEGER NOT NULL, $sync)',
          );
          await db.insert('accounts', {
            'id': 'a',
            'name': 'نقدي',
            'type': 'cash',
            'color': 1,
            'created_at': 'x',
            'updated_at': 'x',
          });
          await db.insert('transactions', {
            'id': 't',
            'kind': 'expense',
            'amount': 500,
            'account_id': 'a',
            'date': '2026-01-01',
            'created_at': 'x',
            'updated_at': 'x',
          });
        },
      ),
    );
    await old.close();
    final db = await AppDatabase.open(factory: f, path: path);
    final s = AppState(db);
    await s.load();
    expect(s.accounts.single.name, 'نقدي');
    expect(s.balanceOf('a'), -500);
    expect(s.spaces.single.id, personalSpace);
    expect(await db.dirtyCount(), 2);
    await db.close();
  });

  group('sync plumbing', () {
    late AppDatabase db;
    late AppState s;
    setUp(() async {
      await databaseFactoryFfi.deleteDatabase(inMemoryDatabasePath);
      db = await AppDatabase.open(factory: databaseFactoryFfi, path: inMemoryDatabasePath);
      s = AppState(db);
      await s.load();
    });

    test('edits are dirty until marked clean; re-edits stay dirty', () async {
      final cash = s.accounts.first;
      final exp = s.categoriesOf(TxnKind.expense).first.id;
      final t = Txn(
        id: newId(),
        kind: TxnKind.expense,
        amount: 100,
        accountId: cash.id,
        categoryId: exp,
        date: DateTime.now(),
      );
      await s.saveTxn(t);
      final row = (await db.dirtyRows('transactions')).single;
      expect(row['space_id'], personalSpace);
      await Future<void>.delayed(const Duration(milliseconds: 5));
      await s.saveTxn(
        Txn(id: t.id, kind: TxnKind.expense, amount: 200, accountId: cash.id, categoryId: exp, date: DateTime.now()),
      );
      await db.markClean('transactions', t.id, row['updated_at'] as String); // stale upload
      expect(await db.dirtyRows('transactions'), hasLength(1));
      final fresh = (await db.dirtyRows('transactions')).single;
      await db.markClean('transactions', t.id, fresh['updated_at'] as String);
      expect(await db.dirtyRows('transactions'), isEmpty);
    });

    test('remote rows apply, but never over a newer local edit', () async {
      final cash = s.accounts.first;
      final remote = {
        ...Account(id: cash.id, name: 'من السحابة', type: AccountType.cash, openingBalance: 0, color: 1).toMap(),
        'space_id': personalSpace,
        'created_at': '2000',
        'updated_at': '2000-01-01T00:00:00Z',
        'deleted': 0,
      };
      await db.applyRemote('accounts', remote); // local is dirty and newer
      await s.load();
      expect(s.accounts.first.name, cash.name);

      final newer = {...remote, 'updated_at': '2999-01-01T00:00:00Z'};
      expect(await db.applyRemote('accounts', newer), isTrue);
      expect(await db.applyRemote('accounts', newer), isFalse);
      await s.load();
      expect(s.accounts.first.name, 'من السحابة');
      expect((await db.dirtyRows('accounts')), isEmpty);
    });

    test('a server without a newer column: the value is kept here and stays waiting to be sent', () async {
      final cash = s.accounts.first;
      final inc = s.categoriesOf(TxnKind.income).first.id;
      await s.saveTxn(
        Txn(
          id: 'sal',
          kind: TxnKind.income,
          amount: 900000,
          accountId: cash.id,
          categoryId: inc,
          date: DateTime(2026, 11, 27),
          forMonth: '2026-12',
        ),
      );
      final local = (await db.dirtyRows('transactions')).firstWhere((r) => r['id'] == 'sal');
      expect(local['for_month'], '2026-12');
      // The old server sends the row back without the column.
      final remote = Map<String, Object?>.of(local)
        ..remove('dirty')
        ..remove('for_month')
        ..remove('receipt');
      await db.applyRemote('transactions', remote);
      final after = (await db.dirtyRows('transactions')).where((r) => r['id'] == 'sal').toList();
      expect(after, hasLength(1), reason: 'still waiting for the server');
      expect(after.single['for_month'], '2026-12');
    });

    test('signing in moves pre-login rows into the personal space; spaces filter data', () async {
      await db.reassignSpace(personalSpace, 'p-1');
      await db.replaceSpaces(const [
        Space(id: 'p-1', name: 'شخصي', kind: 'personal'),
        Space(id: 'f-1', name: 'العائلة', kind: 'family', inviteCode: 'ABC123', members: ['a', 'b']),
      ]);
      await db.seedNewSpace('f-1');
      await db.setMeta('current_space', 'p-1');
      await s.load();
      final personalCash = s.accounts.single.id;
      await s.switchSpace('f-1');
      expect(s.accounts.single.id, isNot(personalCash));
      expect(s.currentSpace.members, ['a', 'b']);
      final exp = s.categoriesOf(TxnKind.expense).first.id;
      await s.saveTxn(
        Txn(
          id: 'ft',
          kind: TxnKind.expense,
          amount: 900,
          accountId: s.accounts.single.id,
          categoryId: exp,
          date: DateTime.now(),
        ),
      );
      expect(s.txns.single.spaceId, 'f-1');
      await s.switchSpace('p-1');
      expect(s.txns, isEmpty);

      await db.dropSpaceLocally('f-1');
      await s.load();
      expect(s.spaces.map((x) => x.id), ['p-1']);
    });
  });

  test('a column missing on the server is the only one held back', () {
    PostgrestException e(String code, String msg) => PostgrestException(message: msg, code: code);
    expect(
      SyncService.missingColumn(
        e('PGRST204', "Could not find the 'for_month' column of 'transactions' in the schema cache"),
      ),
      'for_month',
    );
    expect(SyncService.missingColumn(e('PGRST204', 'something else')), isNull);
    expect(SyncService.missingColumn(e('42501', "the 'receipt' column")), isNull);
  });
}
