/// Widget tests for [CreateBackupScreen] (M1.4A Step C).
library;

///
/// Password identity is the critical contract: whatever the user types —
/// ASCII, non-ASCII, padded — reaches the controller/service byte-exactly.
/// No real cryptography runs; the service is a recording fake.

import 'dart:async';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
// Transitive platform-interface package, imported only to install the share
// fake; not a direct dependency of the application.
// ignore: depend_on_referenced_packages
import 'package:share_plus_platform_interface/share_plus_platform_interface.dart';
import 'package:vittix_wallet/core/database/app_database.dart'
    hide
        Transaction,
        Category,
        Account,
        TransactionType,
        AccountType,
        isNull,
        isNotNull;
import 'package:vittix_wallet/core/services/backup_service.dart';
import 'package:vittix_wallet/features/backup_recovery/application/backup_recovery_controller.dart';
import 'package:vittix_wallet/features/backup_recovery/application/backup_recovery_providers.dart';
import 'package:vittix_wallet/features/backup_recovery/presentation/create_backup_screen.dart';

import 'test_fakes.dart';

void main() {
  late Directory tempDir;
  late Directory docsDir;
  late FakeBackupService fakeBackupService;
  late FakeSharePlatform fakeShare;
  late BackupRecoveryController realController;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('vittix_create_backup');
    docsDir = await Directory.systemTemp.createTemp('vittix_create_docs');
    FakePathProviderPlatform.install(tempDir: tempDir, docsDir: docsDir);
    // SharePlus.instance caches its platform once (static final), so a single
    // fake must be installed for the whole file before the first share call.
    fakeShare = FakeSharePlatform();
    SharePlatform.instance = fakeShare;
  });

  setUp(() {
    fakeShare
      ..shareCalls.clear()
      ..error = null;
    fakeBackupService = FakeBackupService(
      AppDatabase.forTesting(NativeDatabase.memory()),
    );
    fakeBackupService.onCreate = (call) async {
      // Synchronous write: real async I/O does not settle inside the
      // widget-test fake-async zone, and the artifact must exist for the
      // share step.
      final file = File(call.targetPath)..writeAsBytesSync(const [1, 2, 3]);
      return file;
    };
    realController = BackupRecoveryController(
      backupService: fakeBackupService,
      restoreCoordinator: FakeRestoreCoordinator(),
    );
  });

  Object? poppedResult;

  Future<void> pumpScreen(WidgetTester tester) async {
    poppedResult = null;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...databaseOnlyOverrides(),
          backupRecoveryControllerProvider.overrideWithValue(realController),
        ],
        child: MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                poppedResult = await Navigator.of(context).push<bool>(
                  MaterialPageRoute<bool>(
                    builder: (_) => const CreateBackupScreen(),
                  ),
                );
              },
              child: const Text('open-create'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open-create'));
    await tester.pumpAndSettle();
  }

  Future<void> openConfirmField(WidgetTester tester) async {
    await tester.tap(find.text('Confirm password'));
    await tester.pump();
  }

  Future<void> enterPasswords(
    WidgetTester tester,
    String password, {
    String? confirm,
  }) async {
    await tester.enterText(find.byType(TextField).at(0), password);
    if (confirm != null) {
      await tester.enterText(find.byType(TextField).at(1), confirm);
    }
    await tester.pump();
  }

  /// Taps the submit button and waits for the flow to finish. The
  /// `runAsync` windows let the screen's real file-I/O futures (artifact
  /// size probe, existence check) complete inside the fake-async test zone;
  /// polling makes the hand-off deterministic regardless of I/O latency.
  Future<void> runCreate(WidgetTester tester) async {
    await tester.tap(find.text('Create backup'));
    for (var i = 0; i < 50; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
      if (poppedResult != null) break;
    }
    await tester.pumpAndSettle();
  }

  testWidgets('renders screen, password field and submit action', (
    tester,
  ) async {
    await pumpScreen(tester);

    expect(find.text('Create Encrypted Backup'), findsOneWidget);
    expect(find.byType(TextField), findsOneWidget);
    expect(find.text('Password'), findsOneWidget);
    expect(find.text('Create backup'), findsOneWidget);
    // Confirmation is opt-in until the user opts in.
    expect(find.text('Confirm password'), findsOneWidget);
  });

  testWidgets('confirmation field appears on demand', (tester) async {
    await pumpScreen(tester);
    expect(find.byType(TextField), findsOneWidget);

    await openConfirmField(tester);
    expect(find.byType(TextField), findsNWidgets(2));
    expect(find.text('Confirm password'), findsOneWidget);
  });

  testWidgets('password visibility toggle works', (tester) async {
    await pumpScreen(tester);

    expect(find.byIcon(Icons.visibility_off), findsOneWidget);
    await tester.enterText(find.byType(TextField).at(0), 'secret');
    await tester.tap(find.byIcon(Icons.visibility_off));
    await tester.pump();

    expect(find.byIcon(Icons.visibility), findsOneWidget);
    expect(find.byIcon(Icons.visibility_off), findsNothing);
  });

  testWidgets(
    'confirmation visibility toggle shares the same visibility state',
    (tester) async {
      await pumpScreen(tester);
      await openConfirmField(tester);

      expect(find.byIcon(Icons.visibility_off), findsNWidgets(2));
      await tester.tap(find.byIcon(Icons.visibility_off).first);
      await tester.pump();

      // Both fields flip together (shared `_obscurePassword` state).
      expect(find.byIcon(Icons.visibility), findsNWidgets(2));
    },
  );

  testWidgets('password mismatch is rejected before any backup runs', (
    tester,
  ) async {
    await pumpScreen(tester);
    await openConfirmField(tester);
    await enterPasswords(tester, 'abc123', confirm: 'different');

    expect(find.text('Passwords do not match.'), findsOneWidget);

    await tester.tap(find.text('Create backup'));
    await tester.pump();

    expect(fakeBackupService.createCalls, isEmpty);
    expect(poppedResult, isNull);
  });

  testWidgets('mismatch indicator clears when the passwords are corrected', (
    tester,
  ) async {
    await pumpScreen(tester);
    await openConfirmField(tester);
    await enterPasswords(tester, 'abc123', confirm: 'different');
    expect(find.text('Passwords do not match.'), findsOneWidget);

    await enterPasswords(tester, 'abc123', confirm: 'abc123');
    expect(find.text('Passwords do not match.'), findsNothing);
  });

  testWidgets('empty password follows the service contract', (tester) async {
    fakeBackupService.createError = ArgumentError('Password must not be empty');
    await pumpScreen(tester);

    await runCreate(tester);

    expect(fakeBackupService.createCalls.single.password, '');
    expect(
      find.text('Password error: Password must not be empty'),
      findsOneWidget,
    );
    expect(poppedResult, isNull);
  });

  testWidgets('ASCII password is passed exactly', (tester) async {
    await pumpScreen(tester);
    await openConfirmField(tester);
    await enterPasswords(tester, r'Pa$$w0rd!#/\;', confirm: r'Pa$$w0rd!#/\;');

    await runCreate(tester);

    expect(fakeBackupService.createCalls.single.password, r'Pa$$w0rd!#/\;');
    expect(poppedResult, isTrue);
  });

  testWidgets('non-ASCII password is passed exactly', (tester) async {
    await pumpScreen(tester);
    await openConfirmField(tester);
    await enterPasswords(tester, 'påßωÖRD🔐', confirm: 'påßωÖRD🔐');

    await runCreate(tester);

    expect(fakeBackupService.createCalls.single.password, 'påßωÖRD🔐');
  });

  testWidgets('padded password is not trimmed', (tester) async {
    await pumpScreen(tester);
    await openConfirmField(tester);
    await enterPasswords(tester, '  padded  ', confirm: '  padded  ');

    await runCreate(tester);

    expect(fakeBackupService.createCalls.single.password, '  padded  ');
  });

  testWidgets('create button invokes the controller once and completes', (
    tester,
  ) async {
    await pumpScreen(tester);
    await openConfirmField(tester);
    await enterPasswords(tester, 'pass', confirm: 'pass');

    await runCreate(tester);

    expect(fakeBackupService.createCalls, hasLength(1));
    expect(
      fakeBackupService.createCalls.single.targetPath,
      startsWith(tempDir.path),
    );
    expect(poppedResult, isTrue);
  });

  testWidgets('duplicate submissions are prevented while creating', (
    tester,
  ) async {
    final gate = Completer<File>();
    fakeBackupService.onCreate = (call) => gate.future;
    await pumpScreen(tester);
    await openConfirmField(tester);
    await enterPasswords(tester, 'pass', confirm: 'pass');

    await tester.tap(find.text('Create backup'));
    await tester.pump();
    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    // The submit button is disabled while creating.
    await tester.tap(find.text('Create backup'));
    await tester.pump();
    expect(fakeBackupService.createCalls, hasLength(1));

    gate.complete(
      File('${tempDir.path}/published.enc')..writeAsBytesSync(const [1]),
    );
    // runAsync windows let the existence check + share finish.
    for (var i = 0; i < 50 && poppedResult == null; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
    }
    await tester.pumpAndSettle();
    expect(fakeBackupService.createCalls, hasLength(1));
  });

  testWidgets('loading state is visible during creation', (tester) async {
    final gate = Completer<File>();
    fakeBackupService.onCreate = (call) => gate.future;
    await pumpScreen(tester);
    await openConfirmField(tester);
    await enterPasswords(tester, 'pass', confirm: 'pass');

    expect(find.byType(CircularProgressIndicator), findsNothing);
    await tester.tap(find.text('Create backup'));
    await tester.pump();

    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    gate.completeError(const FileSystemException('cancelled', 'x'));
    await tester.pumpAndSettle();
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('successful backup shares the published artifact and pops true', (
    tester,
  ) async {
    await pumpScreen(tester);
    await openConfirmField(tester);
    await enterPasswords(tester, 'pass', confirm: 'pass');

    await runCreate(tester);

    expect(fakeShare.shareCalls, hasLength(1));
    expect(poppedResult, isTrue);
  });

  testWidgets('validation failure shows an understandable error', (
    tester,
  ) async {
    fakeBackupService.createError = const BackupValidationException(
      'Artifact failed independent verification',
    );
    await pumpScreen(tester);
    await openConfirmField(tester);
    await enterPasswords(tester, 'pass', confirm: 'pass');

    await runCreate(tester);

    expect(
      find.text('Artifact failed independent verification'),
      findsOneWidget,
    );
    expect(poppedResult, isNull);
    expect(fakeShare.shareCalls, isEmpty);
  });

  testWidgets('insufficient storage shows a storage-specific message', (
    tester,
  ) async {
    fakeBackupService.createError = const FileSystemException(
      'No space left on device',
      '/tmp/target',
    );
    await pumpScreen(tester);
    await openConfirmField(tester);
    await enterPasswords(tester, 'pass', confirm: 'pass');

    await runCreate(tester);

    expect(find.textContaining('Storage error'), findsOneWidget);
    expect(find.textContaining('No space left on device'), findsOneWidget);
    expect(poppedResult, isNull);
  });

  testWidgets('share failure does not falsely report a backup failure', (
    tester,
  ) async {
    // The encrypted artifact is already published on disk when the share
    // sheet fails; the screen must still report success.
    fakeShare.error = Exception('share sheet unavailable');
    await pumpScreen(tester);
    await openConfirmField(tester);
    await enterPasswords(tester, 'pass', confirm: 'pass');

    await runCreate(tester);

    expect(fakeShare.shareCalls, hasLength(1));
    expect(find.textContaining('Backup failed'), findsNothing);
    expect(poppedResult, isTrue);
  });

  testWidgets('export/share action runs only after successful publication', (
    tester,
  ) async {
    fakeBackupService.createError = ArgumentError('Password must not be empty');
    await pumpScreen(tester);
    await openConfirmField(tester);
    await enterPasswords(tester, 'wrong', confirm: 'wrong');

    await runCreate(tester);

    // Nothing was published, so nothing was shared.
    expect(fakeShare.shareCalls, isEmpty);
  });

  testWidgets('cancellation (back) leaves no share and no success report', (
    tester,
  ) async {
    await pumpScreen(tester);
    await openConfirmField(tester);
    await enterPasswords(tester, 'pass', confirm: 'pass');

    await tester.tap(find.byTooltip('Back'));
    await tester.pumpAndSettle();

    expect(fakeBackupService.createCalls, isEmpty);
    expect(fakeShare.shareCalls, isEmpty);
    expect(poppedResult, isNull);
  });

  testWidgets('completion pops the screen, disposing password state', (
    tester,
  ) async {
    await pumpScreen(tester);
    await openConfirmField(tester);
    await enterPasswords(tester, 'pass', confirm: 'pass');

    await runCreate(tester);

    // The screen (and its password controllers) is gone from the tree.
    expect(find.byType(CreateBackupScreen), findsNothing);
    expect(poppedResult, isTrue);
  });
}
