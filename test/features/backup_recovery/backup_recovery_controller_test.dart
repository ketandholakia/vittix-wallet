/// Controller and provider lifecycle tests for the backup & recovery feature
/// (M1.4A Step F).
library;

///
/// Covers:
/// 1. The shared [RestoreCoordinator] wiring: requests carry the exact
///    password (byte-exact, via provider), key and schema version; failures
///    surface as typed [RestoreResult]s.
/// 2. The shared concurrency authority: a second overlapping restore is
///    rejected by the coordinator's process-wide guard (no second lock).
/// 3. Verification safety with the REAL controller on a REAL (lightweight-KDF)
///    container: the live database is never replaced, the coordinator is
///    never invoked, and the temporary candidate is cleaned up.
/// 4. Provider lifecycle at the screen boundary: successful restoration
///    invalidates the database providers; rollback outcomes do not.
///
/// Test-only KDF note: containers here use a lightweight Argon2id
/// configuration (8 MiB, 1 iteration) because only codec/validator wiring is
/// under test — the same approach as `backup_container_test.dart`. Production
/// KDF parameters are exercised separately by the production-parameter tests
/// and are never changed.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:file_picker/file_picker.dart' show FilePicker;
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:sqlite3/sqlite3.dart' as sqlite3;
import 'package:vittix_wallet/core/database/app_database.dart'
    hide Transaction, Category, Account, TransactionType, AccountType;
import 'package:vittix_wallet/core/database/database_provider.dart';
import 'package:vittix_wallet/core/services/backup_container.dart';
import 'package:vittix_wallet/core/services/restore_coordinator.dart';
import 'package:vittix_wallet/core/services/restore_validator.dart';
import 'package:vittix_wallet/features/backup_recovery/application/backup_recovery_controller.dart';
import 'package:vittix_wallet/features/backup_recovery/application/backup_recovery_providers.dart';
import 'package:vittix_wallet/features/backup_recovery/application/backup_recovery_state.dart';
import 'package:vittix_wallet/features/backup_recovery/presentation/restore_backup_screen.dart';

import 'test_fakes.dart';

void main() {
  late Directory dir;
  late Directory docsDir;

  setUpAll(() async {
    dir = await Directory.systemTemp.createTemp('vittix_controller');
    docsDir = await Directory.systemTemp.createTemp('vittix_controller_docs');
    FakePathProviderPlatform.install(tempDir: dir, docsDir: docsDir);
  });

  /// Lightweight test KDF: container parameters are inputs, so wiring tests
  /// do not need the provisional 64 MiB production defaults.
  const kdfLight = BackupKdfParameters.argon2id(
    parallelism: 1,
    memoryKib: 8192,
    iterations: 1,
  );

  AppDatabase openDb(String name) =>
      AppDatabase.forTesting(NativeDatabase(File(p.join(dir.path, name))));

  Future<File> makeCandidateDatabase(String name) async {
    final db = openDb(name);
    await db.into(db.wallets).insert(const WalletsCompanion(name: Value('w')));
    await db
        .into(db.walletMembers)
        .insert(
          WalletMembersCompanion.insert(
            walletId: 1,
            accountId: 1,
            role: WalletRole.owner,
          ),
        );
    await db.close();
    return File(p.join(dir.path, name));
  }

  Future<File> makeContainer({
    required String fileName,
    required File payloadDb,
    String password = 'test-pass',
    int schemaVersion = kCurrentSchemaVersion,
  }) async {
    final payload = await payloadDb.readAsBytes();
    final bytes = await BackupContainerCodec.encode(
      password: password,
      kdfParameters: kdfLight,
      manifest: BackupManifest(
        createdAtUtc: '2026-11-11T09:41:00.000Z',
        applicationVersion: '1.0.0+1',
        databaseSchemaVersion: schemaVersion,
        payloadType: BackupManifest.payloadTypeSqlite,
        payloadSize: payload.length,
        payloadSha256: await BackupContainerCodec.sha256Hex(payload),
        kdfParameters: kdfLight,
      ),
      payload: payload,
    );
    final file = File(p.join(dir.path, fileName));
    await file.writeAsBytes(bytes, flush: true);
    return file;
  }

  group('controller → coordinator wiring', () {
    test(
      'portable V2 restore delegates to the shared coordinator once',
      () async {
        final backupService = FakeBackupService(openDb('wiring.db'));
        final coordinator = FakeRestoreCoordinator();
        final controller = BackupRecoveryController(
          backupService: backupService,
          restoreCoordinator: coordinator,
        );

        final backupFile = await makeContainer(
          fileName: 'wiring.enc',
          payloadDb: await makeCandidateDatabase('wiring-payload.db'),
        );
        final liveDbFile = File(p.join(docsDir.path, kDatabaseFileName));
        final password = r'  IDENTITY-KEEP på$$ 🔐  ';

        final result = await controller.restoreFromBackup(
          backupFile: backupFile,
          liveDbFile: liveDbFile,
          password: password,
          destinationKey: 'dGVzdC1rZXk=',
          currentSchemaVersion: kCurrentSchemaVersion,
        );

        expect(result, isA<RestoreSuccess>());
        expect(coordinator.runCalls, hasLength(1));
        final request = coordinator.runCalls.single;
        expect(request.backupFile.path, backupFile.path);
        expect(request.liveDbFile.path, liveDbFile.path);
        expect(request.currentSchemaVersion, kCurrentSchemaVersion);
        expect(request.destinationDatabaseKey, 'dGVzdC1rZXk=');
        expect(request.allowedFormats, RestoreCoordinator.allFormats);
        expect(await request.portablePasswordProvider!(), password);
        expect(await request.containerPassphraseProvider!(), password);
        expect(coordinator.resolvedPasswords.single, password);
      },
    );

    test(
      'coordinator failures surface as RestoreFailure with the message',
      () async {
        final coordinator = FakeRestoreCoordinator(
          behavior: (request) => throw RestoreException(
            RestoreStage.reopening,
            'Reopened database failed the integrity check',
          ),
        );
        final controller = BackupRecoveryController(
          backupService: FakeBackupService(openDb('fail.db')),
          restoreCoordinator: coordinator,
        );

        final backupFile = await makeContainer(
          fileName: 'fail.enc',
          payloadDb: await makeCandidateDatabase('fail-payload.db'),
        );
        final result = await controller.restoreFromBackup(
          backupFile: backupFile,
          liveDbFile: File(p.join(docsDir.path, kDatabaseFileName)),
          password: 'pw',
          destinationKey: 'dGVzdC1rZXk=',
          currentSchemaVersion: kCurrentSchemaVersion,
        );

        expect(result, isA<RestoreFailure>());
        expect(
          (result as RestoreFailure).message,
          'Reopened database failed the integrity check',
        );
      },
    );

    test('backup validation failures surface as RestoreFailure', () async {
      final coordinator = FakeRestoreCoordinator(
        behavior: (request) =>
            throw const BackupValidationException('Candidate rejected'),
      );
      final controller = BackupRecoveryController(
        backupService: FakeBackupService(openDb('val.db')),
        restoreCoordinator: coordinator,
      );

      final backupFile = await makeContainer(
        fileName: 'val.enc',
        payloadDb: await makeCandidateDatabase('val-payload.db'),
      );
      final result = await controller.restoreFromBackup(
        backupFile: backupFile,
        liveDbFile: File(p.join(docsDir.path, kDatabaseFileName)),
        password: 'pw',
        destinationKey: 'dGVzdC1rZXk=',
        currentSchemaVersion: kCurrentSchemaVersion,
      );

      expect(result, isA<RestoreFailure>());
      expect((result as RestoreFailure).message, 'Candidate rejected');
    });
  });

  group('shared concurrency authority', () {
    test(
      'a second overlapping restore is rejected — no second lock exists',
      () async {
        final coordinator = const RestoreCoordinator(support: _minimalSupport);
        final gate = Completer<void>();
        final backupFile = await makeContainer(
          fileName: 'guard.enc',
          payloadDb: await makeCandidateDatabase('guard-payload.db'),
        );

        Future<void> neverWaiting() async {}
        final first = coordinator.run(
          RestoreRequest(
            backupFile: backupFile,
            liveDbFile: File(p.join(docsDir.path, kDatabaseFileName)),
            currentSchemaVersion: kCurrentSchemaVersion,
            destinationDatabaseKey: null,
            portablePasswordProvider: () => gate.future.then((_) => 'pw'),
            allowedFormats: RestoreCoordinator.allFormats,
          ),
        );

        // Give the first run a chance to take the guard.
        await neverWaiting();
        await Future<void>.delayed(Duration.zero);

        await expectLater(
          coordinator.run(
            RestoreRequest(
              backupFile: backupFile,
              liveDbFile: File(p.join(docsDir.path, kDatabaseFileName)),
              currentSchemaVersion: kCurrentSchemaVersion,
              destinationDatabaseKey: null,
              portablePasswordProvider: () async => 'pw',
              allowedFormats: RestoreCoordinator.allFormats,
            ),
          ),
          throwsA(
            isA<RestoreException>().having(
              (e) => e.message,
              'message',
              'A database restore is already in progress.',
            ),
          ),
        );

        gate.complete();
        // The first run then fails decoding (gate password ≠ container
        // password); its exact failure type is irrelevant to the guard.
        await expectLater(first, throwsA(anything));
      },
    );
  });

  group('verifyBackup never touches the live database', () {
    test(
      'valid container verifies without coordinator or live-DB changes',
      () async {
        final liveDb = File(p.join(docsDir.path, kDatabaseFileName));
        await liveDb.writeAsBytes(utf8.encode('live-database-bytes'));
        final liveHash = await BackupContainerCodec.sha256Hex(
          await liveDb.readAsBytes(),
        );

        final coordinator = FakeRestoreCoordinator();
        final controller = BackupRecoveryController(
          backupService: FakeBackupService(openDb('verify.db')),
          restoreCoordinator: coordinator,
        );

        final payloadDb = await makeCandidateDatabase('verify-payload.db');
        final container = await makeContainer(
          fileName: 'verify.enc',
          payloadDb: payloadDb,
          password: 'verify-pass',
        );

        final result = await controller.verifyBackup(
          backupFile: container,
          password: 'verify-pass',
          currentSchemaVersion: kCurrentSchemaVersion,
        );

        expect(result, isA<VerifySuccess>());
        final success = result as VerifySuccess;
        expect(success.format, 'VITTIXENC2');
        expect(success.schemaVersion, kCurrentSchemaVersion);
        expect(success.payloadType, BackupManifest.payloadTypeSqlite);
        expect(success.warningMessages, isEmpty);

        // The live database file was not read for replacement, not modified,
        // and no replacement path was invoked.
        expect(coordinator.runCalls, isEmpty);
        expect(
          await BackupContainerCodec.sha256Hex(await liveDb.readAsBytes()),
          liveHash,
        );
        expect(liveDb.readAsStringSync(), 'live-database-bytes');

        // The temporary verification candidate was cleaned up.
        final leftovers = dir
            .listSync()
            .whereType<File>()
            .where((f) => f.path.endsWith('.verify.tmp'))
            .toList();
        expect(leftovers, isEmpty);
      },
    );

    test('wrong password is rejected', () async {
      final controller = BackupRecoveryController(
        backupService: FakeBackupService(openDb('wrongpw.db')),
        restoreCoordinator: FakeRestoreCoordinator(),
      );
      final payloadDb = await makeCandidateDatabase('wrongpw-payload.db');
      final container = await makeContainer(
        fileName: 'wrongpw.enc',
        payloadDb: payloadDb,
        password: 'verify-pass',
      );

      final result = await controller.verifyBackup(
        backupFile: container,
        password: 'wrong',
        currentSchemaVersion: kCurrentSchemaVersion,
      );

      expect(result, isA<VerifyFailure>());
    });

    test('corrupt container is rejected', () async {
      final controller = BackupRecoveryController(
        backupService: FakeBackupService(openDb('corrupt.db')),
        restoreCoordinator: FakeRestoreCoordinator(),
      );
      final payloadDb = await makeCandidateDatabase('corrupt-payload.db');
      final container = await makeContainer(
        fileName: 'corrupt.enc',
        payloadDb: payloadDb,
      );
      final bytes = await container.readAsBytes();
      bytes[bytes.length - 1] ^= 0xFF; // flip a MAC byte
      await container.writeAsBytes(bytes, flush: true);

      final result = await controller.verifyBackup(
        backupFile: container,
        password: 'test-pass',
        currentSchemaVersion: kCurrentSchemaVersion,
      );

      expect(result, isA<VerifyFailure>());
    });

    test('newer schema version is rejected', () async {
      final controller = BackupRecoveryController(
        backupService: FakeBackupService(openDb('schema.db')),
        restoreCoordinator: FakeRestoreCoordinator(),
      );
      // The basic-validation schema guard reads the payload database's
      // `user_version`, so the payload itself must carry the future version.
      final payloadDb = await makeCandidateDatabase('schema-payload.db');
      final raw = sqlite3.sqlite3.open(payloadDb.path);
      raw.execute('PRAGMA user_version = ${kCurrentSchemaVersion + 5}');
      raw.dispose();
      final container = await makeContainer(
        fileName: 'schema.enc',
        payloadDb: payloadDb,
      );

      final result = await controller.verifyBackup(
        backupFile: container,
        password: 'test-pass',
        currentSchemaVersion: kCurrentSchemaVersion,
      );

      expect(result, isA<VerifyFailure>());
    });
  });

  group('provider lifecycle at the screen boundary', () {
    Future<void> pumpRestoreFlow(
      WidgetTester tester, {
      required RestoreResult outcome,
      required void Function(ProviderContainer container) onReady,
    }) async {
      final fakeBackupService = FakeBackupService(
        AppDatabase.forTesting(NativeDatabase.memory()),
      );
      final controller = StubBackupRecoveryController(
        backupService: fakeBackupService,
        restoreCoordinator: FakeRestoreCoordinator(),
      );
      controller.restoreOutcome = (_) => outcome;

      late ProviderContainer captured;
      await tester.pumpWidget(
        ProviderScope(
          overrides: [
            ...databaseOnlyOverrides(),
            backupRecoveryControllerProvider.overrideWithValue(controller),
          ],
          child: const MaterialApp(home: RestoreBackupScreen()),
        ),
      );
      await tester.pumpAndSettle();
      captured = ProviderScope.containerOf(
        tester.element(find.byType(RestoreBackupScreen)),
      );
      onReady(captured);
    }

    testWidgets('successful restore invalidates the database providers', (
      tester,
    ) async {
      var databaseInvalidated = false;
      var openPlanInvalidated = false;

      await pumpRestoreFlow(
        tester,
        outcome: const RestoreSuccess(),
        onReady: (container) {
          container.listen(
            databaseProvider,
            (_, _) => databaseInvalidated = true,
          );
          container.listen(
            databaseOpenPlanProvider,
            (_, _) => openPlanInvalidated = true,
          );
        },
      );

      final fakePicker = FakeFilePicker();
      FilePicker.platform = fakePicker;

      final v2 = File(p.join(dir.path, 'lifecycle.enc'));
      v2.writeAsBytesSync(utf8.encode('VITTIXENC2') + List.filled(16, 9));
      fakePicker.result = FakeFilePicker.single(v2);
      await tester.tap(find.text('Select backup file'));
      for (
        var i = 0;
        i < 50 && find.text('Backup passphrase').evaluate().isEmpty;
        i++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump();
      }
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).first, 'pw');
      await tester.tap(find.text('Continue'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pump(const Duration(milliseconds: 300));
      // Flush the screen's post-success timers so teardown has none pending.
      await tester.pump(const Duration(seconds: 2));
      await tester.pumpAndSettle();

      expect(databaseInvalidated, isTrue);
      expect(openPlanInvalidated, isTrue);
    });

    testWidgets('rollback outcome does not invalidate the database providers', (
      tester,
    ) async {
      var databaseInvalidated = false;

      await pumpRestoreFlow(
        tester,
        outcome: const RollbackRecovered(),
        onReady: (container) {
          container.listen(
            databaseProvider,
            (_, _) => databaseInvalidated = true,
          );
        },
      );

      final fakePicker = FakeFilePicker();
      FilePicker.platform = fakePicker;

      final v2 = File(p.join(dir.path, 'lifecycle2.enc'));
      v2.writeAsBytesSync(utf8.encode('VITTIXENC2') + List.filled(16, 9));
      fakePicker.result = FakeFilePicker.single(v2);
      await tester.tap(find.text('Select backup file'));
      for (
        var i = 0;
        i < 50 && find.text('Backup passphrase').evaluate().isEmpty;
        i++
      ) {
        await tester.runAsync(
          () => Future<void>.delayed(const Duration(milliseconds: 20)),
        );
        await tester.pump();
      }
      await tester.pumpAndSettle();

      await tester.enterText(find.byType(TextField).first, 'pw');
      await tester.tap(find.text('Continue'));
      await tester.pump();
      await tester.pump(const Duration(milliseconds: 400));
      await tester.pumpAndSettle();

      expect(
        find.textContaining('previous wallet was safely recovered'),
        findsOneWidget,
      );
      // No provider refresh may fake a successful replacement.
      expect(databaseInvalidated, isFalse);
    });
  });
}

/// Minimal support for concurrency-guard tests: the guard is taken at `run()`
/// entry, before any support function is consulted.
const _minimalSupport = RestoreSupport(
  validateCandidate: _guardValidate,
  financialValidator: _guardFinancial,
  isV1Container: _guardNeverV1,
  decryptV1ToFile: _guardDecrypt,
  reopenVerifier: _guardReopen,
);

Future<void> _guardValidate(
  File file, {
  required int currentSchemaVersion,
  String? databaseKey,
}) async {}

Future<DatabaseValidationResult> _guardFinancial(
  File file, {
  required int currentSchemaVersion,
  String? databaseKey,
}) async {
  throw UnimplementedError();
}

bool _guardNeverV1(File file) => false;

Future<File> _guardDecrypt(
  File container,
  String passphrase,
  String targetPath,
) async {
  throw UnimplementedError();
}

Future<bool> _guardReopen(File file, String? databaseKey) async => true;
