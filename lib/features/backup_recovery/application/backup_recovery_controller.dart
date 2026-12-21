/// Application-layer controller for backup and recovery operations.
library;

///
/// This controller orchestrates [BackupService], [RestoreCoordinator],
/// [BackupContainerCodec] and [RestoreValidator]. It holds a single shared
/// coordinator instance so the built-in concurrency guard is effective across
/// both user-initiated restores and startup recovery.
///
/// All passwords are passed as raw parameters and never stored in persistent
/// state. Passwords are cleared from controllers after each operation.

import 'dart:convert';
import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:vittix_wallet/core/services/backup_container.dart';
import 'package:vittix_wallet/core/services/backup_service.dart';
import 'package:vittix_wallet/core/services/database_recovery_service.dart';
import 'package:vittix_wallet/core/services/restore_coordinator.dart';
import 'package:vittix_wallet/core/services/restore_validator.dart';
import 'package:vittix_wallet/features/backup_recovery/application/backup_recovery_state.dart';

class BackupRecoveryController {
  BackupRecoveryController({
    required this.backupService,
    required this.restoreCoordinator,
    this.closeLiveDatabase,
  });

  /// The backup service handles creation of VITTIXENC2 portable backups.
  final BackupService backupService;

  /// Shared restore coordinator used by user restores AND startup recovery.
  final RestoreCoordinator restoreCoordinator;

  /// Closes the live in-app database connection before the coordinator swaps
  /// the database file. In-app restores must provide this: swapping the file
  /// under an open connection strands committed writes in the renamed `.bak`
  /// inode. Startup recovery passes null because it runs before any database
  /// instance exists.
  final Future<void> Function()? closeLiveDatabase;

  // ------------------------------------------------------------------ create

  /// Creates a portable VITTIXENC2 backup using the approved pipeline.
  Future<CreateResult> createPortableBackup({
    required String destinationPath,
    required String password,
    required int currentSchemaVersion,
  }) async {
    try {
      final result = await backupService.createPortableSnapshot(
        destinationPath,
        password: password,
        applicationVersion: '1.0.0+1',
      );
      return CreateSuccess(
        result,
        result.path.split('/').last,
        await result.length(),
      );
    } on FormatException catch (e) {
      return CreateFailure('Backup validation failed: ${e.message}');
    } on ArgumentError catch (e) {
      return CreateFailure('Password error: ${e.message}');
    } on BackupValidationException catch (e) {
      return CreateFailure(e.message);
    } on FileSystemException catch (e) {
      return CreateFailure('Storage error: ${e.message}');
    } on Exception catch (e) {
      return CreateFailure('Backup failed: $e');
    } on StateError catch (e) {
      return CreateFailure('Internal error: ${e.message}');
    }
  }

  // ------------------------------------------------------------------- verify

  /// Verifies a backup file without touching the live database.
  ///
  /// Returns metadata when authentication succeeds, or a failure message.
  Future<VerifyResult> verifyBackup({
    required File backupFile,
    String? password,
    required int currentSchemaVersion,
  }) async {
    try {
      final decoded = await BackupContainerCodec.decode(
        await backupFile.readAsBytes(),
        password: password ?? '',
      );

      // The decrypted payload is a full plaintext database: it must never be
      // written next to the user-selected file, which is typically shared
      // storage. Use the app-private temporary directory instead.
      final tempDir = await getTemporaryDirectory();
      final candidate = File(
        p.join(tempDir.path, '${p.basename(backupFile.path)}.verify.tmp'),
      );
      try {
        await candidate.writeAsBytes(decoded.payload, flush: true);

        final basic = await BackupService.validate(
          candidate,
          currentSchemaVersion: currentSchemaVersion,
        );
        if (!basic.isValid) {
          return VerifyFailure(basic.error ?? 'Database invalid');
        }

        final financial = await const RestoreValidator()
            .validateCandidateDatabase(
              candidate,
              currentSchemaVersion: currentSchemaVersion,
            );

        if (!financial.isValid) {
          return VerifyFailure(
            'Financial integrity failure: ${financial.hardViolations.join('; ')}',
          );
        }

        return VerifySuccess(
          'VITTIXENC2',
          decoded.manifest.databaseSchemaVersion,
          decoded.manifest.payloadType,
          decoded.manifest.createdAtUtc,
          financial.warnings,
        );
      } finally {
        try {
          if (await candidate.exists()) await candidate.delete();
        } on Object catch (_) {
          // Best effort: temporary file may be in use or already gone.
        }
      }
    } on FormatException catch (e) {
      return VerifyFailure('Not a recognized backup format: ${e.message}');
    } on BackupContainerException catch (e) {
      return VerifyFailure(e.message);
    } on Exception catch (e) {
      return VerifyFailure('Verification failed: $e');
    }
  }

  // ------------------------------------------------------------------- restore

  /// Restores a backup through the authoritative coordinator.
  ///
  /// Handles VITTIXENC1, device-bound V2, and portable V2 payloads via
  /// the same pipeline. For portable V2 the candidate is converted to an
  /// SQLCipher database encrypted with the destination key before swap.
  Future<RestoreResult> restoreFromBackup({
    required File backupFile,
    required File liveDbFile,
    String? password,
    required String? destinationKey,
    required int currentSchemaVersion,
  }) async {
    try {
      // Detect what we're restoring so we can report accurate messages.
      final hasV2Magic = await _detectsV2(backupFile);
      final isEncrypted = BackupService.isEncryptedFile(backupFile);

      // Determine passphrase: for V1 containers it's always needed;
      // for V2 we need password for decryption + optional destination key
      // for SQLCipher conversion.

      // For V1-only path: no destination key needed, just decrypt then restore.
      if (!hasV2Magic && isEncrypted) {
        await DatabaseRecoveryService.restoreFromBackup(
          backupFile: backupFile,
          passphrase: password,
          databaseKey: destinationKey,
          currentSchemaVersion: currentSchemaVersion,
          closeLiveDatabase: closeLiveDatabase,
        );
        return const RestoreSuccess();
      }

      // Portable V2 or unencrypted backup → use full coordinator pipeline.
      // Pass destination key for SQLCipher conversion if available.
      await restoreCoordinator.run(
        RestoreRequest(
          backupFile: backupFile,
          liveDbFile: liveDbFile,
          currentSchemaVersion: currentSchemaVersion,
          destinationDatabaseKey: destinationKey,
          containerPassphraseProvider: password == null
              ? null
              : () async => password,
          portablePasswordProvider: password == null
              ? null
              : () async => password,
          closeLiveDatabase: closeLiveDatabase,
          allowedFormats: RestoreCoordinator.allFormats,
        ),
      );
      return const RestoreSuccess();
    } on FormatException catch (e) {
      return RestoreFailure(e.message);
    } on ArgumentError catch (e) {
      return RestoreFailure('Password error: ${e.message}');
    } on BackupValidationException catch (e) {
      return RestoreFailure(e.message);
    } on RestoreException catch (e) {
      // Rollback failures surface here from the coordinator's reopen proof.
      return RestoreFailure(e.message);
    } on Exception catch (e) {
      return RestoreFailure('Restore failed: $e');
    }
  }

  // ----------------------------------------------------------------- helpers

  Future<bool> _detectsV2(File file) async {
    try {
      final head = await file.openRead(0, 10).first;
      return BackupContainerCodec.startsWithMagic(
        head,
        utf8.encode('VITTIXENC2'),
      );
    } on Object {
      return false;
    }
  }
}
