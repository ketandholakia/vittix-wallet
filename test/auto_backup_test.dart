import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:path/path.dart' as p;
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vittix_wallet/core/database/app_database.dart'
    hide
        Transaction,
        Category,
        Account,
        TransactionType,
        AccountType,
        isNull,
        isNotNull;
import 'package:vittix_wallet/core/services/auto_backup.dart';
import 'package:vittix_wallet/core/services/backup_service.dart';

/// Tests for the automatic backup service (M1.1 hardening).
void main() {
  late Directory dir;
  late AppDatabase db;
  late BackupService service;
  late SharedPreferences prefs;

  setUp(() async {
    dir = await Directory.systemTemp.createTemp('vittix_auto_backup_test');
    db = AppDatabase.forTesting(
      NativeDatabase(File(p.join(dir.path, 'db.sqlite'))),
    );
    service = BackupService(db, databaseKeyResolver: () async => null);
    SharedPreferences.setMockInitialValues({});
    prefs = await SharedPreferences.getInstance();
  });

  tearDown(() async {
    await db.close();
    if (await dir.exists()) {
      await dir.delete(recursive: true);
    }
  });

  AutoBackupSettings settings({
    bool enabled = true,
    bool encrypt = false,
    int intervalDays = 7,
  }) {
    return AutoBackupSettings(
      enabled: enabled,
      directoryPath: dir.path,
      encrypt: encrypt,
      intervalDays: intervalDays,
    );
  }

  /// Writes a plausible published backup file directly into the folder.
  Future<void> seedBackup(String fileName) async {
    await File(p.join(dir.path, fileName)).writeAsString('backup: $fileName');
  }

  int publishedCount() {
    return dir
        .listSync()
        .whereType<File>()
        .where(
          (f) => RegExp(
            r'^expense_backup_\d{8}_\d{6}\.db(\.enc)?$',
          ).hasMatch(p.basename(f.path)),
        )
        .length;
  }

  test('writes and verifies a backup when due', () async {
    final auto = AutoBackupService(service, passphraseReader: () async => null);

    final file = await auto.runIfDue(settings: settings(), prefs: prefs);

    expect(file, isNotNull);
    expect(await file!.exists(), isTrue);
    final check = await BackupService.validate(
      file,
      currentSchemaVersion: db.schemaVersion,
    );
    expect(check.isValid, isTrue, reason: check.error);
    expect(publishedCount(), 1);
  });

  test(
    'a missing passphrase is reported instead of silently succeeding',
    () async {
      final auto = AutoBackupService(
        service,
        passphraseReader: () async => null,
      );

      await expectLater(
        auto.runIfDue(settings: settings(encrypt: true), prefs: prefs),
        throwsA(
          isA<AutoBackupException>().having(
            (e) => e.message,
            'message',
            contains('passphrase'),
          ),
        ),
      );
      expect(publishedCount(), 0);
      expect(
        prefs.getInt('auto_backup_last_run'),
        isNull,
        reason: 'a failed run must not mark the job as done',
      );
    },
  );

  test(
    'a failed backup leaves previous backups untouched and does not prune',
    () async {
      await seedBackup('expense_backup_20260101_000001.db');
      await seedBackup('expense_backup_20260102_000002.db');
      final before = dir.listSync().map((e) => e.path).toList();

      final failingService = BackupService(
        db,
        databaseKeyResolver: () async => null,
        storagePreflight: (requiredBytes) async =>
            throw const InsufficientStorageException('not enough space'),
      );
      final auto = AutoBackupService(
        failingService,
        passphraseReader: () async => null,
      );

      await expectLater(
        auto.runIfDue(settings: settings(), prefs: prefs),
        throwsA(isA<InsufficientStorageException>()),
      );

      expect(
        dir.listSync().map((e) => e.path).toList(),
        containsAllInOrder(before),
        reason: 'pruning must not run when the backup failed',
      );
      expect(publishedCount(), 2);
    },
  );

  test('a successful backup is pruned to the retention count', () async {
    for (var day = 1; day <= 5; day++) {
      await seedBackup('expense_backup_2026010${day}_00000$day.db');
    }
    final auto = AutoBackupService(service, passphraseReader: () async => null);

    final file = await auto.runIfDue(settings: settings(), prefs: prefs);

    expect(file, isNotNull);
    expect(publishedCount(), AutoBackupService.keepCount);
    expect(
      File(p.join(dir.path, 'expense_backup_20260101_000001.db')).existsSync(),
      isFalse,
      reason: 'the oldest backup is pruned only after successful publication',
    );
    expect(
      File(p.join(dir.path, 'expense_backup_20260105_000005.db')).existsSync(),
      isTrue,
    );
  });

  test(
    'stale temporary files are removed and never counted as backups',
    () async {
      for (var day = 1; day <= 4; day++) {
        await seedBackup('expense_backup_2026010${day}_00000$day.db');
      }
      await seedBackup('expense_backup_20200101_000000.db.tmp-deadbeef');
      final auto = AutoBackupService(
        service,
        passphraseReader: () async => null,
      );

      await auto.runIfDue(settings: settings(), prefs: prefs);

      expect(
        File(
          p.join(dir.path, 'expense_backup_20200101_000000.db.tmp-deadbeef'),
        ).existsSync(),
        isFalse,
        reason: 'abandoned staging files are cleaned up',
      );
      // 4 old + 1 new: the temp file must not have triggered extra pruning.
      expect(publishedCount(), 5);
    },
  );

  test('is not due again within the interval and writes nothing', () async {
    final auto = AutoBackupService(service, passphraseReader: () async => null);

    final first = await auto.runIfDue(settings: settings(), prefs: prefs);
    expect(first, isNotNull);
    final second = await auto.runIfDue(settings: settings(), prefs: prefs);

    expect(second, isNull);
    expect(publishedCount(), 1);
  });

  test('disabled settings write nothing', () async {
    final auto = AutoBackupService(service, passphraseReader: () async => null);

    final file = await auto.runIfDue(
      settings: settings(enabled: false),
      prefs: prefs,
    );

    expect(file, isNull);
    expect(publishedCount(), 0);
  });
}
