/// Shared fakes and stubs for the backup & recovery widget tests (M1.4A).
library;

///
/// Everything here is test-only: no real cryptography runs, no real files are
/// replaced, and no platform channels are touched. Production KDF parameters
/// are never weakened — these fakes bypass derivation entirely.

import 'dart:async';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
// Transitive platform-interface packages are imported only to install fakes
// in tests; they are not direct dependencies of the application.
// ignore: depend_on_referenced_packages
import 'package:path_provider_platform_interface/path_provider_platform_interface.dart';
// ignore: depend_on_referenced_packages
import 'package:share_plus_platform_interface/share_plus_platform_interface.dart'
    show SharePlatform, ShareParams, ShareResult, ShareResultStatus;
import 'package:vittix_wallet/core/database/app_database.dart';
import 'package:vittix_wallet/core/database/database_encryption.dart';
import 'package:vittix_wallet/core/database/database_provider.dart';
import 'package:vittix_wallet/core/services/backup_container.dart';
import 'package:vittix_wallet/core/services/backup_service.dart';
import 'package:vittix_wallet/core/services/restore_coordinator.dart';
import 'package:vittix_wallet/core/services/restore_validator.dart';
import 'package:vittix_wallet/features/backup_recovery/application/backup_recovery_controller.dart';
import 'package:vittix_wallet/features/backup_recovery/application/backup_recovery_providers.dart';
import 'package:vittix_wallet/features/backup_recovery/application/backup_recovery_state.dart';

// ---------------------------------------------------------------------------
// path_provider fake
// ---------------------------------------------------------------------------

/// Routes `getTemporaryDirectory()` / `getApplicationDocumentsDirectory()` to
/// per-test disposable directories.
class FakePathProviderPlatform extends PathProviderPlatform {
  FakePathProviderPlatform({
    required this.temporaryPath,
    required this.documentsPath,
  });

  final String temporaryPath;
  final String documentsPath;

  static void install({
    required Directory tempDir,
    required Directory docsDir,
  }) {
    PathProviderPlatform.instance = FakePathProviderPlatform(
      temporaryPath: tempDir.path,
      documentsPath: docsDir.path,
    );
  }

  @override
  Future<String?> getTemporaryPath() async => temporaryPath;

  @override
  Future<String?> getApplicationDocumentsPath() async => documentsPath;
}

// ---------------------------------------------------------------------------
// file_picker fake
// ---------------------------------------------------------------------------

/// Serves a canned [FilePickerResult], throws a canned error, or reports the
/// user cancelling the dialog (null result).
class FakeFilePicker extends FilePicker {
  FakeFilePicker({this.result, Object? Function()? error});

  /// Returned by [pickFiles]; `null` models the user cancelling.
  FilePickerResult? result;

  /// When non-null, thrown by [pickFiles] to model a platform picker failure.
  Object Function()? error;

  int pickCalls = 0;

  @override
  Future<FilePickerResult?> pickFiles({
    String? dialogTitle,
    String? initialDirectory,
    FileType type = FileType.any,
    List<String>? allowedExtensions,
    void Function(FilePickerStatus)? onFileLoading,
    bool allowCompression = true,
    int compressionQuality = 30,
    bool allowMultiple = false,
    bool withData = false,
    bool withReadStream = false,
    bool lockParentWindow = false,
    bool readSequential = false,
  }) async {
    pickCalls++;
    final failure = error;
    if (failure != null) throw failure();
    return result;
  }

  static FilePickerResult single(File file) {
    return FilePickerResult([
      PlatformFile(
        name: file.uri.pathSegments.last,
        size: file.lengthSync(),
        path: file.path,
      ),
    ]);
  }
}

// ---------------------------------------------------------------------------
// share_plus fake
// ---------------------------------------------------------------------------

/// Records share invocations; optionally fails them to model a share-sheet
/// error occurring after the encrypted artifact was already published.
class FakeSharePlatform extends SharePlatform {
  FakeSharePlatform({this.error});

  /// When non-null, thrown by [share].
  Object? error;

  final List<ShareParams> shareCalls = <ShareParams>[];

  @override
  Future<ShareResult> share(ShareParams params) async {
    shareCalls.add(params);
    final failure = error;
    if (failure != null) throw failure;
    return const ShareResult('shared', ShareResultStatus.success);
  }
}

// ---------------------------------------------------------------------------
// BackupService fake
// ---------------------------------------------------------------------------

/// Stands in for [BackupService] in controller-driven flows. Records every
/// create call — including the exact password — and either returns a canned
/// published file or throws the configured error.
class FakeBackupService extends BackupService {
  FakeBackupService(super.db);

  final List<CreateCall> createCalls = <CreateCall>[];

  /// File returned by [createPortableSnapshot]; created lazily by the caller
  /// so it can live in the test's temp directory.
  Future<File> Function(CreateCall call)? onCreate;

  /// Thrown by [createPortableSnapshot] when set.
  Object? createError;

  @override
  Future<File> createPortableSnapshot(
    String targetPath, {
    required String password,
    required String applicationVersion,
    BackupKdfParameters? kdfParameters,
  }) async {
    final call = CreateCall(
      targetPath: targetPath,
      password: password,
      applicationVersion: applicationVersion,
      kdfParameters: kdfParameters,
    );
    createCalls.add(call);
    final failure = createError;
    if (failure != null) throw failure;
    final producer = onCreate;
    if (producer != null) return producer(call);
    throw StateError('FakeBackupService: no onCreate configured');
  }
}

/// One recorded `createPortableSnapshot` invocation.
class CreateCall {
  const CreateCall({
    required this.targetPath,
    required this.password,
    required this.applicationVersion,
    required this.kdfParameters,
  });

  final String targetPath;
  final String password;
  final String applicationVersion;
  final BackupKdfParameters? kdfParameters;
}

// ---------------------------------------------------------------------------
// RestoreCoordinator fake
// ---------------------------------------------------------------------------

/// Stands in for the authoritative coordinator. Records each [RestoreRequest]
/// (including password providers, resolved eagerly for assertion) and applies
/// the configured [behavior].
class FakeRestoreCoordinator implements RestoreCoordinator {
  FakeRestoreCoordinator({this.behavior = _succeed, RestoreSupport? support})
    : support = support ?? _noSupport;

  @override
  final RestoreSupport support;

  @override
  String directoryOf(File file) => file.parent.path;

  /// Applied to each request; may throw [RestoreException],
  /// [BackupValidationException], etc. Defaults to a successful no-op.
  Future<void> Function(RestoreRequest request)? behavior;

  final List<RestoreRequest> runCalls = <RestoreRequest>[];
  final List<String> resolvedPasswords = <String>[];

  @override
  Future<RestoreOutcome> run(RestoreRequest request) async {
    runCalls.add(request);
    final pw = await request.portablePasswordProvider?.call();
    if (pw != null) resolvedPasswords.add(pw);
    await behavior?.call(request);
    return const RestoreOutcome(
      warnings: [],
      format: RestoreFormat.plainSnapshot,
      rollbackPerformed: false,
      rollbackVerified: false,
    );
  }

  static Future<void> _succeed(RestoreRequest request) async {}
}

const _noSupport = RestoreSupport(
  validateCandidate: _throwNotConfigured,
  financialValidator: _financialNotConfigured,
  isV1Container: _neverV1,
  decryptV1ToFile: _decryptNotConfigured,
  reopenVerifier: _reopenNotConfigured,
);

Future<void> _throwNotConfigured(
  File file, {
  required int currentSchemaVersion,
  String? databaseKey,
}) async {
  throw StateError('FakeRestoreCoordinator: validateCandidate not configured');
}

Future<DatabaseValidationResult> _financialNotConfigured(
  File file, {
  required int currentSchemaVersion,
  String? databaseKey,
}) async {
  throw StateError('FakeRestoreCoordinator: financialValidator not configured');
}

bool _neverV1(File file) => false;

Future<File> _decryptNotConfigured(
  File container,
  String passphrase,
  String targetPath,
) async {
  throw StateError('FakeRestoreCoordinator: decryptV1ToFile not configured');
}

Future<bool> _reopenNotConfigured(File file, String? databaseKey) async {
  throw StateError('FakeRestoreCoordinator: reopenVerifier not configured');
}

// ---------------------------------------------------------------------------
// BackupRecoveryController stub
// ---------------------------------------------------------------------------

/// Controller stub for UI-state tests. Delegates to the recorded outcomes so
/// tests can drive every [RestoreResult]/[VerifyResult] variant the screen
/// must render — including `RollbackRecovered`/`RollbackFailed`, which the
/// production controller currently maps onto `RestoreFailure` (see report).
class StubBackupRecoveryController extends BackupRecoveryController {
  StubBackupRecoveryController({
    required super.backupService,
    required super.restoreCoordinator,
  });

  final List<RestoreInvocation> restoreCalls = <RestoreInvocation>[];
  final List<VerifyInvocation> verifyCalls = <VerifyInvocation>[];

  /// Outcome returned by [restoreFromBackup]; a throw is propagated.
  FutureOr<RestoreResult> Function(RestoreInvocation call)? restoreOutcome;

  /// Outcome returned by [verifyBackup]; a throw is propagated.
  FutureOr<VerifyResult> Function(VerifyInvocation call)? verifyOutcome;

  @override
  Future<RestoreResult> restoreFromBackup({
    required File backupFile,
    required File liveDbFile,
    String? password,
    required String? destinationKey,
    required int currentSchemaVersion,
  }) async {
    final call = RestoreInvocation(
      backupFile: backupFile,
      liveDbFile: liveDbFile,
      password: password,
      destinationKey: destinationKey,
      currentSchemaVersion: currentSchemaVersion,
    );
    restoreCalls.add(call);
    final outcome = restoreOutcome;
    if (outcome != null) return await outcome(call);
    return const RestoreSuccess();
  }

  @override
  Future<VerifyResult> verifyBackup({
    required File backupFile,
    String? password,
    required int currentSchemaVersion,
  }) async {
    final call = VerifyInvocation(
      backupFile: backupFile,
      password: password,
      currentSchemaVersion: currentSchemaVersion,
    );
    verifyCalls.add(call);
    final outcome = verifyOutcome;
    if (outcome != null) return await outcome(call);
    return VerifySuccess(
      'VITTIXENC2',
      currentSchemaVersion,
      BackupManifest.payloadTypeSqlite,
      '2026-11-11T09:41:00.000Z',
      const [],
    );
  }
}

/// One recorded restore invocation from the UI.
class RestoreInvocation {
  const RestoreInvocation({
    required this.backupFile,
    required this.liveDbFile,
    required this.password,
    required this.destinationKey,
    required this.currentSchemaVersion,
  });

  final File backupFile;
  final File liveDbFile;
  final String? password;
  final String? destinationKey;
  final int currentSchemaVersion;
}

/// One recorded verify invocation from the UI.
class VerifyInvocation {
  const VerifyInvocation({
    required this.backupFile,
    required this.password,
    required this.currentSchemaVersion,
  });

  final File backupFile;
  final String? password;
  final int currentSchemaVersion;
}

// ---------------------------------------------------------------------------
// Provider wiring helpers
// ---------------------------------------------------------------------------

/// Standard Riverpod overrides: an in-memory (never opened) database, an
/// always-encrypted open plan, and a stub controller over test fakes.
List<Override> backupFeatureOverrides({
  required FakeBackupService backupService,
  required RestoreCoordinator restoreCoordinator,
}) {
  return [
    databaseProvider.overrideWith(
      (ref) => AppDatabase.forTesting(NativeDatabase.memory()),
    ),
    databaseOpenPlanProvider.overrideWith(
      (ref) => const DatabaseOpenPlan.encrypted('dGVzdC1rZXk='),
    ),
    backupRecoveryControllerProvider.overrideWith(
      (ref) => StubBackupRecoveryController(
        backupService: backupService,
        restoreCoordinator: restoreCoordinator,
      ),
    ),
  ];
}

/// Common database-only overrides for screens that do not drive restores.
List<Override> databaseOnlyOverrides() {
  return [
    databaseProvider.overrideWith(
      (ref) => AppDatabase.forTesting(NativeDatabase.memory()),
    ),
    databaseOpenPlanProvider.overrideWith(
      (ref) => const DatabaseOpenPlan.encrypted('dGVzdC1rZXk='),
    ),
  ];
}
