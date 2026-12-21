import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:vittix_wallet/core/database/app_database.dart'
    hide
        Transaction,
        Category,
        Account,
        TransactionType,
        AccountType,
        isNull,
        isNotNull;
import 'package:vittix_wallet/core/services/restore_validator.dart';

/// Tests for the Layer 2 + Layer 3 restore validation (M1.0 contract §9).
void main() {
  late Directory dir;
  late AppDatabase db;
  const validator = RestoreValidator();

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('vittix_restore_validator');
    db = AppDatabase.forTesting(
      NativeDatabase(File(p.join(dir.path, 'candidate.sqlite'))),
    );
    // createSchema inserts the default accounts (id 1) and categories (id 1).
  });

  tearDown(() async {
    await db.close();
    if (await dir.exists()) {
      await dir.delete(recursive: true);
    }
  });

  File candidateFile() => File(p.join(dir.path, 'candidate.sqlite'));

  Future<void> insertOwnerMember() async {
    await db
        .into(db.walletMembers)
        .insert(
          WalletMembersCompanion.insert(
            walletId: 1,
            accountId: 1,
            role: WalletRole.owner,
          ),
        );
  }

  Future<void> insertTransaction({int accountId = 1, int categoryId = 1}) {
    return db.customStatement(
      "INSERT INTO transactions (wallet_id, uuid, amount, date, type, "
      "category_id, account_id) VALUES "
      "(1, 'tx-uuid-1', 100, CAST(strftime('%s','2026-01-01') AS INTEGER), "
      "'expense', ?, ?)",
      [categoryId, accountId],
    );
  }

  test('accepts a healthy database', () async {
    await db
        .into(db.wallets)
        .insert(const WalletsCompanion(name: Value('Wallet A')));
    await insertOwnerMember();
    await insertTransaction();

    final result = await validator.validateCandidateDatabase(
      candidateFile(),
      currentSchemaVersion: db.schemaVersion,
    );
    expect(
      result.hardViolations,
      isEmpty,
      reason: result.hardViolations.join(),
    );
  });

  test('rejects a transaction referencing a missing account', () async {
    await db
        .into(db.wallets)
        .insert(const WalletsCompanion(name: Value('Wallet A')));
    await insertOwnerMember();
    // Fabricate the orphan with foreign keys disabled on this connection:
    // the validator under test re-checks references with FKs enforced.
    await db.customStatement('PRAGMA foreign_keys = OFF');
    await insertTransaction(accountId: 999);
    await db.customStatement('PRAGMA foreign_keys = ON');

    final result = await validator.validateCandidateDatabase(
      candidateFile(),
      currentSchemaVersion: db.schemaVersion,
    );
    expect(result.isValid, isFalse);
    expect(
      result.hardViolations.join(' '),
      contains('reference a missing account'),
    );
  });

  test('rejects a transaction referencing a missing category', () async {
    await db
        .into(db.wallets)
        .insert(const WalletsCompanion(name: Value('Wallet A')));
    await insertOwnerMember();
    await db.customStatement('PRAGMA foreign_keys = OFF');
    await insertTransaction(categoryId: 999);
    await db.customStatement('PRAGMA foreign_keys = ON');

    final result = await validator.validateCandidateDatabase(
      candidateFile(),
      currentSchemaVersion: db.schemaVersion,
    );
    expect(result.isValid, isFalse);
    expect(
      result.hardViolations.join(' '),
      contains('reference a missing categories'),
    );
  });

  test('rejects a transaction referencing a missing wallet', () async {
    await insertTransaction();
    await db.customStatement('DELETE FROM wallets WHERE id = 1');

    final result = await validator.validateCandidateDatabase(
      candidateFile(),
      currentSchemaVersion: db.schemaVersion,
    );
    expect(result.isValid, isFalse);
  });

  test('rejects a wallet without an active owner', () async {
    await db
        .into(db.wallets)
        .insert(const WalletsCompanion(name: Value('Ownerless')));
    // No wallet_members row is created for this wallet.

    final result = await validator.validateCandidateDatabase(
      candidateFile(),
      currentSchemaVersion: db.schemaVersion,
    );
    expect(result.isValid, isFalse);
    expect(result.hardViolations.join(' '), contains('no active owner'));
  });

  test('rejects non-integer money storage', () async {
    await db
        .into(db.wallets)
        .insert(const WalletsCompanion(name: Value('Wallet A')));
    await insertOwnerMember();
    await insertTransaction();
    // The v18 migration guarantees integer minor units; fabricate a REAL.
    await db.customStatement(
      'UPDATE transactions SET amount = 12.5 WHERE uuid = ?',
      ['tx-uuid-1'],
    );

    final result = await validator.validateCandidateDatabase(
      candidateFile(),
      currentSchemaVersion: db.schemaVersion,
    );
    expect(result.isValid, isFalse);
    expect(result.hardViolations.join(' '), contains('integer minor units'));
  });

  test('warns about an active loan without a positive EMI', () async {
    await db
        .into(db.wallets)
        .insert(const WalletsCompanion(name: Value('Wallet A')));
    await insertOwnerMember();
    await db.customStatement(
      'INSERT INTO loans (wallet_id, uuid, name, account_id, '
      'principal_amount, interest_rate, tenure_months, start_date, '
      'emi_amount, is_active, updated_at) VALUES '
      "(1, 'loan-uuid-1', 'Loan', 1, 100000, 0.0, 12, 0, 0, 1, 0)",
    );

    final result = await validator.validateCandidateDatabase(
      candidateFile(),
      currentSchemaVersion: db.schemaVersion,
    );
    expect(result.isValid, isTrue, reason: 'a zero EMI is a soft warning');
    expect(
      result.warnings.any((w) => w.contains('active loan')),
      isTrue,
      reason: result.warnings.join('; '),
    );
  });

  // The newer-schema-version rejection moved to the restore pipeline's basic
  // validation step (restore_coordinator_test.dart) during M1.3; the
  // validator now focuses on foreign-key and financial invariants.

  test('rejects a corrupted candidate', () async {
    await db
        .into(db.wallets)
        .insert(const WalletsCompanion(name: Value('Wallet A')));
    await db.close();
    // Corrupt bytes in the middle of the file, past the SQLite header.
    final bytes = await candidateFile().readAsBytes();
    bytes[bytes.length ~/ 2] ^= 0xFF;
    await candidateFile().writeAsBytes(bytes);

    final result = await validator.validateCandidateDatabase(
      candidateFile(),
      currentSchemaVersion: db.schemaVersion,
    );
    expect(result.isValid, isFalse);
  });
}
