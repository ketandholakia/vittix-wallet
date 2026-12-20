import 'dart:io';

import 'package:drift/native.dart';
import 'package:vittix_wallet/core/database/app_database.dart'
    hide
        Transaction,
        Category,
        Account,
        TransactionType,
        AccountType,
        isNull,
        isNotNull;
import 'package:vittix_wallet/core/services/backup_container.dart';
import 'package:vittix_wallet/core/services/backup_service.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;

/// Tests for backup/restore (backlog item A1).
void main() {
  late Directory dir;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('vittix_backup_test');
  });

  tearDown(() async {
    if (await dir.exists()) {
      await dir.delete(recursive: true);
    }
  });

  test('validate rejects a missing file', () async {
    final result = await BackupService.validate(
      File(p.join(dir.path, 'nope.db')),
      currentSchemaVersion: 11,
    );
    expect(result.isValid, isFalse);
    expect(result.error, contains('not found'));
  });

  test('validate rejects a non-SQLite file', () async {
    final junk = File(p.join(dir.path, 'junk.db'));
    await junk.writeAsString('this is definitely not a database file' * 20);

    final result = await BackupService.validate(junk, currentSchemaVersion: 11);
    expect(result.isValid, isFalse);
    expect(result.error, contains('Not a SQLite'));
  });

  test('validate does not treat an encrypted snapshot as plaintext', () async {
    final encrypted = File(p.join(dir.path, 'enc_only.db'));
    await encrypted.writeAsBytes(
      List<int>.generate(256, (i) => (i * 41 + 3) % 256),
    );

    final withoutKey = await BackupService.validate(
      encrypted,
      currentSchemaVersion: 11,
    );
    expect(withoutKey.isValid, isFalse);
    expect(withoutKey.error, contains('database key'));
  });

  test('validate accepts a real migrated database', () async {
    final dbFile = File(p.join(dir.path, 'db.sqlite'));
    final db = AppDatabase.forTesting(NativeDatabase(dbFile));
    await db
        .into(db.wallets)
        .insert(const WalletsCompanion(name: Value('Wallet A')));
    final schemaVersion = db.schemaVersion;
    await db.close();

    final result = await BackupService.validate(
      dbFile,
      currentSchemaVersion: schemaVersion,
    );
    expect(result.isValid, isTrue, reason: result.error);
    expect(result.schemaVersion, schemaVersion);
  });

  test('validate rejects a backup written by a newer schema', () async {
    final dbFile = File(p.join(dir.path, 'newer.sqlite'));
    final db = AppDatabase.forTesting(NativeDatabase(dbFile));
    // Drift opens lazily, so touch the database to materialise the file.
    await db
        .into(db.wallets)
        .insert(const WalletsCompanion(name: Value('Wallet A')));
    await db.close();

    final result = await BackupService.validate(
      dbFile,
      currentSchemaVersion: 1,
    );
    expect(result.isValid, isFalse);
    expect(result.error, contains('newer app version'));
  });

  test('createSnapshot produces a valid copy that still validates', () async {
    final dbFile = File(p.join(dir.path, 'db.sqlite'));
    final db = AppDatabase.forTesting(NativeDatabase(dbFile));
    await db
        .into(db.wallets)
        .insert(const WalletsCompanion(name: Value('Wallet A')));

    // Verification needs a key resolver; these fixtures are plain SQLite, so
    // there is no key.
    final service = BackupService(db, databaseKeyResolver: () async => null);
    final snapshot = await service.createSnapshot(p.join(dir.path, 'snap.db'));
    final schemaVersion = db.schemaVersion;
    await db.close();

    expect(await snapshot.exists(), isTrue);
    expect(snapshot.lengthSync(), greaterThan(0));
    final check = await BackupService.validate(
      snapshot,
      currentSchemaVersion: schemaVersion,
    );
    expect(check.isValid, isTrue, reason: check.error);
  });

  group('encrypted container', () {
    test('round-trips arbitrary bytes', () async {
      final clear = List<int>.generate(1024, (i) => i % 256);
      final container = await BackupService.encryptBytes(
        clear,
        'correct horse',
      );

      expect(container.length, greaterThan(clear.length));
      final back = await BackupService.decryptBytes(container, 'correct horse');
      expect(back, equals(clear));
    });

    test('wrong passphrase is rejected', () async {
      final container = await BackupService.encryptBytes(
        List<int>.filled(64, 7),
        'right',
      );
      expect(
        () => BackupService.decryptBytes(container, 'wrong'),
        throwsFormatException,
      );
    });

    test('a truncated container is rejected', () async {
      final container = await BackupService.encryptBytes(
        List<int>.filled(64, 7),
        'right',
      );
      final truncated = container.sublist(0, 20);
      expect(
        () => BackupService.decryptBytes(truncated, 'right'),
        throwsFormatException,
      );
    });

    test(
      'isEncryptedFile distinguishes containers from plain databases',
      () async {
        final dbFile = File(p.join(dir.path, 'plain.sqlite'));
        final db = AppDatabase.forTesting(NativeDatabase(dbFile));
        await db
            .into(db.wallets)
            .insert(const WalletsCompanion(name: Value('Wallet A')));
        await db.close();

        final encrypted = File(p.join(dir.path, 'enc.db'))
          ..writeAsBytesSync(
            await BackupService.encryptBytes(await dbFile.readAsBytes(), 'pw'),
          );

        expect(BackupService.isEncryptedFile(dbFile), isFalse);
        expect(BackupService.isEncryptedFile(encrypted), isTrue);
        expect(
          (await BackupService.validate(
            encrypted,
            currentSchemaVersion: 11,
          )).isValid,
          isFalse,
          reason: 'a container needs its passphrase',
        );
      },
    );

    test('encrypted snapshot decrypts back into a valid database', () async {
      final dbFile = File(p.join(dir.path, 'db.sqlite'));
      final db = AppDatabase.forTesting(NativeDatabase(dbFile));
      await db
          .into(db.wallets)
          .insert(const WalletsCompanion(name: Value('Wallet A')));
      final schemaVersion = db.schemaVersion;

      final service = BackupService(db, databaseKeyResolver: () async => null);
      final container = await service.createEncryptedSnapshot(
        p.join(dir.path, 'backup.db.enc'),
        'my passphrase',
      );
      await db.close();

      expect(BackupService.isEncryptedFile(container), isTrue);

      final plain = await BackupService.decryptToFile(
        container,
        'my passphrase',
        p.join(dir.path, 'decrypted.sqlite'),
      );
      final check = await BackupService.validate(
        plain,
        currentSchemaVersion: schemaVersion,
      );
      expect(check.isValid, isTrue, reason: check.error);

      // The container can also be validated in one step with its passphrase.
      final containerCheck = await BackupService.validate(
        container,
        currentSchemaVersion: schemaVersion,
        passphrase: 'my passphrase',
      );
      expect(containerCheck.isValid, isTrue, reason: containerCheck.error);

      final wrongPass = await BackupService.validate(
        container,
        currentSchemaVersion: schemaVersion,
        passphrase: 'wrong',
      );
      expect(wrongPass.isValid, isFalse);
    });
  });

  group('snapshot hardening (M1.1)', () {
    test('createSnapshot publishes only after the artifact verifies', () async {
      final dbFile = File(p.join(dir.path, 'db.sqlite'));
      final db = AppDatabase.forTesting(NativeDatabase(dbFile));
      await db
          .into(db.wallets)
          .insert(const WalletsCompanion(name: Value('Wallet A')));
      final schemaVersion = db.schemaVersion;

      var resolverCalls = 0;
      final service = BackupService(
        db,
        databaseKeyResolver: () async {
          resolverCalls++;
          return null;
        },
      );
      final snapshot = await service.createSnapshot(
        p.join(dir.path, 'snap.db'),
      );
      await db.close();

      expect(resolverCalls, 1, reason: 'verification must consult the key');
      final check = await BackupService.validate(
        snapshot,
        currentSchemaVersion: schemaVersion,
      );
      expect(check.isValid, isTrue, reason: check.error);
      expect(
        dir.listSync().whereType<File>().where((f) => f.path.contains('.tmp-')),
        isEmpty,
        reason: 'staging artifacts must not survive publication',
      );
    });

    test(
      'verification failure prevents publication and preserves the existing backup',
      () async {
        // First backup at the target path.
        final sourceA = AppDatabase.forTesting(
          NativeDatabase(File(p.join(dir.path, 'a.sqlite'))),
        );
        await sourceA
            .into(sourceA.wallets)
            .insert(const WalletsCompanion(name: Value('First')));
        final serviceA = BackupService(
          sourceA,
          databaseKeyResolver: () async => null,
        );
        final target = p.join(dir.path, 'target.db');
        await serviceA.createSnapshot(target);
        final firstBytes = await File(target).readAsBytes();
        await sourceA.close();

        // Second source whose snapshot claims a future schema version, which
        // verification must reject.
        final sourceB = AppDatabase.forTesting(
          NativeDatabase(File(p.join(dir.path, 'b.sqlite'))),
        );
        await sourceB
            .into(sourceB.wallets)
            .insert(const WalletsCompanion(name: Value('Second')));
        await sourceB.customStatement(
          'PRAGMA user_version = ${sourceB.schemaVersion + 5}',
        );
        final serviceB = BackupService(
          sourceB,
          databaseKeyResolver: () async => null,
        );

        await expectLater(
          serviceB.createSnapshot(target),
          throwsA(isA<BackupValidationException>()),
        );

        expect(
          await File(target).readAsBytes(),
          equals(firstBytes),
          reason: 'the previous backup must be untouched',
        );
        expect(
          dir.listSync().whereType<File>().where(
            (f) => p.basename(f.path).contains('.tmp'),
          ),
          isEmpty,
          reason: 'staging artifacts must be cleaned up',
        );
        await sourceB.close();
      },
    );

    test('createSnapshot cleans up when the source cannot be read', () async {
      final dbFile = File(p.join(dir.path, 'db.sqlite'));
      final db = AppDatabase.forTesting(NativeDatabase(dbFile));
      await db
          .into(db.wallets)
          .insert(const WalletsCompanion(name: Value('Wallet A')));
      final service = BackupService(db, databaseKeyResolver: () async => null);
      await db.close();

      await expectLater(
        service.createSnapshot(p.join(dir.path, 'snap.db')),
        throwsA(anything),
      );
      expect(
        dir.listSync().whereType<File>().where(
          (f) => p.basename(f.path).contains('.tmp'),
        ),
        isEmpty,
      );
      expect(File(p.join(dir.path, 'snap.db')).existsSync(), isFalse);
    });

    test(
      'insufficient storage rejects the operation and preserves existing backups',
      () async {
        final dbFile = File(p.join(dir.path, 'db.sqlite'));
        final db = AppDatabase.forTesting(NativeDatabase(dbFile));
        await db
            .into(db.wallets)
            .insert(const WalletsCompanion(name: Value('Wallet A')));
        final target = File(p.join(dir.path, 'target.db'));
        await target.writeAsString('old backup');
        final service = BackupService(
          db,
          databaseKeyResolver: () async => null,
          storagePreflight: (requiredBytes) async {
            expect(requiredBytes, greaterThan(0));
            throw const InsufficientStorageException('not enough space');
          },
        );

        await expectLater(
          service.createSnapshot(target.path),
          throwsA(isA<InsufficientStorageException>()),
        );
        expect(
          await target.readAsString(),
          'old backup',
          reason: 'a preflight failure must not touch the destination',
        );
        expect(
          dir.listSync().whereType<File>().where(
            (f) => p.basename(f.path).contains('.tmp'),
          ),
          isEmpty,
        );
        await db.close();
      },
    );

    test('storage preflight receives a conservative estimate', () async {
      final dbFile = File(p.join(dir.path, 'db.sqlite'));
      final db = AppDatabase.forTesting(NativeDatabase(dbFile));
      await db
          .into(db.wallets)
          .insert(const WalletsCompanion(name: Value('Wallet A')));
      final sourceLength = await dbFile.length();

      var capturedPlain = 0;
      var capturedEncrypted = 0;
      final plainService = BackupService(
        db,
        databaseKeyResolver: () async => null,
        storagePreflight: (requiredBytes) async =>
            capturedPlain = requiredBytes,
      );
      await plainService.createSnapshot(p.join(dir.path, 'plain.db'));
      final encryptedService = BackupService(
        db,
        databaseKeyResolver: () async => null,
        storagePreflight: (requiredBytes) async =>
            capturedEncrypted = requiredBytes,
      );
      await encryptedService.createEncryptedSnapshot(
        p.join(dir.path, 'encrypted.db.enc'),
        'passphrase',
      );
      await db.close();

      // Both estimates must cover the source; the encrypted estimate must
      // cover snapshot + container.
      expect(capturedPlain, greaterThan(sourceLength));
      expect(capturedEncrypted, greaterThan(sourceLength * 2));
    });

    test(
      'publishArtifact failure is reported and keeps the staged artifact',
      () async {
        final dbFile = File(p.join(dir.path, 'db.sqlite'));
        final db = AppDatabase.forTesting(NativeDatabase(dbFile));
        final service = BackupService(
          db,
          databaseKeyResolver: () async => null,
        );

        final staged = File(p.join(dir.path, 'stage.db'));
        await staged.writeAsString('staged');
        final unreachable = File(p.join(dir.path, 'missing', 'final.db'));

        await expectLater(
          service.publishArtifact(staged, unreachable),
          throwsA(anything),
        );
        expect(
          await staged.exists(),
          isTrue,
          reason: 'the caller owns cleanup after a failed publication',
        );
        await db.close();
      },
    );

    test('publishArtifact replaces an existing destination', () async {
      final dbFile = File(p.join(dir.path, 'db.sqlite'));
      final db = AppDatabase.forTesting(NativeDatabase(dbFile));
      final service = BackupService(db, databaseKeyResolver: () async => null);

      final staged = File(p.join(dir.path, 'stage.db'));
      await staged.writeAsString('new backup');
      final destination = File(p.join(dir.path, 'final.db'));
      await destination.writeAsString('old backup');

      await service.publishArtifact(staged, destination);

      expect(await destination.readAsString(), 'new backup');
      expect(
        await staged.exists(),
        isFalse,
        reason: 'the staged file is moved into place',
      );
      expect(
        dir.listSync().whereType<File>().where(
          (f) => p.basename(f.path).contains('.prev-'),
        ),
        isEmpty,
        reason: 'the moved-aside previous copy is removed after success',
      );
      await db.close();
    });

    test(
      'createEncryptedSnapshot verifies the container and leaves no temporaries',
      () async {
        final dbFile = File(p.join(dir.path, 'db.sqlite'));
        final db = AppDatabase.forTesting(NativeDatabase(dbFile));
        await db
            .into(db.wallets)
            .insert(const WalletsCompanion(name: Value('Wallet A')));
        final schemaVersion = db.schemaVersion;
        final service = BackupService(
          db,
          databaseKeyResolver: () async => null,
        );

        final container = await service.createEncryptedSnapshot(
          p.join(dir.path, 'backup.db.enc'),
          'passphrase',
        );
        await db.close();

        expect(BackupService.isEncryptedFile(container), isTrue);
        final check = await BackupService.validate(
          container,
          currentSchemaVersion: schemaVersion,
          passphrase: 'passphrase',
        );
        expect(check.isValid, isTrue, reason: check.error);
        expect(
          dir.listSync().whereType<File>().where(
            (f) =>
                p.basename(f.path).contains('.tmp') ||
                p.basename(f.path).contains('.plain-') ||
                p.basename(f.path).contains('.verify-'),
          ),
          isEmpty,
          reason: 'plaintext and staging temporaries must be cleaned up',
        );
      },
    );

    test('a failed encrypted snapshot leaves no temporary artifacts', () async {
      final dbFile = File(p.join(dir.path, 'db.sqlite'));
      final db = AppDatabase.forTesting(NativeDatabase(dbFile));
      // Touch the database so it is genuinely opened; closing a lazily
      // unopened database would just let the next query re-open it.
      await db
          .into(db.wallets)
          .insert(const WalletsCompanion(name: Value('Wallet A')));
      final service = BackupService(db, databaseKeyResolver: () async => null);
      await db.close();

      await expectLater(
        service.createEncryptedSnapshot(
          p.join(dir.path, 'backup.db.enc'),
          'passphrase',
        ),
        throwsA(anything),
      );
      expect(
        dir.listSync().whereType<File>().where(
          (f) =>
              p.basename(f.path).contains('.tmp') ||
              p.basename(f.path).contains('.plain-'),
        ),
        isEmpty,
      );
      expect(File(p.join(dir.path, 'backup.db.enc')).existsSync(), isFalse);
    });
  });

  group('portable backups (M1.2, VITTIXENC2)', () {
    final payload = Uint8List.fromList(List.generate(512, (i) => i % 256));

    Future<File> createContainer(AppDatabase source) async {
      final creator = BackupService(
        source,
        databaseKeyResolver: () async => null,
      );
      final container = await creator.createPortableSnapshot(
        p.join(dir.path, 'portable.db.enc'),
        password: 'portable-password',
        applicationVersion: '1.0.0+1',
      );
      await source.close();
      return container;
    }

    test(
      'createPortableSnapshot publishes a decodable VITTIXENC2 container',
      () async {
        final dbFile = File(p.join(dir.path, 'db.sqlite'));
        final db = AppDatabase.forTesting(NativeDatabase(dbFile));
        await db
            .into(db.wallets)
            .insert(const WalletsCompanion(name: Value('Wallet A')));
        await db
            .into(db.walletMembers)
            .insert(
              WalletMembersCompanion.insert(
                walletId: 1,
                accountId: 1,
                role: WalletRole.owner,
              ),
            );
        final schemaVersion = db.schemaVersion;
        final service = BackupService(
          db,
          databaseKeyResolver: () async => null,
        );

        final container = await service.createPortableSnapshot(
          p.join(dir.path, 'portable.db.enc'),
          password: 'portable-password',
          applicationVersion: '1.0.0+1',
        );
        await db.close();

        // VITTIXENC2 has its own magic; the v1 test is a different format.
        expect(BackupService.isEncryptedFile(container), isFalse);
        final decoded = await BackupContainerCodec.decode(
          await container.readAsBytes(),
          password: 'portable-password',
        );
        expect(decoded.manifest.payloadType, BackupManifest.payloadTypeSqlite);
        expect(decoded.manifest.databaseSchemaVersion, schemaVersion);
        expect(decoded.manifest.applicationVersion, '1.0.0+1');

        // The payload is a usable database on its own.
        final payloadFile = File(p.join(dir.path, 'payload.sqlite'));
        await payloadFile.writeAsBytes(decoded.payload);
        final check = await BackupService.validate(
          payloadFile,
          currentSchemaVersion: schemaVersion,
        );
        expect(check.isValid, isTrue, reason: check.error);
        expect(check.schemaVersion, schemaVersion);

        expect(
          dir.listSync().whereType<File>().where(
            (f) =>
                p.basename(f.path).contains('.tmp') ||
                p.basename(f.path).contains('.plain-') ||
                p.basename(f.path).contains('.enc-') ||
                p.basename(f.path).contains('.verify-'),
          ),
          isEmpty,
          reason: 'plaintext and staging temporaries must be cleaned up',
        );
      },
    );

    test(
      'portable restore converts the payload and opens it under the destination key',
      () async {
        // Device A: source wallet with its owner member.
        final source = AppDatabase.forTesting(
          NativeDatabase(File(p.join(dir.path, 'a.sqlite'))),
        );
        await source
            .into(source.wallets)
            .insert(const WalletsCompanion(name: Value('Portable Wallet')));
        await source
            .into(source.walletMembers)
            .insert(
              WalletMembersCompanion.insert(
                walletId: 1,
                accountId: 1,
                role: WalletRole.owner,
              ),
            );
        final creator = BackupService(
          source,
          databaseKeyResolver: () async => null,
        );
        final container = await creator.createPortableSnapshot(
          p.join(dir.path, 'portable.db.enc'),
          password: 'portable-password',
          applicationVersion: '1.0.0+1',
        );
        await source.close();

        // Device B: a different live database with a different key.
        final liveFile = File(p.join(dir.path, 'live.sqlite'));
        final live = AppDatabase.forTesting(NativeDatabase(liveFile));
        await live
            .into(live.wallets)
            .insert(const WalletsCompanion(name: Value('Old Wallet')));
        await live
            .into(live.walletMembers)
            .insert(
              WalletMembersCompanion.insert(
                walletId: 1,
                accountId: 1,
                role: WalletRole.owner,
              ),
            );

        // Desktop test builds of SQLite lack `sqlcipher_export`, so the
        // conversion seam is injected with a stub that stands in for the
        // SQLCipher encryption step; the real conversion is verified on
        // device in M1.6.
        var conversionCalls = 0;
        await BackupService(
          live,
          databaseKeyResolver: () async => null,
        ).restorePortable(
          container,
          password: 'portable-password',
          liveDbFile: liveFile,
          destinationDatabaseKey: 'device-b-key',
          sqlcipherMigrator:
              ({required File file, required String base64Key}) async {
                conversionCalls++;
                return true;
              },
        );

        expect(conversionCalls, 1);
        final reopened = AppDatabase.forTesting(NativeDatabase(liveFile));
        final wallets = await reopened.select(reopened.wallets).get();
        await reopened.close();
        expect(wallets.map((w) => w.name), contains('Portable Wallet'));
        expect(wallets.map((w) => w.name), isNot(contains('Old Wallet')));
        expect(
          dir.listSync().whereType<File>().where(
            (f) => p.basename(f.path).contains('.tmp'),
          ),
          isEmpty,
          reason: 'no temporary artifacts may survive the restore',
        );
      },
    );

    test(
      'portable restore preserves the live database on a wrong password',
      () async {
        final container = await createContainer(
          AppDatabase.forTesting(
            NativeDatabase(File(p.join(dir.path, 'a.sqlite'))),
          ),
        );
        final liveFile = File(p.join(dir.path, 'live.sqlite'));
        final live = AppDatabase.forTesting(NativeDatabase(liveFile));
        await live
            .into(live.wallets)
            .insert(const WalletsCompanion(name: Value('Old Wallet')));
        final liveBytes = await liveFile.readAsBytes();

        await expectLater(
          BackupService(
            live,
            databaseKeyResolver: () async => null,
          ).restorePortable(
            container,
            password: 'wrong-password',
            liveDbFile: liveFile,
            destinationDatabaseKey: 'device-b-key',
            sqlcipherMigrator:
                ({required File file, required String base64Key}) async => true,
          ),
          throwsA(isA<BackupContainerException>()),
        );
        expect(await liveFile.readAsBytes(), equals(liveBytes));
        await live.close();
      },
    );

    test(
      'portable restore preserves the live database on a corrupted container',
      () async {
        final container = await createContainer(
          AppDatabase.forTesting(
            NativeDatabase(File(p.join(dir.path, 'a.sqlite'))),
          ),
        );
        final corrupted = Uint8List.fromList(await container.readAsBytes());
        corrupted[corrupted.length ~/ 2] ^= 0xFF;
        final corruptedFile = File(p.join(dir.path, 'corrupted.db.enc'))
          ..writeAsBytesSync(corrupted);

        final liveFile = File(p.join(dir.path, 'live.sqlite'));
        final live = AppDatabase.forTesting(NativeDatabase(liveFile));
        await live
            .into(live.wallets)
            .insert(const WalletsCompanion(name: Value('Old Wallet')));
        final liveBytes = await liveFile.readAsBytes();

        await expectLater(
          BackupService(
            live,
            databaseKeyResolver: () async => null,
          ).restorePortable(
            corruptedFile,
            password: 'portable-password',
            liveDbFile: liveFile,
            destinationDatabaseKey: 'device-b-key',
            sqlcipherMigrator:
                ({required File file, required String base64Key}) async => true,
          ),
          throwsA(isA<BackupContainerException>()),
        );
        expect(await liveFile.readAsBytes(), equals(liveBytes));
        await live.close();
      },
    );

    test('device-bound VITTIXENC2 payloads are rejected on restore', () async {
      final sha = await BackupContainerCodec.sha256Hex(payload);
      final container = await BackupContainerCodec.encode(
        password: 'portable-password',
        kdfParameters: BackupKdfParameters.provisionalArgon2id,
        manifest: BackupManifest(
          createdAtUtc: '2026-11-11T09:41:00.000Z',
          applicationVersion: '1.0.0+1',
          databaseSchemaVersion: kCurrentSchemaVersion,
          payloadType: BackupManifest.payloadTypeSqlcipher,
          payloadSize: payload.length,
          payloadSha256: sha,
          kdfParameters: BackupKdfParameters.provisionalArgon2id,
        ),
        payload: payload,
      );
      final containerFile = File(p.join(dir.path, 'device-bound.db.enc'))
        ..writeAsBytesSync(container);

      final liveFile = File(p.join(dir.path, 'live.sqlite'));
      final live = AppDatabase.forTesting(NativeDatabase(liveFile));
      await live
          .into(live.wallets)
          .insert(const WalletsCompanion(name: Value('Old Wallet')));
      final liveBytes = await liveFile.readAsBytes();

      await expectLater(
        BackupService(
          live,
          databaseKeyResolver: () async => null,
        ).restorePortable(
          containerFile,
          password: 'portable-password',
          liveDbFile: liveFile,
          destinationDatabaseKey: 'device-b-key',
          sqlcipherMigrator:
              ({required File file, required String base64Key}) async => true,
        ),
        throwsA(
          isA<BackupContainerException>().having(
            (e) => e.message,
            'message',
            contains('device-bound'),
          ),
        ),
      );
      expect(await liveFile.readAsBytes(), equals(liveBytes));
      await live.close();
    });

    test('newer-schema portable backups are rejected', () async {
      final sha = await BackupContainerCodec.sha256Hex(payload);
      final container = await BackupContainerCodec.encode(
        password: 'portable-password',
        kdfParameters: BackupKdfParameters.provisionalArgon2id,
        manifest: BackupManifest(
          createdAtUtc: '2026-11-11T09:41:00.000Z',
          applicationVersion: '9.9.9+1',
          databaseSchemaVersion: 999,
          payloadType: BackupManifest.payloadTypeSqlite,
          payloadSize: payload.length,
          payloadSha256: sha,
          kdfParameters: BackupKdfParameters.provisionalArgon2id,
        ),
        payload: payload,
      );
      final containerFile = File(p.join(dir.path, 'newer.db.enc'))
        ..writeAsBytesSync(container);

      final liveFile = File(p.join(dir.path, 'live.sqlite'));
      final live = AppDatabase.forTesting(NativeDatabase(liveFile));
      await live
          .into(live.wallets)
          .insert(const WalletsCompanion(name: Value('Old Wallet')));
      final liveBytes = await liveFile.readAsBytes();

      await expectLater(
        BackupService(
          live,
          databaseKeyResolver: () async => null,
        ).restorePortable(
          containerFile,
          password: 'portable-password',
          liveDbFile: liveFile,
          destinationDatabaseKey: 'device-b-key',
          sqlcipherMigrator:
              ({required File file, required String base64Key}) async => true,
        ),
        throwsA(
          isA<BackupContainerException>().having(
            (e) => e.message,
            'message',
            contains('newer app version'),
          ),
        ),
      );
      expect(await liveFile.readAsBytes(), equals(liveBytes));
      await live.close();
    });

    test('conversion failure preserves the live database '
        '(desktop sqlite3 builds lack sqlcipher_export)', () async {
      final container = await createContainer(
        AppDatabase.forTesting(
          NativeDatabase(File(p.join(dir.path, 'a.sqlite'))),
        ),
      );
      final liveFile = File(p.join(dir.path, 'live.sqlite'));
      final live = AppDatabase.forTesting(NativeDatabase(liveFile));
      await live
          .into(live.wallets)
          .insert(const WalletsCompanion(name: Value('Old Wallet')));
      final liveBytes = await liveFile.readAsBytes();

      // The DEFAULT migrator runs the real `sqlcipher_export` conversion,
      // which cannot work on desktop test builds — this documents the
      // fail-closed behavior when conversion is impossible.
      await expectLater(
        BackupService(
          live,
          databaseKeyResolver: () async => null,
        ).restorePortable(
          container,
          password: 'portable-password',
          liveDbFile: liveFile,
          destinationDatabaseKey: 'device-b-key',
        ),
        throwsA(isA<BackupValidationException>()),
      );
      expect(await liveFile.readAsBytes(), equals(liveBytes));
      await live.close();
    });

    test('VITTIXENC1 containers are not parsed as VITTIXENC2', () async {
      final v1 = await BackupService.encryptBytes(
        List<int>.filled(64, 7),
        'legacy',
      );
      await expectLater(
        BackupContainerCodec.decode(v1, password: 'legacy'),
        throwsA(
          isA<BackupContainerException>().having(
            (e) => e.message,
            'message',
            contains('Not a Vittix portable backup'),
          ),
        ),
      );
    });
  });

  test('restore replaces the live database content', () async {
    // Source database with a distinctive wallet and its owner member (the
    // coordinator's financial validation requires one active owner per
    // wallet).
    final sourceFile = File(p.join(dir.path, 'source.sqlite'));
    final source = AppDatabase.forTesting(NativeDatabase(sourceFile));
    await source
        .into(source.wallets)
        .insert(const WalletsCompanion(name: Value('Restored Wallet')));
    await source
        .into(source.walletMembers)
        .insert(
          WalletMembersCompanion.insert(
            walletId: 1,
            accountId: 1,
            role: WalletRole.owner,
          ),
        );
    final snapshot = await BackupService(
      source,
      databaseKeyResolver: () async => null,
    ).createSnapshot(p.join(dir.path, 'backup.db'));
    await source.close();

    // Destination database that currently holds different data.
    final liveFile = File(p.join(dir.path, 'live.sqlite'));
    final live = AppDatabase.forTesting(NativeDatabase(liveFile));
    await live
        .into(live.wallets)
        .insert(const WalletsCompanion(name: Value('Old Wallet')));

    await BackupService(
      live,
      databaseKeyResolver: () async => null,
    ).restore(snapshot, liveDbFile: liveFile);
    await live.close();

    final reopened = AppDatabase.forTesting(NativeDatabase(liveFile));
    final wallets = await reopened.select(reopened.wallets).get();
    await reopened.close();

    final names = wallets.map((w) => w.name).toList();
    expect(names, contains('Restored Wallet'));
    expect(names, isNot(contains('Old Wallet')));
  });
}
