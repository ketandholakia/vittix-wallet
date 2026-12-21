import 'dart:convert';
import 'dart:io';
import 'dart:math';
import 'dart:typed_data';

import 'package:crypto/crypto.dart' hide Hmac;
import 'package:cryptography/cryptography.dart';
import 'package:path/path.dart' as p;
import 'package:path_provider/path_provider.dart';
import 'package:sqlite3/sqlite3.dart';
import 'package:vittix_wallet/core/database/app_database.dart';
import 'package:vittix_wallet/core/database/database_encryption.dart';
import 'package:vittix_wallet/core/services/backup_container.dart';
import 'package:vittix_wallet/core/services/restore_coordinator.dart';
import 'package:vittix_wallet/core/services/restore_validator.dart';
import 'package:vittix_wallet/core/utils/app_logger.dart';

/// Restore validation and pipeline exception types live in
/// `restore_coordinator.dart`; re-exported here so existing callers and tests
/// keep their import surface stable.
export 'restore_coordinator.dart'
    show BackupValidationException, RestoreException, RestoreStage;

/// Outcome of inspecting a candidate backup file.
class BackupValidationResult {
  const BackupValidationResult({
    required this.isValid,
    this.error,
    this.schemaVersion,
  });

  final bool isValid;

  /// Human-readable reason when [isValid] is false.
  final String? error;

  /// `PRAGMA user_version` of the candidate, when it could be read.
  final int? schemaVersion;
}

/// Thrown when a storage preflight determines that the operation does not have
/// enough space to complete safely.
class InsufficientStorageException implements Exception {
  const InsufficientStorageException(this.message);

  final String message;

  @override
  String toString() => 'InsufficientStorageException: $message';
}

/// Backup and restore for the on-device SQLite database.
///
/// Backup uses `VACUUM INTO`, which produces a consistent single-file snapshot
/// while the database is open. Copying the live file (what this used to do) can
/// capture a torn WAL state and yields a corrupt or stale backup.
///
/// A snapshot can optionally be wrapped in a passphrase-encrypted container
/// (`createEncryptedSnapshot`): PBKDF2-HMAC-SHA256 derives a key from the
/// passphrase and AES-256-GCM encrypts the snapshot, so the file is useless
/// without the passphrase.
///
/// Restoration is orchestrated by `RestoreCoordinator` (M1.3): this class
/// keeps the decoders, validation and snapshot pipeline, and delegates the
/// staging/replacement/rollback/reopen-proof sequence to the coordinator.
class BackupService {
  BackupService(
    this._db, {
    this.databaseKeyResolver,
    this.storagePreflight,
    RestoreCoordinator? restoreCoordinator,
  }) : _injectedRestoreCoordinator = restoreCoordinator;

  final AppDatabase _db;

  /// The authoritative restore coordinator (M1.3), created on first use with
  /// this class's decoders, validation and reopen proof wired in. Tests may
  /// inject a recording subclass.
  RestoreCoordinator? _injectedRestoreCoordinator;
  RestoreCoordinator get _coordinator =>
      _injectedRestoreCoordinator ??= BackupService.createCoordinator();

  /// Resolves the SQLCipher key that opens the live database so a freshly
  /// created snapshot can be re-opened during verification. Defaults to the
  /// memoized startup key resolution; tests inject a stub for disposable
  /// fixtures.
  final Future<String?> Function()? databaseKeyResolver;

  /// Called with a conservative byte estimate before any snapshot data is
  /// written. See [_runStoragePreflight].
  final Future<void> Function(int requiredBytes)? storagePreflight;

  /// Headroom added to every storage estimate, covering filesystem overhead
  /// and small metadata sidecars.
  static const int _storageSlackBytes = 1024 * 1024;

  /// SQLite files start with this 16-byte string.
  static const _sqliteMagic = 'SQLite format 3';

  // ---------------------------------------------------------------- container
  /// Magic prefix of the encrypted container format.
  static final List<int> _containerMagic = ascii.encode('VITTIXENC1');
  static const int _containerVersion = 1;
  static const int _defaultIterations = 50000;
  static const int _saltLength = 16;
  static const int _nonceLength = 12;
  static const int _macLength = 16;
  static const int _headerLength =
      10 /*magic*/ +
      1 /*version*/ +
      4 /*iterations*/ +
      _saltLength +
      _nonceLength +
      _macLength;

  static final Cipher _cipher = AesGcm.with256bits();

  static Pbkdf2 _kdf(int iterations) =>
      Pbkdf2(macAlgorithm: Hmac.sha256(), iterations: iterations, bits: 256);

  // ------------------------------------------------------------------ backup
  /// Writes a consistent, independently verified snapshot of the live database
  /// to [targetPath].
  ///
  /// `VACUUM INTO` produces the snapshot under a temporary name, the artifact
  /// is validated (open proof, `integrity_check`, schema version), and only
  /// then is it published to [targetPath]. A partial or invalid snapshot is
  /// never visible at the destination, and a pre-existing backup there is
  /// preserved unless publication of the new artifact succeeds.
  Future<File> createSnapshot(String targetPath) async {
    final target = File(targetPath);
    await _runStoragePreflight(sizeCopies: 2);

    final temp = File('${target.path}.tmp-${_randomSuffix()}');
    try {
      // VACUUM INTO takes a string literal, not a bound parameter.
      final escaped = temp.path.replaceAll("'", "''");
      await _db.customStatement("VACUUM INTO '$escaped'");
      await _verifyArtifact(temp);
      await publishArtifact(temp, target);
      return target;
    } finally {
      await _deleteQuietly(temp);
    }
  }

  /// Convenience wrapper: snapshot into [directory] using a timestamped name.
  Future<File> createTimestampedSnapshot(String directory, DateTime now) {
    return createSnapshot('$directory/${timestampedBackupName(now)}');
  }

  /// Snapshot encrypted with [passphrase].
  ///
  /// The snapshot is created under a temporary name, verified as a database,
  /// encrypted into a second temporary container, and the container is then
  /// verified by decrypting it and comparing it byte-for-byte (by content
  /// hash) with the verified snapshot. Only a container that proves it holds
  /// exactly the verified snapshot is published. Every temporary file is
  /// removed on success and failure; the plaintext snapshot never outlives
  /// the operation.
  Future<File> createEncryptedSnapshot(
    String targetPath,
    String passphrase,
  ) async {
    if (passphrase.isEmpty) {
      throw ArgumentError('Passphrase must not be empty');
    }
    final target = File(targetPath);
    await _runStoragePreflight(sizeCopies: 2);

    final plainTemp = File('${target.path}.plain-${_randomSuffix()}.tmp');
    final containerTemp = File('${target.path}.tmp-${_randomSuffix()}');
    final roundTripTemp = File('${target.path}.verify-${_randomSuffix()}.tmp');
    try {
      final escaped = plainTemp.path.replaceAll("'", "''");
      await _db.customStatement("VACUUM INTO '$escaped'");
      await _verifyArtifact(plainTemp);

      final clearBytes = await plainTemp.readAsBytes();
      final container = await encryptBytes(clearBytes, passphrase);
      await containerTemp.writeAsBytes(container, flush: true);

      // Independent verification of the completed artifact: the container
      // must decrypt back to exactly the snapshot that just passed
      // verification. decryptBytes fails closed on a wrong passphrase or a
      // corrupted container (GCM authentication).
      await decryptToFile(containerTemp, passphrase, roundTripTemp.path);
      if (!await _sameContentByHash(plainTemp, roundTripTemp)) {
        throw const BackupValidationException(
          'Encrypted backup failed verification: the container does not '
          'round-trip to the verified snapshot.',
        );
      }

      await publishArtifact(containerTemp, target);
      return target;
    } finally {
      await _deleteQuietly(plainTemp);
      await _deleteQuietly(containerTemp);
      await _deleteQuietly(roundTripTemp);
    }
  }

  /// Creates a VITTIXENC2 **portable** backup (payload type `sqlite`) protected
  /// with [password] (M1.0 contract; owner decisions J1/J2/J3).
  ///
  /// The pipeline reuses the M1.1 hardened snapshot flow, converts the
  /// verified SQLCipher snapshot to a plaintext SQLite payload through the
  /// existing `sqlcipher_export` mechanism, wraps it in the VITTIXENC2
  /// container, independently decodes and authenticates the completed
  /// artifact, validates the payload database (integrity, schema version,
  /// financial invariants), and only then publishes. The plaintext payload
  /// exists only inside the encrypted container in the published file; every
  /// temporary file is removed on success and failure.
  ///
  /// [applicationVersion] is provenance metadata only.
  Future<File> createPortableSnapshot(
    String targetPath, {
    required String password,
    required String applicationVersion,
    BackupKdfParameters? kdfParameters,
  }) async {
    if (password.isEmpty) {
      throw ArgumentError('Password must not be empty');
    }
    final target = File(targetPath);
    // SQLCipher snapshot + plaintext payload + container coexist briefly.
    await _runStoragePreflight(sizeCopies: 3);

    final snapshotTemp = File('${target.path}.tmp-${_randomSuffix()}');
    final plainTemp = File('${target.path}.plain-${_randomSuffix()}.tmp');
    final containerTemp = File('${target.path}.enc-${_randomSuffix()}.tmp');
    final verifyTemp = File('${target.path}.verify-${_randomSuffix()}.tmp');
    try {
      // Hardened M1.1 snapshot (SQLCipher-encrypted with the live key).
      final escaped = snapshotTemp.path.replaceAll("'", "''");
      await _db.customStatement("VACUUM INTO '$escaped'");
      await _verifyArtifact(snapshotTemp);

      // Portable plaintext payload via the existing SQLCipher export path.
      final databaseKey = await _resolveLiveDatabaseKey();
      await _exportPlaintextSnapshot(snapshotTemp, databaseKey, plainTemp);
      await _verifyArtifact(plainTemp);

      // Manifest + container (payload protected inside the encrypted
      // plaintext, per the M1.0 contract — the Cipher API has no AAD).
      final payload = await plainTemp.readAsBytes();
      final parameters =
          kdfParameters ?? BackupKdfParameters.provisionalArgon2id;
      final manifest = BackupManifest(
        createdAtUtc: DateTime.now().toUtc().toIso8601String(),
        applicationVersion: applicationVersion,
        databaseSchemaVersion: _db.schemaVersion,
        payloadType: BackupManifest.payloadTypeSqlite,
        payloadSize: payload.length,
        payloadSha256: await BackupContainerCodec.sha256Hex(payload),
        kdfParameters: parameters,
      );
      final container = await BackupContainerCodec.encode(
        password: password,
        kdfParameters: parameters,
        manifest: manifest,
        payload: payload,
      );
      await containerTemp.writeAsBytes(container, flush: true);

      // Independent decode + authenticate of the completed artifact (Layer 1:
      // GCM authentication, manifest validation, payload size and checksum).
      final decoded = await BackupContainerCodec.decode(
        container,
        password: password,
      );

      // Payload database validation (Layer 2 + Layer 3).
      await verifyTemp.writeAsBytes(decoded.payload, flush: true);
      await _verifyArtifact(verifyTemp);
      final financial = await const RestoreValidator()
          .validateCandidateDatabase(
            verifyTemp,
            currentSchemaVersion: _db.schemaVersion,
          );
      if (!financial.isValid) {
        throw BackupValidationException(
          'Portable backup failed financial integrity validation: '
          '${financial.hardViolations.join('; ')}',
        );
      }
      for (final warning in financial.warnings) {
        AppLogger.warn('Portable backup warning: $warning');
      }

      await publishArtifact(containerTemp, target);
      return target;
    } finally {
      await _deleteQuietly(snapshotTemp);
      await _deleteQuietly(plainTemp);
      await _deleteQuietly(containerTemp);
      await _deleteQuietly(verifyTemp);
    }
  }

  /// Exports a SQLCipher snapshot to a plaintext SQLite file using the
  /// existing `sqlcipher_export` mechanism (the same one
  /// `DatabaseEncryption.migrateToEncrypted` uses in reverse). The live
  /// database key MUST NOT appear in the target path or logs.
  Future<void> _exportPlaintextSnapshot(
    File sqlcipherSnapshot,
    String? base64Key,
    File target,
  ) async {
    if (base64Key == null || base64Key.isEmpty) {
      // The live database itself is plaintext (encryption unavailable), so
      // the snapshot already is one.
      await sqlcipherSnapshot.copy(target.path);
      return;
    }
    Database? db;
    try {
      // Read-write is required even though the snapshot is only read: the
      // connection flags propagate to attached databases, and the ATTACH
      // below must create the plaintext output file. A read-only connection
      // cannot create it (SQLITE_CANTOPEN), which is what the on-device
      // "unable to open database" failure traced to.
      db = sqlite3.open(sqlcipherSnapshot.path);
      db.execute(DatabaseEncryption.pragmaForKey(base64Key));
      final escaped = target.path.replaceAll("'", "''");
      db.execute("ATTACH DATABASE '$escaped' AS portable_backup KEY ''");
      db.select("SELECT sqlcipher_export('portable_backup')");
      db.execute('DETACH DATABASE portable_backup');
    } on SqliteException catch (error) {
      throw StateError(
        'Creating the portable plaintext payload failed: ${error.message}',
      );
    } finally {
      db?.dispose();
    }
  }

  /// Restores a VITTIXENC2 container created by [createPortableSnapshot].
  ///
  /// Flow (M1.0 contract §10): Layer 1 authentication and decryption, manifest
  /// and payload verification, payload database validation (integrity, schema
  /// version, financial invariants), conversion of the plaintext candidate to
  /// a SQLCipher database encrypted with THIS installation's key (existing
  /// `sqlcipher_export` mechanism, proven with `opensWithKey`), and finally the
  /// existing staged restore with `.bak` rollback and reopen proof. The live
  /// database is not touched until the candidate has passed every check.
  ///
  /// Device-bound VITTIXENC2 payloads (`sqlite_sqlcipher`) are rejected: they
  /// require the originating device's key and are not portable.
  ///
  /// [sqlcipherMigrator] defaults to `DatabaseEncryption.migrateToEncrypted`;
  /// tests inject a stub because desktop test builds of SQLite lack
  /// `sqlcipher_export`.
  ///
  /// M1.3: orchestration is delegated to the authoritative `RestoreCoordinator`
  /// with the portable-only format policy; this entry point keeps its public
  /// signature and VITTIXENC2 semantics.
  Future<void> restorePortable(
    File containerFile, {
    required String password,
    required File liveDbFile,
    String? destinationDatabaseKey,
    DatabaseMigration sqlcipherMigrator = DatabaseEncryption.migrateToEncrypted,
  }) async {
    await _coordinator.run(
      RestoreRequest(
        backupFile: containerFile,
        liveDbFile: liveDbFile,
        currentSchemaVersion: _db.schemaVersion,
        destinationDatabaseKey:
            destinationDatabaseKey ?? await _resolveLiveDatabaseKey(),
        portablePasswordProvider: () async => password,
        closeLiveDatabase: () => _db.close(),
        allowedFormats: RestoreCoordinator.portableV2Only,
        sqlcipherMigrator: sqlcipherMigrator,
      ),
    );
  }

  /// `expense_backup_<timestamp>.db`. Callers append `.enc` for encrypted ones.
  static String timestampedBackupName(DateTime now) {
    final stamp =
        '${now.year.toString().padLeft(4, '0')}'
        '${now.month.toString().padLeft(2, '0')}'
        '${now.day.toString().padLeft(2, '0')}_'
        '${now.hour.toString().padLeft(2, '0')}'
        '${now.minute.toString().padLeft(2, '0')}'
        '${now.second.toString().padLeft(2, '0')}';
    return 'expense_backup_$stamp.db';
  }

  // ------------------------------------------------- creation pipeline (M1.1)
  /// Independently verifies a freshly created backup artifact before it is
  /// allowed to be published. Reuses [validate] so there is exactly one
  /// definition of "a usable backup".
  ///
  /// A successful `VACUUM INTO` call alone is not proof: the artifact is
  /// re-opened here, its integrity is checked, and its schema version is
  /// compared against the live database's.
  Future<void> _verifyArtifact(File artifact) async {
    final databaseKey = await _resolveLiveDatabaseKey();
    final result = await validate(
      artifact,
      currentSchemaVersion: _db.schemaVersion,
      databaseKey: databaseKey,
    );
    if (!result.isValid) {
      throw BackupValidationException(
        'Backup snapshot failed verification: '
        '${result.error ?? 'unknown error'}. '
        'The previous backup was left unchanged.',
      );
    }
  }

  Future<String?> _resolveLiveDatabaseKey() async {
    final resolver = databaseKeyResolver;
    if (resolver != null) return resolver();
    // Production default: the memoized startup resolution. It throws when the
    // live database is encrypted and its key cannot be proven, which fails the
    // snapshot safely instead of publishing an unverifiable artifact.
    return (await resolveDatabaseOpenPlan()).base64Key;
  }

  /// Conservative storage preflight. [includesContainer] is true when the
  /// operation will briefly hold both the snapshot and its encrypted
  /// container.
  ///
  /// `dart:io` exposes no reliable free-space API and adding one would require
  /// a new dependency (package:ffi for `statvfs`/`GetDiskFreeSpaceEx`), which
  /// M1.1 does not authorize. The default preflight therefore cannot observe
  /// free space and performs no rejection — a documented capability-aware
  /// fallback (M1.0 contract §10.7). Disk-full failures during writing remain
  /// safe: artifacts are staged under temporary names and the destination is
  /// replaced only after verification succeeds (see [publishArtifact]). When a
  /// host integration can supply free-space information, it plugs in through
  /// the [storagePreflight] constructor parameter without changing call sites.
  Future<void> _runStoragePreflight({required int sizeCopies}) async {
    final sourceBytes = await _liveDatabaseBytes();
    // Dart ints are 64-bit on every supported platform, so multiplying a
    // realistic database size cannot overflow.
    final required = sourceBytes * sizeCopies + _storageSlackBytes;
    final preflight = storagePreflight;
    if (preflight != null) {
      await preflight(required);
    }
  }

  /// Size of the live database file, 0 when it cannot be determined.
  Future<int> _liveDatabaseBytes() async {
    try {
      final dbFolder = await getApplicationDocumentsDirectory();
      final file = File(p.join(dbFolder.path, kDatabaseFileName));
      if (await file.exists()) {
        return await file.length();
      }
    } on Object {
      // Unknown source size; the injected preflight decides with what it has.
    }
    return 0;
  }

  /// Replaces [destination] with [artifact] — the caller MUST have verified
  /// the artifact first.
  ///
  /// Both files are expected in the same directory (same filesystem), which
  /// makes the final rename atomic on POSIX and Android. When the destination
  /// already exists it is moved aside first and restored if the swap fails,
  /// so a failed publication never destroys the previous backup.
  Future<void> publishArtifact(File artifact, File destination) async {
    if (!await artifact.exists()) {
      throw StateError('Nothing to publish: the staged artifact is missing.');
    }
    if (!await destination.exists()) {
      await artifact.rename(destination.path);
      return;
    }
    final previous = File('${destination.path}.prev-${_randomSuffix()}');
    await destination.rename(previous.path);
    try {
      await artifact.rename(destination.path);
    } on Object {
      // Put the previous backup back before reporting the failure.
      try {
        await previous.rename(destination.path);
      } on FileSystemException catch (_) {
        // Best effort: the moved-aside copy remains at [previous].
      }
      rethrow;
    }
    await _deleteQuietly(previous);
  }

  static Future<void> _deleteQuietly(File file) async {
    try {
      if (await file.exists()) {
        await file.delete();
      }
    } on FileSystemException catch (_) {
      // Best effort: cleanup must never mask the operation's real outcome.
    }
  }

  static String _randomSuffix() {
    final random = Random.secure();
    return List<int>.generate(
      8,
      (i) => random.nextInt(16),
    ).map((value) => value.toRadixString(16)).join();
  }

  static Future<String> _fileSha256(File file) async {
    final digest = await sha256.bind(file.openRead()).first;
    return digest.toString();
  }

  static Future<bool> _sameContentByHash(File a, File b) async {
    if (await a.length() != await b.length()) {
      return false;
    }
    return await _fileSha256(a) == await _fileSha256(b);
  }

  // -------------------------------------------------------------- encryption
  /// Encrypts [clearBytes] into the container format.
  static Future<Uint8List> encryptBytes(
    List<int> clearBytes,
    String passphrase, {
    int iterations = _defaultIterations,
  }) async {
    final salt = _randomBytes(_saltLength);
    final nonce = _cipher.newNonce();
    final key = await _kdf(
      iterations,
    ).deriveKey(secretKey: SecretKey(utf8.encode(passphrase)), nonce: salt);
    final box = await _cipher.encrypt(clearBytes, secretKey: key, nonce: nonce);

    final out = BytesBuilder();
    out.add(_containerMagic);
    out.addByte(_containerVersion);
    out.add(_uint32(iterations));
    out.add(salt);
    out.add(nonce);
    out.add(box.mac.bytes);
    out.add(box.cipherText);
    return out.toBytes();
  }

  /// Decrypts a container produced by [encryptBytes].
  ///
  /// Throws [FormatException] for a wrong passphrase, truncation or corruption.
  static Future<Uint8List> decryptBytes(
    List<int> container,
    String passphrase,
  ) async {
    if (container.length < _headerLength) {
      throw const FormatException('Backup file is truncated');
    }
    if (!_startsWith(container, _containerMagic)) {
      throw const FormatException('Not an encrypted Vittix backup');
    }

    var offset = _containerMagic.length;
    final version = container[offset];
    offset += 1;
    if (version != _containerVersion) {
      throw FormatException('Unsupported backup version $version');
    }
    final iterations = _readUint32(container, offset);
    offset += 4;
    final salt = container.sublist(offset, offset + _saltLength);
    offset += _saltLength;
    final nonce = container.sublist(offset, offset + _nonceLength);
    offset += _nonceLength;
    final mac = container.sublist(offset, offset + _macLength);
    offset += _macLength;
    final cipherText = container.sublist(offset);

    final key = await _kdf(
      iterations,
    ).deriveKey(secretKey: SecretKey(utf8.encode(passphrase)), nonce: salt);
    final box = SecretBox(cipherText, nonce: nonce, mac: Mac(mac));
    try {
      final clear = await _cipher.decrypt(box, secretKey: key);
      return Uint8List.fromList(clear);
    } on SecretBoxAuthenticationError {
      throw const FormatException('Wrong passphrase or corrupted backup');
    }
  }

  /// True when [bytes] start with the encrypted container magic.
  static bool isEncryptedBytes(List<int> bytes) =>
      _startsWith(bytes, _containerMagic);

  /// True when [file] looks like an encrypted Vittix backup container.
  static bool isEncryptedFile(File file) {
    if (!file.existsSync()) return false;
    RandomAccessFile? raf;
    try {
      raf = file.openSync();
      return _startsWith(raf.readSync(_containerMagic.length), _containerMagic);
    } on FileSystemException {
      // An unreadable file is simply not a container.
      return false;
    } finally {
      raf?.closeSync();
    }
  }

  /// Decrypts [container] to [targetPath], returning the plaintext file.
  static Future<File> decryptToFile(
    File container,
    String passphrase,
    String targetPath,
  ) async {
    final bytes = await container.readAsBytes();
    final clear = await decryptBytes(bytes, passphrase);
    final out = File(targetPath);
    await out.writeAsBytes(clear, flush: true);
    return out;
  }

  // -------------------------------------------------------------- validation
  /// Inspects [file] without modifying it.
  ///
  /// `VACUUM INTO` on a SQLCipher database produces an *encrypted* snapshot,
  /// so the old "must start with SQLite format 3" check rejected every real
  /// backup. A snapshot is now opened with [databaseKey] when it is encrypted,
  /// and passphrase containers are unwrapped with [passphrase] first.
  ///
  /// [currentSchemaVersion] is the schema version this build understands; a
  /// backup written by a newer build is rejected rather than half-read.
  static Future<BackupValidationResult> validate(
    File file, {
    required int currentSchemaVersion,
    String? databaseKey,
    String? passphrase,
  }) async {
    if (!await file.exists()) {
      return const BackupValidationResult(
        isValid: false,
        error: 'File not found',
      );
    }

    if (isEncryptedFile(file)) {
      if (passphrase == null || passphrase.isEmpty) {
        return const BackupValidationResult(
          isValid: false,
          error: 'Encrypted backup: a passphrase is required',
        );
      }
      File? scratch;
      try {
        final clear = await decryptBytes(await file.readAsBytes(), passphrase);
        scratch = File('${file.path}.validate.tmp');
        await scratch.writeAsBytes(clear, flush: true);
        return _validateDatabaseFile(
          scratch,
          currentSchemaVersion: currentSchemaVersion,
          databaseKey: databaseKey,
        );
      } on FormatException catch (error) {
        return BackupValidationResult(isValid: false, error: error.message);
      } on FileSystemException catch (error) {
        return BackupValidationResult(isValid: false, error: error.message);
      } finally {
        if (scratch != null) {
          try {
            if (await scratch.exists()) await scratch.delete();
          } on FileSystemException catch (_) {
            // Best effort: scratch validation files must not mask the result.
          }
        }
      }
    }

    return _validateDatabaseFile(
      file,
      currentSchemaVersion: currentSchemaVersion,
      databaseKey: databaseKey,
    );
  }

  static BackupValidationResult _validateDatabaseFile(
    File file, {
    required int currentSchemaVersion,
    String? databaseKey,
  }) {
    final header = _readHeader(file);
    if (header == null) {
      return const BackupValidationResult(
        isValid: false,
        error: 'File not found or unreadable',
      );
    }
    final plaintext = header.startsWith(_sqliteMagic);

    if (!plaintext && (databaseKey == null || databaseKey.isEmpty)) {
      return const BackupValidationResult(
        isValid: false,
        error:
            'Not a SQLite database, or an encrypted snapshot that requires '
            'the database key',
      );
    }

    Database? db;
    try {
      db = sqlite3.open(file.path, mode: OpenMode.readOnly);
      if (!plaintext) {
        db.execute(DatabaseEncryption.pragmaForKey(databaseKey!));
      }
      final integrity = db.select('PRAGMA integrity_check');
      final verdict = integrity.isEmpty
          ? null
          : integrity.first.values.first?.toString();
      if (verdict != 'ok') {
        return BackupValidationResult(
          isValid: false,
          error: 'Integrity check failed: ${verdict ?? 'no result'}',
        );
      }

      final versionRows = db.select('PRAGMA user_version');
      final version = versionRows.isEmpty
          ? 0
          : (versionRows.first.values.first as int? ?? 0);

      if (version > currentSchemaVersion) {
        return BackupValidationResult(
          isValid: false,
          error:
              'Backup is from a newer app version (schema $version > '
              '$currentSchemaVersion)',
          schemaVersion: version,
        );
      }

      return BackupValidationResult(isValid: true, schemaVersion: version);
    } on SqliteException catch (error) {
      return BackupValidationResult(
        isValid: false,
        error: plaintext
            ? error.message
            : 'Cannot open the encrypted backup with the supplied key '
                  '(${error.message})',
      );
    } finally {
      db?.dispose();
    }
  }

  // ----------------------------------------------------------------- restore
  /// Replaces the live database with [backupFile].
  ///
  /// M1.3: orchestration (format detection, candidate preparation, validation,
  /// SQLCipher conversion, staging, replacement, rollback and reopen proof)
  /// is delegated to the authoritative `RestoreCoordinator`. This entry point
  /// keeps its public signature and wires the coordinator with the v1
  /// decoders, validation and reopen proof implemented here.
  Future<void> restore(
    File backupFile, {
    required File liveDbFile,
    String? databaseKey,
    String? passphrase,
  }) async {
    await _coordinator.run(
      RestoreRequest(
        backupFile: backupFile,
        liveDbFile: liveDbFile,
        currentSchemaVersion: _db.schemaVersion,
        destinationDatabaseKey: databaseKey,
        containerPassphraseProvider: passphrase == null
            ? null
            : () async => passphrase,
        closeLiveDatabase: () => _db.close(),
        allowedFormats: RestoreCoordinator.allFormats,
      ),
    );
  }

  /// Reopen proof shared with the coordinator: opens the database (with the
  /// key when present) and checks its integrity. Public because the backup &
  /// recovery feature wires this same proof into its shared coordinator —
  /// a null key means the database is plaintext and must open as one; an
  /// empty key must never be sent as `PRAGMA key` (SQLCipher would then fail
  /// to read any database, plaintext or not).
  static Future<bool> opensAsDatabase(File file, String? databaseKey) async {
    Database? db;
    try {
      db = sqlite3.open(file.path, mode: OpenMode.readOnly);
      if (databaseKey != null && databaseKey.isNotEmpty) {
        db.execute(DatabaseEncryption.pragmaForKey(databaseKey));
      }
      final integrity = db.select('PRAGMA integrity_check');
      return integrity.isNotEmpty &&
          integrity.first.values.first?.toString() == 'ok';
    } on SqliteException {
      return false;
    } finally {
      db?.dispose();
    }
  }

  /// Builds the coordinator wired with this class's decoders, validation and
  /// reopen proof. Also used by `DatabaseRecoveryService` so startup recovery
  /// runs the exact same pipeline.
  static RestoreCoordinator createCoordinator() {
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
        reopenVerifier: BackupService.opensAsDatabase,
      ),
    );
  }

  // ------------------------------------------------------------------ helpers
  static List<int> _randomBytes(int count) {
    final random = Random.secure();
    return List<int>.generate(count, (_) => random.nextInt(256));
  }

  static List<int> _uint32(int value) => <int>[
    (value >> 24) & 0xFF,
    (value >> 16) & 0xFF,
    (value >> 8) & 0xFF,
    value & 0xFF,
  ];

  static int _readUint32(List<int> bytes, int offset) =>
      (bytes[offset] << 24) |
      (bytes[offset + 1] << 16) |
      (bytes[offset + 2] << 8) |
      bytes[offset + 3];

  static bool _startsWith(List<int> bytes, List<int> prefix) {
    if (bytes.length < prefix.length) return false;
    for (var i = 0; i < prefix.length; i++) {
      if (bytes[i] != prefix[i]) return false;
    }
    return true;
  }

  static String? _readHeader(File file) {
    RandomAccessFile? raf;
    try {
      raf = file.openSync();
      return String.fromCharCodes(raf.readSync(16));
    } on FileSystemException {
      // Callers treat a missing/unreadable header as "not a database".
      return null;
    } finally {
      raf?.closeSync();
    }
  }
}
