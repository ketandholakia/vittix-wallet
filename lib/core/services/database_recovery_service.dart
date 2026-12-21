import 'dart:io';

import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:vittix_wallet/core/database/app_database.dart';
import 'package:vittix_wallet/core/database/database_encryption.dart';
import 'package:vittix_wallet/core/services/backup_service.dart';
import 'package:vittix_wallet/core/services/restore_coordinator.dart';

/// Restores a backup without needing an open [AppDatabase].
///
/// This exists for startup recovery: when an encrypted database cannot be
/// unlocked, the app cannot use a restore path that holds a live database.
///
/// M1.3: orchestration (format detection — including VITTIXENC2 portable
/// backups — candidate validation, financial integrity, staging, replacement,
/// rollback and reopen proof) is delegated to the authoritative
/// `RestoreCoordinator`, the same pipeline used by manual restores. This
/// class only resolves the live database file and adapts the startup-recovery
/// call shape; it implements no replacement or rollback logic of its own.
class DatabaseRecoveryService {
  const DatabaseRecoveryService._();

  static Future<File> liveDatabaseFile() async {
    final directory = await getApplicationDocumentsDirectory();
    return File(p.join(directory.path, kDatabaseFileName));
  }

  /// Replaces the live database with [backupFile].
  ///
  /// [passphrase] is required when [backupFile] is a VITTIXENC1 container or
  /// a password-protected VITTIXENC2 portable backup. Throws the
  /// coordinator's typed failures ([BackupContainerException],
  /// [BackupValidationException], [RestoreException], [ArgumentError]) and
  /// never modifies the live database before the candidate has passed every
  /// validation layer.
  ///
  /// [sqlcipherMigrator] defaults to the production `sqlcipher_export`
  /// conversion; tests inject a stub because desktop test builds of SQLite
  /// lack `sqlcipher_export`.
  ///
  /// [closeLiveDatabase] closes an in-app database connection before the file
  /// swap. Startup recovery leaves it null (no instance exists); callers that
  /// restore into a running app must provide it.
  static Future<void> restoreFromBackup({
    required File backupFile,
    String? passphrase,
    String? databaseKey,
    int currentSchemaVersion = kCurrentSchemaVersion,
    DatabaseMigration sqlcipherMigrator = DatabaseEncryption.migrateToEncrypted,
    Future<void> Function()? closeLiveDatabase,
  }) async {
    final live = await liveDatabaseFile();
    await BackupService.createCoordinator().run(
      RestoreRequest(
        backupFile: backupFile,
        liveDbFile: live,
        currentSchemaVersion: currentSchemaVersion,
        destinationDatabaseKey: databaseKey,
        containerPassphraseProvider: passphrase == null
            ? null
            : () async => passphrase,
        // During startup recovery no live database instance exists. The
        // coordinator's reopen proof verifies the swapped file instead, and a
        // failure rolls back to the `.bak`.
        closeLiveDatabase: closeLiveDatabase,
        allowedFormats: RestoreCoordinator.allFormats,
        sqlcipherMigrator: sqlcipherMigrator,
      ),
    );
  }
}
