/// Riverpod providers for the backup & recovery feature.
library;

///
/// The coordinator is shared so the concurrency guard in [RestoreCoordinator]
/// applies to both user-initiated restores and startup database recovery.

import 'dart:io';

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:vittix_wallet/core/database/database_provider.dart';
import 'package:vittix_wallet/core/services/backup_service.dart';
import 'package:vittix_wallet/core/services/restore_coordinator.dart';
import 'package:vittix_wallet/core/services/restore_validator.dart';
import 'package:vittix_wallet/features/backup_recovery/application/backup_recovery_controller.dart';

final _coordinatorProvider = Provider.autoDispose<RestoreCoordinator>((ref) {
  // Shared coordinator: both user restore and startup recovery use this same
  // instance so the built-in concurrency guard prevents overlapping operations.
  return RestoreCoordinator(
    support: RestoreSupport(
      validateCandidate:
          (
            File candidate, {
            required int currentSchemaVersion,
            String? databaseKey,
          }) async {
            final result = await BackupService.validate(
              candidate,
              currentSchemaVersion: currentSchemaVersion,
              databaseKey: databaseKey,
            );
            if (!result.isValid) {
              throw BackupValidationException(
                result.error ?? 'Invalid backup file',
              );
            }
          },
      financialValidator:
          (
            File candidate, {
            required int currentSchemaVersion,
            String? databaseKey,
          }) {
            return const RestoreValidator().validateCandidateDatabase(
              candidate,
              currentSchemaVersion: currentSchemaVersion,
              databaseKey: databaseKey,
            );
          },
      isV1Container: BackupService.isEncryptedFile,
      decryptV1ToFile: BackupService.decryptToFile,
      // The shared reopen proof (not an empty-key shim): a null key must
      // verify the file as plaintext, never run `PRAGMA key = "x''"`, which
      // fails on every database and turned a recoverable rollback into
      // "could not be re-verified".
      reopenVerifier: BackupService.opensAsDatabase,
    ),
  );
});

final backupServiceProvider = Provider.autoDispose((ref) {
  return BackupService(ref.read(databaseProvider));
});

final backupRecoveryControllerProvider = Provider.autoDispose((ref) {
  return BackupRecoveryController(
    backupService: ref.watch(backupServiceProvider),
    restoreCoordinator: ref.watch(_coordinatorProvider),
    // In-app restores swap the database file, so the open connection must be
    // closed first; the screen invalidates databaseProvider afterwards so the
    // next read reopens the restored database.
    closeLiveDatabase: () => ref.read(databaseProvider).close(),
  );
});
