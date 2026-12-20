import 'dart:io';

import 'package:sqlite3/sqlite3.dart';
import 'package:vittix_wallet/core/database/app_database.dart';
import 'package:vittix_wallet/core/database/database_encryption.dart';

/// Result of the Layer 2 + Layer 3 validation of a candidate database
/// (M1.0 contract §9.2–9.3).
class DatabaseValidationResult {
  DatabaseValidationResult({
    required List<String> hardViolations,
    required List<String> warnings,
  }) : hardViolations = List.unmodifiable(hardViolations),
       warnings = List.unmodifiable(warnings);

  final List<String> hardViolations;
  final List<String> warnings;

  bool get isValid => hardViolations.isEmpty;
}

/// Layer 2 (database integrity) and Layer 3 (financial integrity) validation
/// of a candidate database file, per the M1.0 contract.
///
/// Layer 1 (container authentication) lives in `BackupContainerCodec`; basic
/// database acceptance (open proof, `integrity_check`, schema-version guard)
/// is reused from [BackupService.validate] so there is exactly one definition.
/// This component adds what those checks do not cover: foreign-key
/// consistency and the application-level financial invariants.
///
/// Foreign keys are enabled ONLY on the validation connection opened here; the
/// application's global foreign-key behavior is not changed.
class RestoreValidator {
  const RestoreValidator();

  Future<DatabaseValidationResult> validateCandidateDatabase(
    File candidate, {
    required int currentSchemaVersion,
    String? databaseKey,
  }) async {
    final hard = <String>[];
    final warnings = <String>[];

    // Layer 2 items (1)–(4) — open proof, `integrity_check` and the
    // schema-version guard — are owned by the restore pipeline's basic
    // validation step (see `RestoreCoordinator`), which runs before this
    // component. This validator focuses on what that step does not cover:
    // foreign-key consistency and the financial invariants.

    Database? db;
    try {
      final plaintext = DatabaseEncryption.isPlaintextFile(candidate);
      db = sqlite3.open(candidate.path, mode: OpenMode.readOnly);
      if (!plaintext) {
        if (databaseKey == null || databaseKey.isEmpty) {
          hard.add(
            'The candidate is encrypted but no database key was supplied.',
          );
          return DatabaseValidationResult(
            hardViolations: hard,
            warnings: warnings,
          );
        }
        db.execute(DatabaseEncryption.pragmaForKey(databaseKey));
      }

      // Layer 2 (…): foreign keys enforced on this validation connection only.
      db.execute('PRAGMA foreign_keys = ON');
      final fkRows = db.select('PRAGMA foreign_key_check');
      if (fkRows.isNotEmpty) {
        hard.add(
          'Foreign-key check failed: ${fkRows.length} violating row(s) '
          '(first table: ${fkRows.first.values.first}).',
        );
      }

      bool hasTable(String table) {
        final rows = db!.select(
          "SELECT 1 FROM sqlite_master WHERE type = 'table' AND name = ?",
          [table],
        );
        return rows.isNotEmpty;
      }

      // Layer 3 — hard violations (grounded in the actual schema).
      const referenceChecks = (
        transactionAccount: (
          child: 'transactions',
          column: 'account_id',
          parent: 'accounts',
        ),
        transactionCategory: (
          child: 'transactions',
          column: 'category_id',
          parent: 'categories',
        ),
        transactionWallet: (
          child: 'transactions',
          column: 'wallet_id',
          parent: 'wallets',
        ),
      );
      for (final check in [
        referenceChecks.transactionAccount,
        referenceChecks.transactionCategory,
        referenceChecks.transactionWallet,
      ]) {
        if (!hasTable(check.child) || !hasTable(check.parent)) {
          hard.add(
            'Required table missing in the candidate: '
            '${check.child} / ${check.parent}.',
          );
          continue;
        }
        final rows = db.select(
          'SELECT COUNT(*) AS c FROM "${check.child}" t '
          'LEFT JOIN "${check.parent}" r ON r.id = t."${check.column}" '
          'WHERE t."${check.column}" IS NULL OR r.id IS NULL',
        );
        final count = rows.first.values.first as int;
        if (count > 0) {
          hard.add(
            '$count transaction(s) reference a missing '
            '${check.parent} (column ${check.column}).',
          );
        }
      }

      if (hasTable('wallet_members')) {
        final rows = db.select(
          'SELECT COUNT(*) AS c FROM wallet_members m '
          'LEFT JOIN wallets w ON w.id = m.wallet_id '
          'LEFT JOIN accounts a ON a.id = m.account_id '
          'WHERE w.id IS NULL OR a.id IS NULL',
        );
        final count = rows.first.values.first as int;
        if (count > 0) {
          hard.add(
            '$count wallet member(s) reference a missing wallet or account.',
          );
        }

        // Last-owner invariant (WalletDao.countActiveOwners semantics:
        // role = 'owner' AND is_active).
        final orphanOwners = db.select(
          "SELECT COUNT(*) AS c FROM wallets w WHERE NOT EXISTS ("
          "SELECT 1 FROM wallet_members m WHERE m.wallet_id = w.id "
          "AND m.role = 'owner' AND m.is_active = 1)",
        );
        final ownerCount = orphanOwners.first.values.first as int;
        if (ownerCount > 0) {
          hard.add(
            '$ownerCount wallet(s) have no active owner '
            '(every wallet must have at least one owner).',
          );
        }
      }

      // Integer minor-unit invariant (schema v18).
      for (final entry in kMoneyColumns.entries) {
        if (!hasTable(entry.key)) continue;
        for (final column in entry.value) {
          final rows = db.select(
            'SELECT COUNT(*) AS c FROM "${entry.key}" '
            "WHERE \"$column\" IS NOT NULL AND typeof(\"$column\") <> 'integer'",
          );
          final count = rows.first.values.first as int;
          if (count > 0) {
            hard.add(
              '$count row(s) in "${entry.key}.$column" store money as '
              'something other than integer minor units.',
            );
          }
        }
      }

      // Layer 3 — warnings (soft inconsistencies).
      if (hasTable('loans')) {
        final rows = db.select(
          'SELECT COUNT(*) AS c FROM loans '
          'WHERE is_active = 1 AND (emi_amount IS NULL OR emi_amount <= 0)',
        );
        final count = rows.first.values.first as int;
        if (count > 0) {
          warnings.add('$count active loan(s) have no positive EMI amount.');
        }
      }

      if (hasTable('deleted_records')) {
        // The Dart column `deletedTable` is stored as `table_name`.
        final walletScoped = kTombstonedTables.entries
            .where((e) => e.value != 'NULL')
            .map((e) => "'${e.key}'")
            .join(', ');
        final nullWallet = db.select(
          'SELECT COUNT(*) AS c FROM deleted_records '
          'WHERE wallet_id IS NULL AND table_name IN ($walletScoped)',
        );
        final nullCount = nullWallet.first.values.first as int;
        if (nullCount > 0) {
          warnings.add(
            '$nullCount deletion tombstone(s) for wallet-scoped tables have '
            'no wallet id.',
          );
        }
        final dangling = db.select(
          'SELECT COUNT(*) AS c FROM deleted_records '
          'WHERE wallet_id IS NOT NULL AND wallet_id NOT IN '
          '(SELECT id FROM wallets)',
        );
        final danglingCount = dangling.first.values.first as int;
        if (danglingCount > 0) {
          warnings.add(
            '$danglingCount deletion tombstone(s) reference a missing wallet.',
          );
        }
      }

      // Tombstone trigger presence is repaired by migrations on reopen, so a
      // missing trigger on an older payload is only a warning.
      final expectedTriggers = kTombstonedTables.keys
          .map((t) => '${t}_tombstone')
          .toList();
      final presentTriggers = db.select(
        "SELECT name FROM sqlite_master WHERE type = 'trigger' "
        "AND name IN (${expectedTriggers.map((t) => "'$t'").join(', ')})",
      );
      if (presentTriggers.length < expectedTriggers.length) {
        final missing = expectedTriggers.length - presentTriggers.length;
        warnings.add(
          '$missing deletion tombstone trigger(s) are missing; they are '
          'reinstalled when the database is next migrated or created.',
        );
      }
    } on SqliteException catch (error) {
      hard.add(
        'The candidate database could not be validated: ${error.message}',
      );
    } finally {
      db?.dispose();
    }

    return DatabaseValidationResult(hardViolations: hard, warnings: warnings);
  }
}
