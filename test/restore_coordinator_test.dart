import 'dart:async';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/services.dart';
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
import 'package:vittix_wallet/core/database/database_encryption.dart';
import 'package:vittix_wallet/core/services/backup_container.dart';
import 'package:vittix_wallet/core/services/backup_service.dart';
import 'package:vittix_wallet/core/services/database_recovery_service.dart';
import 'package:vittix_wallet/core/services/restore_coordinator.dart';
import 'package:vittix_wallet/core/services/restore_validator.dart';
import 'package:vittix_wallet/features/security/data/secure_key_value_store.dart';

/// Tests for the authoritative restore coordinator (M1.3).
void main() {
  late Directory dir;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('vittix_restore_coordinator');
  });

  tearDown(() async {
    if (await dir.exists()) {
      await dir.delete(recursive: true);
    }
  });

  const coordinator = RestoreCoordinator(support: _stubSupport);

  AppDatabase openLive(String name) {
    return AppDatabase.forTesting(NativeDatabase(File(p.join(dir.path, name))));
  }

  Future<File> makeLiveDatabase(String name, String walletName) async {
    final db = openLive(name);
    await db.into(db.wallets).insert(WalletsCompanion(name: Value(walletName)));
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

  test('v1 container restore replaces the live database', () async {
    // Candidate database with a distinctive wallet and its owner member.
    final candidateDb = AppDatabase.forTesting(
      NativeDatabase(File(p.join(dir.path, 'candidate.sqlite'))),
    );
    await candidateDb
        .into(candidateDb.wallets)
        .insert(const WalletsCompanion(name: Value('From Backup')));
    await candidateDb
        .into(candidateDb.walletMembers)
        .insert(
          WalletMembersCompanion.insert(
            walletId: 1,
            accountId: 1,
            role: WalletRole.owner,
          ),
        );
    final candidateFile = File(p.join(dir.path, 'candidate.sqlite'));
    final candidateBytes = await candidateFile.readAsBytes();
    await candidateDb.close();

    final container = await BackupService.encryptBytes(
      candidateBytes,
      'v1 passphrase',
    );
    final containerFile = File(p.join(dir.path, 'backup.db.enc'))
      ..writeAsBytesSync(container);

    final liveFile = await makeLiveDatabase('live.sqlite', 'Old Wallet');
    var closeCalls = 0;
    final outcome = await coordinator.run(
      RestoreRequest(
        backupFile: containerFile,
        liveDbFile: liveFile,
        currentSchemaVersion: kCurrentSchemaVersion,
        destinationDatabaseKey: null,
        containerPassphraseProvider: () async => 'v1 passphrase',
        closeLiveDatabase: () async => closeCalls++,
        allowedFormats: RestoreCoordinator.allFormats,
      ),
    );

    expect(outcome.success, isTrue);
    expect(outcome.format, RestoreFormat.vittixenc1DeviceBound);
    expect(closeCalls, 1);
    expect(await liveFile.exists(), isTrue);
    // .bak retained as the last-known-good copy.
    expect(File('${liveFile.path}.bak').existsSync(), isTrue);

    final reopened = AppDatabase.forTesting(NativeDatabase(liveFile));
    final wallets = await reopened.select(reopened.wallets).get();
    await reopened.close();
    expect(wallets.map((w) => w.name), contains('From Backup'));
  });

  test(
    'successful plain restore preserves the source and its sidecar',
    () async {
      final source = await makeLiveDatabase('source.sqlite', 'From Backup');
      final bytes = await source.readAsBytes();
      final sidecar = File('${source.path}.premigration.bak');
      await sidecar.writeAsString('user-owned sidecar');
      final live = await makeLiveDatabase('live.sqlite', 'Old');
      final outcome = await coordinator.run(
        RestoreRequest(
          backupFile: source,
          liveDbFile: live,
          currentSchemaVersion: kCurrentSchemaVersion,
          allowedFormats: RestoreCoordinator.allFormats,
        ),
      );
      expect(outcome.success, isTrue);
      expect(outcome.format, RestoreFormat.plainSnapshot);
      expect(await source.exists(), isTrue);
      expect(await source.readAsBytes(), bytes);
      expect(await sidecar.readAsString(), 'user-owned sidecar');
      final reopened = AppDatabase.forTesting(NativeDatabase(live));
      final wallets = await reopened.select(reopened.wallets).get();
      await reopened.close();
      expect(wallets.map((w) => w.name), contains('From Backup'));
    },
  );

  for (final reopenSucceeds in [true, false]) {
    test('rollback-file source is rejected before any replacement '
        '(reopen succeeds: $reopenSucceeds)', () async {
      final live = await makeLiveDatabase('live.sqlite', 'Old');
      final source = await makeLiveDatabase('live.sqlite.bak', 'Backup');
      final liveBytes = await live.readAsBytes();
      final sourceBytes = await source.readAsBytes();
      final filesBefore = dir.listSync().map((f) => f.path).toSet();
      var closeCalls = 0;
      var reopenCalls = 0;
      final restoring = RestoreCoordinator.supportWithReopenVerifier(
        baseSupport: _stubSupport,
        reopenVerifier: (_, _) async {
          reopenCalls++;
          return reopenSucceeds;
        },
      );

      await expectLater(
        restoring.run(
          RestoreRequest(
            backupFile: source,
            liveDbFile: live,
            currentSchemaVersion: kCurrentSchemaVersion,
            allowedFormats: RestoreCoordinator.allFormats,
            closeLiveDatabase: () async => closeCalls++,
          ),
        ),
        throwsA(
          isA<BackupValidationException>().having(
            (e) => e.message,
            'message',
            contains('Copy it to another location'),
          ),
        ),
      );
      expect(closeCalls, 0);
      expect(reopenCalls, 0);
      expect(await live.readAsBytes(), liveBytes);
      expect(await source.readAsBytes(), sourceBytes);
      expect(dir.listSync().map((f) => f.path).toSet(), filesBefore);
    });
  }

  test(
    'rollback-file source is preserved when the live database is absent',
    () async {
      final source = await makeLiveDatabase('live.sqlite.bak', 'Backup');
      final sourceBytes = await source.readAsBytes();
      final live = File(p.join(dir.path, 'live.sqlite'));
      final outcome = await coordinator.run(
        RestoreRequest(
          backupFile: source,
          liveDbFile: live,
          currentSchemaVersion: kCurrentSchemaVersion,
          allowedFormats: RestoreCoordinator.allFormats,
        ),
      );
      expect(outcome.success, isTrue);
      expect(await source.readAsBytes(), sourceBytes);
      expect(await live.readAsBytes(), sourceBytes);
    },
  );

  test('portable VITTIXENC2 restore converts and replaces', () async {
    final candidateDb = AppDatabase.forTesting(
      NativeDatabase(File(p.join(dir.path, 'candidate.sqlite'))),
    );
    await candidateDb
        .into(candidateDb.wallets)
        .insert(const WalletsCompanion(name: Value('Portable')));
    await candidateDb
        .into(candidateDb.walletMembers)
        .insert(
          WalletMembersCompanion.insert(
            walletId: 1,
            accountId: 1,
            role: WalletRole.owner,
          ),
        );
    final candidateFile = File(p.join(dir.path, 'candidate.sqlite'));
    final payload = await candidateFile.readAsBytes();
    await candidateDb.close();

    final container = await BackupContainerCodec.encode(
      password: 'portable pw',
      kdfParameters: BackupKdfParameters.fallbackPbkdf2,
      manifest: BackupManifest(
        createdAtUtc: '2026-11-11T09:41:00.000Z',
        applicationVersion: '1.0.0+1',
        databaseSchemaVersion: kCurrentSchemaVersion,
        payloadType: BackupManifest.payloadTypeSqlite,
        payloadSize: payload.length,
        payloadSha256: await BackupContainerCodec.sha256Hex(payload),
        kdfParameters: BackupKdfParameters.fallbackPbkdf2,
      ),
      payload: payload,
    );
    final containerFile = File(p.join(dir.path, 'portable.db.enc'))
      ..writeAsBytesSync(container);

    final liveFile = await makeLiveDatabase('live.sqlite', 'Old Wallet');
    var conversions = 0;
    final outcome = await coordinator.run(
      RestoreRequest(
        backupFile: containerFile,
        liveDbFile: liveFile,
        currentSchemaVersion: kCurrentSchemaVersion,
        destinationDatabaseKey: 'device-b-key',
        portablePasswordProvider: () async => 'portable pw',
        closeLiveDatabase: () async {},
        allowedFormats: RestoreCoordinator.allFormats,
        sqlcipherMigrator:
            ({required File file, required String base64Key}) async {
              conversions++;
              return true;
            },
      ),
    );

    expect(outcome.success, isTrue);
    expect(outcome.format, RestoreFormat.vittixenc2Portable);
    expect(conversions, 1);
    final reopened = AppDatabase.forTesting(NativeDatabase(liveFile));
    final wallets = await reopened.select(reopened.wallets).get();
    await reopened.close();
    expect(wallets.map((w) => w.name), contains('Portable'));
  });

  test(
    'device-bound VITTIXENC2 payload is rejected under portable policy',
    () async {
      final payload = Uint8List.fromList(List.generate(256, (i) => i % 256));
      final container = await BackupContainerCodec.encode(
        password: 'pw',
        kdfParameters: BackupKdfParameters.fallbackPbkdf2,
        manifest: BackupManifest(
          createdAtUtc: '2026-11-11T09:41:00.000Z',
          applicationVersion: '1.0.0+1',
          databaseSchemaVersion: kCurrentSchemaVersion,
          payloadType: BackupManifest.payloadTypeSqlcipher,
          payloadSize: payload.length,
          payloadSha256: await BackupContainerCodec.sha256Hex(payload),
          kdfParameters: BackupKdfParameters.fallbackPbkdf2,
        ),
        payload: payload,
      );
      final containerFile = File(p.join(dir.path, 'device.db.enc'))
        ..writeAsBytesSync(container);
      final liveFile = await makeLiveDatabase('live.sqlite', 'Old');

      await expectLater(
        coordinator.run(
          RestoreRequest(
            backupFile: containerFile,
            liveDbFile: liveFile,
            currentSchemaVersion: kCurrentSchemaVersion,
            destinationDatabaseKey: 'device-b-key',
            portablePasswordProvider: () async => 'pw',
            allowedFormats: RestoreCoordinator.portableV2Only,
          ),
        ),
        throwsA(
          isA<BackupContainerException>().having(
            (e) => e.message,
            'message',
            contains('device-bound'),
          ),
        ),
      );
    },
  );

  test('VITTIXENC1 under portable-only policy is rejected', () async {
    final container = await BackupService.encryptBytes(
      List<int>.filled(64, 7),
      'legacy',
    );
    final containerFile = File(p.join(dir.path, 'v1.db.enc'))
      ..writeAsBytesSync(container);
    final liveFile = await makeLiveDatabase('live.sqlite', 'Old');

    await expectLater(
      coordinator.run(
        RestoreRequest(
          backupFile: containerFile,
          liveDbFile: liveFile,
          currentSchemaVersion: kCurrentSchemaVersion,
          destinationDatabaseKey: null,
          containerPassphraseProvider: () async => 'legacy',
          allowedFormats: RestoreCoordinator.portableV2Only,
        ),
      ),
      throwsA(
        isA<BackupContainerException>().having(
          (e) => e.message,
          'message',
          'Not a Vittix portable backup.',
        ),
      ),
    );
  });

  test('junk file is rejected', () async {
    final junk = File(p.join(dir.path, 'junk.db'))
      ..writeAsStringSync('definitely not a database' * 10);
    final sourceBytes = await junk.readAsBytes();
    final liveFile = await makeLiveDatabase('live.sqlite', 'Old');

    await expectLater(
      coordinator.run(
        RestoreRequest(
          backupFile: junk,
          liveDbFile: liveFile,
          currentSchemaVersion: kCurrentSchemaVersion,
          destinationDatabaseKey: null,
          allowedFormats: RestoreCoordinator.allFormats,
        ),
      ),
      throwsA(isA<BackupValidationException>()),
    );
    expect(
      (await liveFile.readAsBytes()).length,
      greaterThan(0),
      reason: 'the live database must be untouched',
    );
    expect(await junk.exists(), isTrue);
    expect(await junk.readAsBytes(), sourceBytes);
  });

  test('hard financial violation rejects the candidate', () async {
    // A database with a wallet but no active owner is a hard violation.
    final broken = AppDatabase.forTesting(
      NativeDatabase(File(p.join(dir.path, 'broken.sqlite'))),
    );
    await broken
        .into(broken.wallets)
        .insert(const WalletsCompanion(name: Value('Ownerless')));
    await broken.close();

    final liveFile = await makeLiveDatabase('live.sqlite', 'Old');
    await expectLater(
      coordinator.run(
        RestoreRequest(
          backupFile: File(p.join(dir.path, 'broken.sqlite')),
          liveDbFile: liveFile,
          currentSchemaVersion: kCurrentSchemaVersion,
          destinationDatabaseKey: null,
          allowedFormats: RestoreCoordinator.allFormats,
        ),
      ),
      throwsA(
        isA<BackupValidationException>().having(
          (e) => e.message,
          'message',
          contains('financial integrity validation'),
        ),
      ),
    );
    // The live database is untouched.
    final reopened = AppDatabase.forTesting(NativeDatabase(liveFile));
    final wallets = await reopened.select(reopened.wallets).get();
    await reopened.close();
    expect(wallets.map((w) => w.name), contains('Old'));
  });

  test('soft financial warnings are accepted and reported', () async {
    final healthy = AppDatabase.forTesting(
      NativeDatabase(File(p.join(dir.path, 'healthy.sqlite'))),
    );
    await healthy
        .into(healthy.wallets)
        .insert(const WalletsCompanion(name: Value('Good')));
    await healthy
        .into(healthy.walletMembers)
        .insert(
          WalletMembersCompanion.insert(
            walletId: 1,
            accountId: 1,
            role: WalletRole.owner,
          ),
        );
    await healthy.customStatement(
      'INSERT INTO loans (wallet_id, uuid, name, account_id, '
      'principal_amount, interest_rate, tenure_months, start_date, '
      'emi_amount, is_active, updated_at) VALUES '
      "(1, 'loan-1', 'Loan', 1, 100000, 0.0, 12, 0, 0, 1, 0)",
    );
    await healthy.close();

    final outcome = await coordinator.run(
      RestoreRequest(
        backupFile: File(p.join(dir.path, 'healthy.sqlite')),
        liveDbFile: await makeLiveDatabase('live.sqlite', 'Old'),
        currentSchemaVersion: kCurrentSchemaVersion,
        destinationDatabaseKey: null,
        allowedFormats: RestoreCoordinator.allFormats,
      ),
    );
    expect(outcome.success, isTrue);
    expect(outcome.warnings.any((w) => w.contains('active loan')), isTrue);
  });

  test('newer schema is rejected', () async {
    final newer = AppDatabase.forTesting(
      NativeDatabase(File(p.join(dir.path, 'newer.sqlite'))),
    );
    await newer
        .into(newer.wallets)
        .insert(const WalletsCompanion(name: Value('W')));
    await newer.customStatement(
      'PRAGMA user_version = ${newer.schemaVersion + 5}',
    );
    await newer.close();

    final liveFile = await makeLiveDatabase('live.sqlite', 'Old');
    await expectLater(
      coordinator.run(
        RestoreRequest(
          backupFile: File(p.join(dir.path, 'newer.sqlite')),
          liveDbFile: liveFile,
          currentSchemaVersion: kCurrentSchemaVersion,
          destinationDatabaseKey: null,
          allowedFormats: RestoreCoordinator.allFormats,
        ),
      ),
      throwsA(isA<BackupValidationException>()),
    );
  });

  test('close failure fails safely with the live database untouched', () async {
    final liveFile = await makeLiveDatabase('live.sqlite', 'Old');
    final liveBytes = await liveFile.readAsBytes();

    await expectLater(
      coordinator.run(
        RestoreRequest(
          backupFile: await makeLiveDatabase('candidate.sqlite', 'New'),
          liveDbFile: liveFile,
          currentSchemaVersion: kCurrentSchemaVersion,
          destinationDatabaseKey: null,
          closeLiveDatabase: () async => throw StateError('database is busy'),
          allowedFormats: RestoreCoordinator.allFormats,
        ),
      ),
      throwsA(
        isA<RestoreException>().having(
          (e) => e.stage,
          'stage',
          RestoreStage.closingLiveDatabase,
        ),
      ),
    );
    expect(await liveFile.readAsBytes(), equals(liveBytes));
  });

  test('reopen failure triggers a verified rollback', () async {
    final liveFile = await makeLiveDatabase('live.sqlite', 'Old');
    final liveBytes = await liveFile.readAsBytes();
    final source = await makeLiveDatabase('candidate.sqlite', 'New');
    final sourceBytes = await source.readAsBytes();
    var reopenCalls = 0;

    final failing = RestoreCoordinator.supportWithReopenVerifier(
      baseSupport: _stubSupport,
      reopenVerifier: (file, key) async {
        reopenCalls++;
        // First proof (after replacement) fails; the rollback proof of the
        // previous database succeeds.
        return reopenCalls > 1;
      },
    );

    await expectLater(
      failing.run(
        RestoreRequest(
          backupFile: source,
          liveDbFile: liveFile,
          currentSchemaVersion: kCurrentSchemaVersion,
          destinationDatabaseKey: null,
          closeLiveDatabase: () async {},
          allowedFormats: RestoreCoordinator.allFormats,
        ),
      ),
      throwsA(isA<RestoreException>()),
    );
    expect(reopenCalls, 2);
    expect(await liveFile.readAsBytes(), equals(liveBytes));
    expect(await source.exists(), isTrue);
    expect(await source.readAsBytes(), sourceBytes);
  });

  test('rollback that cannot be verified is reported honestly', () async {
    final liveFile = await makeLiveDatabase('live.sqlite', 'Old');
    final liveBytes = await liveFile.readAsBytes();

    final failing = RestoreCoordinator.supportWithReopenVerifier(
      baseSupport: _stubSupport,
      reopenVerifier: (file, key) async => false,
    );

    await expectLater(
      failing.run(
        RestoreRequest(
          backupFile: await makeLiveDatabase('candidate.sqlite', 'New'),
          liveDbFile: liveFile,
          currentSchemaVersion: kCurrentSchemaVersion,
          destinationDatabaseKey: null,
          closeLiveDatabase: () async {},
          allowedFormats: RestoreCoordinator.allFormats,
        ),
      ),
      throwsA(
        isA<RestoreException>().having(
          (e) => e.message,
          'message',
          contains('could not be re-verified'),
        ),
      ),
    );
    // The previous database is back in place; nothing was deleted.
    expect(await liveFile.readAsBytes(), equals(liveBytes));
  });

  test(
    'conversion failure fails closed before the live database is closed',
    () async {
      final payload = Uint8List.fromList(List.generate(256, (i) => i % 256));
      final container = await BackupContainerCodec.encode(
        password: 'pw',
        kdfParameters: BackupKdfParameters.fallbackPbkdf2,
        manifest: BackupManifest(
          createdAtUtc: '2026-11-11T09:41:00.000Z',
          applicationVersion: '1.0.0+1',
          databaseSchemaVersion: kCurrentSchemaVersion,
          payloadType: BackupManifest.payloadTypeSqlite,
          payloadSize: payload.length,
          payloadSha256: await BackupContainerCodec.sha256Hex(payload),
          kdfParameters: BackupKdfParameters.fallbackPbkdf2,
        ),
        payload: payload,
      );
      final containerFile = File(p.join(dir.path, 'portable.db.enc'))
        ..writeAsBytesSync(container);
      final liveFile = await makeLiveDatabase('live.sqlite', 'Old');
      var closeCalls = 0;

      await expectLater(
        coordinator.run(
          RestoreRequest(
            backupFile: containerFile,
            liveDbFile: liveFile,
            currentSchemaVersion: kCurrentSchemaVersion,
            destinationDatabaseKey: 'device-b-key',
            portablePasswordProvider: () async => 'pw',
            closeLiveDatabase: () async => closeCalls++,
            allowedFormats: RestoreCoordinator.allFormats,
            sqlcipherMigrator:
                ({required File file, required String base64Key}) async =>
                    false,
          ),
        ),
        throwsA(isA<BackupValidationException>()),
      );
      expect(
        closeCalls,
        0,
        reason:
            'the live database is only closed after the candidate is '
            'fully validated and converted',
      );
    },
  );

  test('concurrent restores are rejected', () async {
    final liveFile = await makeLiveDatabase('live.sqlite', 'Old');
    final gate = Completer<void>();
    var firstStarted = false;

    final first = coordinator.run(
      RestoreRequest(
        backupFile: await makeLiveDatabase('candidate1.sqlite', 'A'),
        liveDbFile: liveFile,
        currentSchemaVersion: kCurrentSchemaVersion,
        destinationDatabaseKey: null,
        closeLiveDatabase: () async {
          firstStarted = true;
          await gate.future;
        },
        allowedFormats: RestoreCoordinator.allFormats,
      ),
    );
    // Let the first operation reach its gated close callback.
    while (!firstStarted) {
      await Future<void>.delayed(const Duration(milliseconds: 5));
    }

    await expectLater(
      coordinator.run(
        RestoreRequest(
          backupFile: await makeLiveDatabase('candidate2.sqlite', 'B'),
          liveDbFile: File(p.join(dir.path, 'other.sqlite')),
          currentSchemaVersion: kCurrentSchemaVersion,
          destinationDatabaseKey: null,
          allowedFormats: RestoreCoordinator.allFormats,
        ),
      ),
      throwsA(
        isA<RestoreException>().having(
          (e) => e.message,
          'message',
          contains('already in progress'),
        ),
      ),
    );

    gate.complete();
    await first;
  });

  test(
    'startup recovery routes VITTIXENC2 portable backups through the coordinator',
    () async {
      // `DatabaseRecoveryService` resolves the live database file through
      // path_provider; mock the channel for this unit test.
      TestWidgetsFlutterBinding.ensureInitialized();
      const providerChannel = MethodChannel('plugins.flutter.io/path_provider');
      TestDefaultBinaryMessengerBinding.instance.defaultBinaryMessenger
          .setMockMethodCallHandler(providerChannel, (call) async => dir.path);

      final candidateDb = AppDatabase.forTesting(
        NativeDatabase(File(p.join(dir.path, 'candidate.sqlite'))),
      );
      await candidateDb
          .into(candidateDb.wallets)
          .insert(const WalletsCompanion(name: Value('Recovered')));
      await candidateDb
          .into(candidateDb.walletMembers)
          .insert(
            WalletMembersCompanion.insert(
              walletId: 1,
              accountId: 1,
              role: WalletRole.owner,
            ),
          );
      final candidateFile = File(p.join(dir.path, 'candidate.sqlite'));
      final payload = await candidateFile.readAsBytes();
      await candidateDb.close();

      final container = await BackupContainerCodec.encode(
        password: 'pw',
        kdfParameters: BackupKdfParameters.fallbackPbkdf2,
        manifest: BackupManifest(
          createdAtUtc: '2026-11-11T09:41:00.000Z',
          applicationVersion: '1.0.0+1',
          databaseSchemaVersion: kCurrentSchemaVersion,
          payloadType: BackupManifest.payloadTypeSqlite,
          payloadSize: payload.length,
          payloadSha256: await BackupContainerCodec.sha256Hex(payload),
          kdfParameters: BackupKdfParameters.fallbackPbkdf2,
        ),
        payload: payload,
      );
      final containerFile = File(p.join(dir.path, 'portable.db.enc'))
        ..writeAsBytesSync(container);

      // The live database file does not exist yet (fresh installation).
      final liveFile = File(p.join(dir.path, 'db.sqlite'));

      await DatabaseRecoveryService.restoreFromBackup(
        backupFile: containerFile,
        passphrase: 'pw',
        databaseKey: 'device-b-key',
        currentSchemaVersion: kCurrentSchemaVersion,
        // Desktop test builds of SQLite lack `sqlcipher_export`; the
        // destination-key conversion is exercised through the seam.
        sqlcipherMigrator:
            ({required File file, required String base64Key}) async {
              return true;
            },
      );

      final reopened = AppDatabase.forTesting(NativeDatabase(liveFile));
      final wallets = await reopened.select(reopened.wallets).get();
      await reopened.close();
      expect(wallets.map((w) => w.name), contains('Recovered'));
    },
  );

  test('interrupted swap is recovered from the .bak at startup', () async {
    // Crash-window signature: live missing, .bak present.
    final knownGood = await makeLiveDatabase('db.sqlite.bak', 'Known Good');
    final bakBytes = await knownGood.readAsBytes();

    final plan = await DatabaseEncryption.resolveOpenPlan(
      file: File(p.join(dir.path, 'db.sqlite')),
      store: InMemorySecureKeyValueStore(),
      // Desktop test builds cannot run sqlcipher_export; the plaintext
      // fixture is migrated through the injected stub.
      migrate: ({required File file, required String base64Key}) async => true,
      verify: (File file, String base64Key) async => true,
    );

    expect(plan.base64Key, isNotNull);
    expect(File(p.join(dir.path, 'db.sqlite')).existsSync(), isTrue);
    expect(
      await File(p.join(dir.path, 'db.sqlite')).readAsBytes(),
      equals(bakBytes),
    );
    // The .bak was moved (not copied) into place.
    expect(knownGood.existsSync(), isFalse);
  });
}

/// Stub support wired to the real decoders/validators, with an identity
/// reopen verifier that tests override where needed.
const _stubSupport = RestoreSupport(
  validateCandidate: _validateCandidate,
  financialValidator: _validateFinancial,
  isV1Container: _isV1Container,
  decryptV1ToFile: _decryptV1ToFile,
  reopenVerifier: _verifyReopened,
);

Future<void> _validateCandidate(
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
    throw BackupValidationException(result.error ?? 'Invalid backup file');
  }
}

Future<DatabaseValidationResult> _validateFinancial(
  File candidate, {
  required int currentSchemaVersion,
  String? databaseKey,
}) {
  return const RestoreValidator().validateCandidateDatabase(
    candidate,
    currentSchemaVersion: currentSchemaVersion,
    databaseKey: databaseKey,
  );
}

bool _isV1Container(File file) => BackupService.isEncryptedFile(file);

Future<File> _decryptV1ToFile(
  File container,
  String passphrase,
  String targetPath,
) {
  return BackupService.decryptToFile(container, passphrase, targetPath);
}

Future<bool> _verifyReopened(File file, String? databaseKey) {
  return DatabaseEncryption.opensWithKey(file, databaseKey ?? '');
}
