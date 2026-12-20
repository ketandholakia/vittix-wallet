import 'dart:convert';
import 'dart:io';
import 'dart:math';

import 'package:path/path.dart' as p;
import 'package:vittix_wallet/core/database/database_encryption.dart';
import 'package:vittix_wallet/core/services/backup_container.dart';
import 'package:vittix_wallet/core/services/restore_validator.dart';

/// Thrown when a freshly created backup artifact fails independent
/// verification, when a restore candidate is rejected, or when a restore
/// conversion fails.
///
/// Lives here (not in `backup_service.dart`) so the coordinator and the
/// creation pipeline share one type without import cycles; `backup_service`
/// re-exports it for compatibility.
class BackupValidationException implements Exception {
  const BackupValidationException(this.message);

  final String message;

  @override
  String toString() => 'BackupValidationException: $message';
}

/// Thrown when a restore cannot proceed because another restore is already
/// running, or when an internal restore step fails in a way that has no more
/// specific type.
class RestoreException implements Exception {
  RestoreException(this.stage, this.message);

  final RestoreStage stage;
  final String message;

  @override
  String toString() => 'RestoreException(${stage.name}): $message';
}

/// Observable restore pipeline stages (M1.3 state machine).
enum RestoreStage {
  preparing,
  detectingFormat,
  preparingCandidate,
  decoding,
  validatingDatabase,
  validatingFinancialIntegrity,
  convertingEncryption,
  closingLiveDatabase,
  staging,
  replacing,
  reopening,
  rollingBack,
  cleaningUp,
  completed,
  failed,
}

/// Restore source formats the coordinator can distinguish by content.
enum RestoreFormat {
  vittixenc1DeviceBound,
  vittixenc2Portable,
  vittixenc2DeviceBound,
  plainSnapshot,
}

/// Immutable description of one restore operation. The request is
/// operation-scoped: it is never stored, and password/key providers are
/// preferred over raw secrets where the calling API allows it.
class RestoreRequest {
  const RestoreRequest({
    required this.backupFile,
    required this.liveDbFile,
    required this.currentSchemaVersion,
    required this.allowedFormats,
    this.destinationDatabaseKey,
    this.containerPassphraseProvider,
    this.portablePasswordProvider,
    this.closeLiveDatabase,
    this.sqlcipherMigrator = DatabaseEncryption.migrateToEncrypted,
    this.onStageChange,
  });

  final File backupFile;
  final File liveDbFile;

  /// Schema version this build understands.
  final int currentSchemaVersion;

  /// Which source formats the caller accepts. A detected format outside this
  /// set fails closed with a clear error — there is no decoder fallback.
  final Set<RestoreFormat> allowedFormats;

  /// The SQLCipher key of THIS installation. Null means the destination runs
  /// without database encryption.
  final String? destinationDatabaseKey;

  /// Passphrase for a VITTIXENC1 container, resolved only when needed.
  final Future<String?> Function()? containerPassphraseProvider;

  /// Password for a VITTIXENC2 container, resolved only when needed.
  final Future<String?> Function()? portablePasswordProvider;

  /// Closes the live database connection before replacement. Null when no
  /// live instance exists (startup recovery).
  final Future<void> Function()? closeLiveDatabase;

  /// SQLCipher conversion seam; defaults to the production
  /// `sqlcipher_export` mechanism. Tests inject a stub because desktop test
  /// builds of SQLite lack `sqlcipher_export`.
  final DatabaseMigration sqlcipherMigrator;

  /// Optional observation hook for the pipeline state machine.
  final void Function(RestoreStage stage)? onStageChange;
}

/// Result of a successful coordinated restore. Failures are reported by
/// throwing the original typed exception.
class RestoreOutcome {
  const RestoreOutcome({
    required this.warnings,
    required this.format,
    required this.rollbackPerformed,
    required this.rollbackVerified,
  }) : stage = RestoreStage.completed;

  /// Always [RestoreStage.completed] — failures throw instead.
  final RestoreStage stage;
  final List<String> warnings;
  final RestoreFormat format;

  /// True when the replacement had to be rolled back to the previous
  /// database (and the overall operation then failed).
  final bool rollbackPerformed;

  /// True when the rolled-back previous database was proven usable.
  final bool rollbackVerified;

  bool get success => stage == RestoreStage.completed;
}

/// Non-cryptographic seams the coordinator needs from the format decoders and
/// validators. Wired by the entry points (BackupService,
/// DatabaseRecoveryService) so this file does not import them — the
/// dependency graph stays acyclic and every seam is injectable for tests.
class RestoreSupport {
  const RestoreSupport({
    required this.validateCandidate,
    required this.financialValidator,
    required this.isV1Container,
    required this.decryptV1ToFile,
    required this.reopenVerifier,
  });

  /// Throws [BackupValidationException] when the candidate is not a usable
  /// database for [currentSchemaVersion] (open proof, `integrity_check`,
  /// schema-version guard).
  final Future<void> Function(
    File candidate, {
    required int currentSchemaVersion,
    String? databaseKey,
  })
  validateCandidate;

  /// Layer 3 financial validation (hard violations throw inside the returned
  /// result's use; warnings are reported).
  final Future<DatabaseValidationResult> Function(
    File candidate, {
    required int currentSchemaVersion,
    String? databaseKey,
  })
  financialValidator;

  /// True when [file] carries the VITTIXENC1 container magic.
  final bool Function(File file) isV1Container;

  /// Decrypts a VITTIXENC1 container to [targetPath] using the existing v1
  /// decoder (raw UTF-8 password semantics).
  final Future<File> Function(
    File container,
    String passphrase,
    String targetPath,
  )
  decryptV1ToFile;

  /// Reopen proof: opens the database (with the key when present) and checks
  /// its integrity.
  final Future<bool> Function(File file, String? databaseKey) reopenVerifier;
}

/// The single authoritative restore orchestration path.
///
/// Every restore entry point delegates here. The coordinator owns staging,
/// replacement, rollback and reopen proof; decoding, cryptography, validation
/// rules and key management remain in their own components and are injected
/// through [RestoreSupport] and [RestoreRequest].
///
/// Concurrency: restores within one isolate are interleaved, not parallel, so
/// a shared static flag is sufficient to guarantee that two restore
/// operations never overlap — including across coordinator instances (manual
/// restore vs startup recovery). This is the one deliberate piece of shared
/// state.
class RestoreCoordinator {
  const RestoreCoordinator({required this.support});

  final RestoreSupport support;

  static bool _sharedRestoreActive = false;

  /// Builds the default support wiring with an overridden reopen verifier —
  /// used by rollback tests.
  static RestoreCoordinator supportWithReopenVerifier({
    required RestoreSupport baseSupport,
    required Future<bool> Function(File file, String? databaseKey)
    reopenVerifier,
  }) {
    return RestoreCoordinator(
      support: RestoreSupport(
        validateCandidate: baseSupport.validateCandidate,
        financialValidator: baseSupport.financialValidator,
        isV1Container: baseSupport.isV1Container,
        decryptV1ToFile: baseSupport.decryptV1ToFile,
        reopenVerifier: reopenVerifier,
      ),
    );
  }

  static final List<int> _v2Magic = utf8.encode('VITTIXENC2');

  /// All formats a general-purpose restore accepts.
  static const Set<RestoreFormat> allFormats = {
    RestoreFormat.vittixenc1DeviceBound,
    RestoreFormat.vittixenc2Portable,
    RestoreFormat.vittixenc2DeviceBound,
    RestoreFormat.plainSnapshot,
  };

  /// Only the portable VITTIXENC2 flavor (used by `restorePortable`).
  static const Set<RestoreFormat> portableV2Only = {
    RestoreFormat.vittixenc2Portable,
  };

  Future<RestoreOutcome> run(RestoreRequest request) async {
    if (_sharedRestoreActive) {
      throw RestoreException(
        RestoreStage.preparing,
        'A database restore is already in progress.',
      );
    }
    _sharedRestoreActive = true;
    try {
      return await _runGuarded(request);
    } finally {
      _sharedRestoreActive = false;
    }
  }

  Future<RestoreOutcome> _runGuarded(RestoreRequest request) async {
    final warnings = <String>[];
    var rollbackPerformed = false;
    var rollbackVerified = false;
    var format = RestoreFormat.plainSnapshot;
    File? candidate;
    var ownsCandidate = false;
    File? materialized;
    File? staged;
    var liveClosed = false;

    // Advances the observable state machine; failures move it to `failed`
    // in the guard below before the original typed exception is rethrown.
    void transition(RestoreStage next) {
      request.onStageChange?.call(next);
    }

    try {
      transition(RestoreStage.preparing);
      if (request.backupFile.path == request.liveDbFile.path) {
        throw ArgumentError('Backup file and live database are the same file.');
      }
      if (!await request.backupFile.exists()) {
        throw const BackupValidationException('Backup file not found.');
      }
      // Replacing an existing live database overwrites its rollback file.
      // Reject aliases too, before validation, closing the live DB or staging.
      // With no live database, startup recovery can safely copy this source.
      final rollbackFile = File('${request.liveDbFile.path}.bak');
      if (await request.liveDbFile.exists() &&
          await rollbackFile.exists() &&
          await FileSystemEntity.identical(
            request.backupFile.path,
            rollbackFile.path,
          )) {
        throw const BackupValidationException(
          'The backup is the live database rollback file (.bak). '
          'Copy it to another location before restoring.',
        );
      }
      final destination = request.liveDbFile.parent;
      if (!await destination.exists()) {
        throw RestoreException(
          RestoreStage.preparing,
          'The destination directory does not exist.',
        );
      }

      transition(RestoreStage.detectingFormat);
      final isV2 = await _startsWithMagic(request.backupFile, _v2Magic);
      final isV1 = !isV2 && support.isV1Container(request.backupFile);
      var detected = RestoreFormat.plainSnapshot;
      if (isV2) {
        detected = RestoreFormat.vittixenc2Portable;
      } else if (isV1) {
        detected = RestoreFormat.vittixenc1DeviceBound;
      }
      format = detected;
      if (!request.allowedFormats.contains(detected)) {
        // Preserve the established portable-only rejection message: an entry
        // point restricted to VITTIXENC2 portable containers must not accept
        // any other format, with or without a decodable payload.
        final message =
            request.allowedFormats.length == 1 &&
                request.allowedFormats.contains(
                  RestoreFormat.vittixenc2Portable,
                )
            ? 'Not a Vittix portable backup.'
            : 'This backup format is not supported here.';
        throw BackupContainerException(message);
      }

      transition(RestoreStage.decoding);
      final candidateKey = request.destinationDatabaseKey;
      String? passphrase;
      if (detected == RestoreFormat.vittixenc1DeviceBound) {
        passphrase = await request.containerPassphraseProvider?.call();
        if (passphrase == null || passphrase.isEmpty) {
          throw ArgumentError(
            'This backup is encrypted; a passphrase is required.',
          );
        }
      }
      BackupContainerContent? v2Content;
      if (isV2) {
        // One password prompt serves whichever container format is detected:
        // V2 restore falls back to the V1 passphrase provider when no
        // separate portable-password provider is supplied (startup recovery
        // passes a single passphrase parameter).
        final password =
            await request.portablePasswordProvider?.call() ??
            await request.containerPassphraseProvider?.call();
        if (password == null || password.isEmpty) {
          throw ArgumentError(
            'This backup is encrypted; a password is required.',
          );
        }
        final content = await BackupContainerCodec.decode(
          await request.backupFile.readAsBytes(),
          password: password,
        );
        if (content.manifest.payloadType ==
            BackupManifest.payloadTypeSqlcipher) {
          if (!request.allowedFormats.contains(
            RestoreFormat.vittixenc2DeviceBound,
          )) {
            throw const BackupContainerException(
              'This backup is device-bound: it can only be restored on the '
              'device that created it, using that device\u2019s database key.',
            );
          }
          detected = RestoreFormat.vittixenc2DeviceBound;
        } else if (!request.allowedFormats.contains(
          RestoreFormat.vittixenc2Portable,
        )) {
          throw const BackupContainerException(
            'This backup format is not supported here.',
          );
        }
        if (content.manifest.databaseSchemaVersion >
            request.currentSchemaVersion) {
          throw BackupContainerException(
            'Backup is from a newer app version (schema '
            '${content.manifest.databaseSchemaVersion} > '
            '${request.currentSchemaVersion}).',
          );
        }
        v2Content = content;
      }

      transition(RestoreStage.preparingCandidate);
      final base = p.basename(request.liveDbFile.path);
      if (v2Content != null) {
        ownsCandidate = true;
        candidate = File(
          p.join(
            directoryOf(request.liveDbFile),
            '$base.restore-${_randomSuffix()}.tmp',
          ),
        );
        await candidate.writeAsBytes(v2Content.payload, flush: true);
      } else if (detected == RestoreFormat.vittixenc1DeviceBound) {
        materialized = File(
          p.join(
            directoryOf(request.liveDbFile),
            '$base.materialized-${_randomSuffix()}.tmp',
          ),
        );
        await support.decryptV1ToFile(
          request.backupFile,
          passphrase!,
          materialized.path,
        );
        candidate = materialized;
        ownsCandidate = true;
      } else {
        // Plain snapshot: the source file itself is the candidate and is
        // never modified; staging below copies it.
        candidate = request.backupFile;
      }

      transition(RestoreStage.validatingDatabase);
      await support.validateCandidate(
        candidate,
        currentSchemaVersion: request.currentSchemaVersion,
        databaseKey: candidateKey,
      );

      transition(RestoreStage.validatingFinancialIntegrity);
      final financial = await support.financialValidator(
        candidate,
        currentSchemaVersion: request.currentSchemaVersion,
        databaseKey: candidateKey,
      );
      if (financial.hardViolations.isNotEmpty) {
        throw BackupValidationException(
          'Backup failed financial integrity validation: '
          '${financial.hardViolations.join('; ')}',
        );
      }
      warnings.addAll(financial.warnings);

      // Portable VITTIXENC2 payloads are plaintext: convert them to a
      // SQLCipher database encrypted with THIS installation's key using the
      // existing `sqlcipher_export` mechanism. A destination without database
      // encryption restores the plaintext candidate directly.
      if (detected == RestoreFormat.vittixenc2Portable &&
          candidateKey != null) {
        transition(RestoreStage.convertingEncryption);
        final migrated = await request.sqlcipherMigrator(
          file: candidate,
          base64Key: candidateKey,
        );
        if (!migrated) {
          throw const BackupValidationException(
            'The portable backup could not be encrypted for this installation; '
            'the live database was not modified.',
          );
        }
        // The conversion keeps a plaintext `.premigration.bak` beside the
        // candidate; it must not outlive this operation.
        await _deleteQuietly(File('${candidate.path}.premigration.bak'));
        if (!await support.reopenVerifier(candidate, candidateKey)) {
          throw const BackupValidationException(
            'The converted portable backup did not open with this '
            'installation\u2019s key; the live database was not modified.',
          );
        }
      }

      if (request.closeLiveDatabase != null && !liveClosed) {
        transition(RestoreStage.closingLiveDatabase);
        try {
          await request.closeLiveDatabase!();
          liveClosed = true;
        } on Object catch (error) {
          throw RestoreException(
            RestoreStage.closingLiveDatabase,
            'The live database could not be closed: $error',
          );
        }
      }

      transition(RestoreStage.staging);
      staged = File(
        p.join(
          directoryOf(request.liveDbFile),
          '$base.staged-${_randomSuffix()}.tmp',
        ),
      );
      await candidate.copy(staged.path);
      // Re-validate the staged copy in case the copy itself was truncated.
      await support.validateCandidate(
        staged,
        currentSchemaVersion: request.currentSchemaVersion,
        databaseKey: candidateKey,
      );

      transition(RestoreStage.replacing);
      final previous = File('${request.liveDbFile.path}.bak');
      final hadPreviousLive = await request.liveDbFile.exists();
      if (hadPreviousLive) {
        if (await previous.exists()) {
          await previous.delete();
        }
        await request.liveDbFile.rename(previous.path);
      }
      try {
        await staged.rename(request.liveDbFile.path);
      } on Object {
        if (hadPreviousLive) {
          await previous.rename(request.liveDbFile.path);
        }
        rethrow;
      }
      // Sidecars belong to the previous database and are only removed once
      // the new file is in place.
      for (final suffix in const ['-wal', '-shm']) {
        final sidecar = File('${request.liveDbFile.path}$suffix');
        if (await sidecar.exists()) {
          await sidecar.delete();
        }
      }

      transition(RestoreStage.reopening);
      final reopenOk = await support.reopenVerifier(
        request.liveDbFile,
        candidateKey,
      );
      if (!reopenOk) {
        transition(RestoreStage.rollingBack);
        rollbackPerformed = true;
        if (hadPreviousLive) {
          if (await request.liveDbFile.exists()) {
            await request.liveDbFile.delete();
          }
          await previous.rename(request.liveDbFile.path);
          rollbackVerified = await support.reopenVerifier(
            request.liveDbFile,
            candidateKey,
          );
          if (!rollbackVerified) {
            // The previous database is back in place but could not be proven
            // here; its bytes are preserved and the failure is reported.
            throw RestoreException(
              RestoreStage.rollingBack,
              'The restore failed and the previous database was restored, '
              'but it could not be re-verified. No data was deleted.',
            );
          }
        } else {
          // There was no live database before the operation; removing the
          // failed candidate restores the pre-operation state exactly.
          if (await request.liveDbFile.exists()) {
            await request.liveDbFile.delete();
          }
        }
        throw RestoreException(
          RestoreStage.reopening,
          'The restored database could not be opened; the previous database '
          'was put back.',
        );
      }

      transition(RestoreStage.cleaningUp);
      if (ownsCandidate) {
        await _deleteQuietly(candidate);
        await _deleteQuietly(File('${candidate.path}.premigration.bak'));
      }
      await _deleteQuietly(materialized);
      await _deleteQuietly(staged);
      // The `.bak` of the replaced database is intentionally kept as the
      // last-known-good copy (established recovery policy).

      transition(RestoreStage.completed);
      return RestoreOutcome(
        warnings: warnings,
        format: format,
        rollbackPerformed: rollbackPerformed,
        rollbackVerified: rollbackVerified,
      );
    } on Object {
      request.onStageChange?.call(RestoreStage.failed);
      // Live-database replacement failures roll back before rethrowing when
      // the replacement already happened; the rethrow preserves the original
      // typed exception for the caller.
      if (ownsCandidate) await _deleteQuietly(candidate);
      await _deleteQuietly(materialized);
      await _deleteQuietly(staged);
      rethrow;
    }
  }

  String directoryOf(File file) => file.parent.path;
  Future<bool> _startsWithMagic(File file, List<int> magic) async {
    RandomAccessFile? handle;
    try {
      handle = file.openSync();
      if (handle.lengthSync() < magic.length) return false;
      final head = handle.readSync(magic.length);
      for (var i = 0; i < magic.length; i++) {
        if (head[i] != magic[i]) return false;
      }
      return true;
    } on FileSystemException catch (_) {
      return false;
    } finally {
      handle?.closeSync();
    }
  }

  static String _randomSuffix() {
    final random = Random.secure();
    return List<int>.generate(
      8,
      (i) => random.nextInt(16),
    ).map((value) => value.toRadixString(16)).join();
  }

  static Future<void> _deleteQuietly(File? file) async {
    if (file == null) return;
    try {
      if (await file.exists()) {
        await file.delete();
      }
    } on FileSystemException catch (_) {
      // Best effort: cleanup must never mask the operation's real outcome.
    }
  }
}
