import 'dart:io';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:vittix_wallet/core/database/app_database.dart';
import 'package:vittix_wallet/core/database/database_enums.dart';

/// Payload compaction migration (schema v25): the synced tables without an
/// `updatedAt` column gain one, and existing rows receive a non-null watermark
/// (the migration instant) so the first sync after the upgrade pushes them
/// exactly once.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late Directory tempDir;
  late String dbPath;

  /// Hand-builds a v24 wallet_members table (uuid present, updatedAt absent)
  /// plus the tables its foreign keys reference — through a raw sqlite3
  /// connection, so no drift onCreate touches the file.
  void createLegacyV24Database() {
    final db = sqlite3.open(dbPath);
    db.execute('PRAGMA foreign_keys = OFF');
    db.execute("""
      CREATE TABLE wallets (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        uuid TEXT NOT NULL,
        name TEXT NOT NULL,
        type TEXT NOT NULL DEFAULT 'personal',
        created_by_account_id INTEGER NULL,
        created_at INTEGER NOT NULL
      )""");
    db.execute("""
      CREATE TABLE accounts (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        wallet_id INTEGER NOT NULL,
        uuid TEXT NOT NULL,
        name TEXT NOT NULL,
        type TEXT NOT NULL,
        icon INTEGER NOT NULL,
        color TEXT NOT NULL,
        opening_balance INTEGER NOT NULL DEFAULT 0,
        is_default INTEGER NOT NULL DEFAULT 0,
        created_at INTEGER NOT NULL,
        updated_at INTEGER NOT NULL
      )""");
    db.execute("""
      CREATE TABLE users (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        display_name TEXT NOT NULL
      )""");
    db.execute("""
      CREATE TABLE wallet_members (
        id INTEGER PRIMARY KEY AUTOINCREMENT,
        uuid TEXT NOT NULL,
        wallet_id INTEGER NOT NULL,
        account_id INTEGER NOT NULL,
        user_id INTEGER NULL,
        role TEXT NOT NULL,
        joined_at INTEGER NOT NULL,
        is_active INTEGER NOT NULL DEFAULT 1
      )""");
    db.execute(
      "INSERT INTO wallets (uuid, name, created_at) "
      "VALUES ('W-legacy', 'Legacy', 0)",
    );
    db.execute(
      "INSERT INTO accounts (wallet_id, uuid, name, type, icon, color, "
      "created_at, updated_at) VALUES "
      "(1, 'A-legacy', 'Legacy account', 'bank', 0, '000000', 0, 0)",
    );
    db.execute(
      "INSERT INTO wallet_members (uuid, wallet_id, account_id, role, "
      "joined_at, is_active) VALUES ('M-legacy', 1, 1, 'owner', 0, 1)",
    );
    // Minimal stubs for the other tables migrateToV25 alters: only existence
    // is required, the migration adds the column itself.
    for (final table in const [
      'wallet_invitations',
      'wallet_activities',
      'wallet_notifications',
      'wallet_goal_contributions',
      'wallet_allowance_payments',
      'wallet_expense_splits',
      'wallet_settlements',
    ]) {
      db.execute('CREATE TABLE $table (id INTEGER PRIMARY KEY)');
    }
    // Present as v24 to the migration runner.
    db.execute('PRAGMA user_version = 24');
    db.dispose();
  }

  setUp(() {
    tempDir = Directory.systemTemp.createTempSync('vittix_v25');
    dbPath = '${tempDir.path}${Platform.pathSeparator}legacy.db';
    createLegacyV24Database();
  });

  tearDown(() {
    // The drift background isolate releases the file asynchronously.
    Future<void>.delayed(const Duration(milliseconds: 200)).then((_) {
      if (tempDir.existsSync()) tempDir.deleteSync(recursive: true);
    });
  });

  test(
    'migrating v24 → v25 adds updatedAt and backfills existing rows',
    () async {
      final db = AppDatabase.forTesting(NativeDatabase(File(dbPath)));
      addTearDown(db.close);

      // Opening runs the 24 → 25 upgrade.
      final member = await (db.select(
        db.walletMembers,
      )..where((m) => m.uuid.equals('M-legacy'))).getSingle();

      // The watermark was backfilled to a real timestamp, not epoch zero: the
      // row must be pushed by the next sync.
      expect(member.updatedAt != null, isTrue);
      expect(member.updatedAt!.isAfter(DateTime(2020)), isTrue);

      // The schema version advanced and new rows carry fresh watermarks.
      expect(db.schemaVersion, kCurrentSchemaVersion);
      final second = await db
          .into(db.walletMembers)
          .insert(
            WalletMembersCompanion.insert(
              walletId: 1,
              accountId: 1,
              role: WalletRole.member,
            ),
          );
      final secondRow = await (db.select(
        db.walletMembers,
      )..where((m) => m.id.equals(second))).getSingle();
      expect(secondRow.updatedAt != null, isTrue);
      expect(secondRow.updatedAt!.isAfter(DateTime(2020)), isTrue);
    },
  );

  test('a v25 database recreates with updatedAt defaults intact', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);

    final walletId = await db
        .into(db.wallets)
        .insert(const WalletsCompanion(name: Value('Fresh')));
    final member = await db
        .into(db.walletMembers)
        .insert(
          WalletMembersCompanion.insert(
            walletId: walletId,
            accountId: 1,
            role: WalletRole.owner,
          ),
        );
    final row = await (db.select(
      db.walletMembers,
    )..where((m) => m.id.equals(member))).getSingle();
    expect(row.updatedAt != null, isTrue);
    expect(row.updatedAt!.isAfter(DateTime(2020)), isTrue);
  });
}
