/// Widget tests for [VerifyBackupScreen] (M1.4A Step E).
library;

///
/// The critical invariant of this screen is that verification never touches
/// the live database. Here that is pinned at the UI layer (no database
/// invalidation, no live-database side effects, no leftover candidate files);
/// the service-level proof with the real controller lives in
/// `backup_recovery_controller_test.dart`.

import 'dart:async';
import 'dart:convert';
import 'dart:io';

import 'package:drift/native.dart';
import 'package:file_picker/file_picker.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vittix_wallet/core/database/app_database.dart'
    hide
        Transaction,
        Category,
        Account,
        TransactionType,
        AccountType,
        isNull,
        isNotNull;
import 'package:vittix_wallet/core/database/database_provider.dart';
import 'package:vittix_wallet/features/backup_recovery/application/backup_recovery_providers.dart';
import 'package:vittix_wallet/features/backup_recovery/application/backup_recovery_state.dart';
import 'package:vittix_wallet/features/backup_recovery/presentation/verify_backup_screen.dart';

import 'test_fakes.dart';

void main() {
  late Directory tempDir;
  late Directory docsDir;
  late StubBackupRecoveryController controller;
  late FakeBackupService fakeBackupService;
  late FakeFilePicker fakePicker;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('vittix_verify_screen');
    docsDir = await Directory.systemTemp.createTemp('vittix_verify_docs');
    FakePathProviderPlatform.install(tempDir: tempDir, docsDir: docsDir);
  });

  setUp(() {
    fakeBackupService = FakeBackupService(
      AppDatabase.forTesting(NativeDatabase.memory()),
    );
    controller = StubBackupRecoveryController(
      backupService: fakeBackupService,
      restoreCoordinator: FakeRestoreCoordinator(),
    );
    fakePicker = FakeFilePicker();
    FilePicker.platform = fakePicker;
  });

  Future<void> pumpScreen(WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...databaseOnlyOverrides(),
          backupRecoveryControllerProvider.overrideWithValue(controller),
        ],
        child: const MaterialApp(home: VerifyBackupScreen()),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> pick(WidgetTester tester, File? file) async {
    fakePicker.result = file == null ? null : FakeFilePicker.single(file);
    await tester.tap(find.text('Select backup to verify'));
    await tester.pumpAndSettle();
  }

  File v2File() {
    final f = File('${tempDir.path}/portable.enc');
    f.writeAsBytesSync(utf8.encode('VITTIXENC2') + List.filled(64, 1));
    return f;
  }

  File v1File() {
    final f = File('${tempDir.path}/device.enc');
    f.writeAsBytesSync(utf8.encode('VITTIXENC1') + List.filled(64, 2));
    return f;
  }

  File unknownFile() {
    final f = File('${tempDir.path}/unknown.bin');
    f.writeAsBytesSync(utf8.encode('NOT A BACKUP FILE AT ALL'));
    return f;
  }

  testWidgets('renders the screen', (tester) async {
    await pumpScreen(tester);

    expect(find.text('Verify Backup'), findsOneWidget);
    expect(find.text('Select backup to verify'), findsOneWidget);
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('file picker opens', (tester) async {
    await pumpScreen(tester);

    await pick(tester, unknownFile());

    expect(fakePicker.pickCalls, 1);
  });

  testWidgets('cancellation is handled silently', (tester) async {
    await pumpScreen(tester);

    await pick(tester, null);

    expect(fakePicker.pickCalls, 1);
    expect(controller.verifyCalls, isEmpty);
    expect(find.textContaining('Verification'), findsNothing);
  });

  testWidgets('VITTIXENC2 selection asks for a password', (tester) async {
    await pumpScreen(tester);

    await pick(tester, v2File());

    expect(find.text('Backup passphrase'), findsOneWidget);
    expect(controller.verifyCalls, isEmpty);
  });

  testWidgets('VITTIXENC1 selection asks for a password', (tester) async {
    await pumpScreen(tester);

    await pick(tester, v1File());

    expect(find.text('Backup passphrase'), findsOneWidget);
    expect(controller.verifyCalls, isEmpty);
  });

  testWidgets('unsupported format is rejected without a password prompt', (
    tester,
  ) async {
    controller.verifyOutcome = (_) =>
        const VerifyFailure('Not a recognized backup format');
    await pumpScreen(tester);

    await pick(tester, unknownFile());

    // Unknown formats verify with no password (plaintext path) and fail.
    expect(controller.verifyCalls, hasLength(1));
    expect(controller.verifyCalls.single.password, isNull);
    expect(find.textContaining('Verification failed'), findsOneWidget);
  });

  testWidgets('password prompt cancel starts no verification', (tester) async {
    await pumpScreen(tester);

    await pick(tester, v2File());
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    expect(controller.verifyCalls, isEmpty);
  });

  testWidgets('password is passed byte-exactly to the controller', (
    tester,
  ) async {
    await pumpScreen(tester);

    await pick(tester, v2File());
    await tester.enterText(find.byType(TextField).first, r'  på$$ 🔐  ');
    await tester.tap(find.text('Verify'));
    await tester.pumpAndSettle();

    expect(controller.verifyCalls.single.password, r'  på$$ 🔐  ');
  });

  testWidgets('wrong password is rejected with the controller message', (
    tester,
  ) async {
    controller.verifyOutcome = (_) =>
        const VerifyFailure('Container authentication failed');
    await pumpScreen(tester);

    await pick(tester, v2File());
    await tester.enterText(find.byType(TextField).first, 'wrong');
    await tester.tap(find.text('Verify'));
    await tester.pumpAndSettle();

    expect(
      find.textContaining('Container authentication failed'),
      findsOneWidget,
    );
    expect(find.textContaining('Backup is valid'), findsNothing);
  });

  testWidgets('verification progress is visible and pick is disabled', (
    tester,
  ) async {
    final gate = Completer<VerifyResult>();
    controller.verifyOutcome = (_) => gate.future;
    await pumpScreen(tester);

    // Inline pick: pumpAndSettle would hang on the endless spinner while the
    // gated verification is pending.
    fakePicker.result = FakeFilePicker.single(unknownFile());
    await tester.tap(find.text('Select backup to verify'));
    await tester.pump();

    expect(find.byType(CircularProgressIndicator), findsOneWidget);

    // The pick button is disabled while verifying: no duplicate starts.
    await tester.tap(find.text('Select backup to verify'));
    await tester.pump();
    expect(fakePicker.pickCalls, 1);
    expect(controller.verifyCalls, hasLength(1));

    gate.complete(
      const VerifySuccess(
        'VITTIXENC2',
        19,
        'sqlite',
        '2026-11-11T09:41:00.000Z',
        [],
      ),
    );
    await tester.pumpAndSettle();
    expect(find.byType(CircularProgressIndicator), findsNothing);
  });

  testWidgets('successful verification displays the metadata', (tester) async {
    controller.verifyOutcome = (_) => const VerifySuccess(
      'VITTIXENC2',
      19,
      'sqlite',
      '2026-11-11T09:41:00.000Z',
      [],
    );
    await pumpScreen(tester);

    await pick(tester, unknownFile());
    await tester.pumpAndSettle();

    expect(find.textContaining('Backup is valid'), findsOneWidget);
    expect(find.textContaining('VITTIXENC2'), findsOneWidget);
    expect(find.textContaining('2026-11-11T09:41:00.000Z'), findsOneWidget);
  });

  testWidgets('corrupt container is rejected', (tester) async {
    controller.verifyOutcome = (_) =>
        const VerifyFailure('Container authentication failed: bad MAC');
    await pumpScreen(tester);

    await pick(tester, unknownFile());
    await tester.pumpAndSettle();

    expect(find.textContaining('bad MAC'), findsOneWidget);
    expect(find.textContaining('Backup is valid'), findsNothing);
  });

  testWidgets('invalid manifest is rejected', (tester) async {
    controller.verifyOutcome = (_) =>
        const VerifyFailure('Invalid manifest: missing payload hash');
    await pumpScreen(tester);

    await pick(tester, unknownFile());
    await tester.pumpAndSettle();

    expect(find.textContaining('Invalid manifest'), findsOneWidget);
  });

  testWidgets('invalid database is rejected', (tester) async {
    controller.verifyOutcome = (_) =>
        const VerifyFailure('Database integrity check failed');
    await pumpScreen(tester);

    await pick(tester, unknownFile());
    await tester.pumpAndSettle();

    expect(
      find.textContaining('Database integrity check failed'),
      findsOneWidget,
    );
  });

  testWidgets('hard financial violation is rejected', (tester) async {
    controller.verifyOutcome = (_) => const VerifyFailure(
      'Financial integrity failure: orphaned transaction reference',
    );
    await pumpScreen(tester);

    await pick(tester, unknownFile());
    await tester.pumpAndSettle();

    expect(find.textContaining('Financial integrity failure'), findsOneWidget);
    expect(find.textContaining('orphaned transaction'), findsOneWidget);
  });

  testWidgets('soft financial warnings are displayed with the success', (
    tester,
  ) async {
    controller.verifyOutcome = (_) => const VerifySuccess(
      'VITTIXENC2',
      19,
      'sqlite',
      '2026-11-11T09:41:00.000Z',
      ['Minor balance drift on wallet 1'],
    );
    await pumpScreen(tester);

    await pick(tester, unknownFile());
    await tester.pumpAndSettle();

    expect(find.textContaining('Backup is valid'), findsOneWidget);
    expect(find.textContaining('Warnings:'), findsOneWidget);
    expect(
      find.textContaining('Minor balance drift on wallet 1'),
      findsOneWidget,
    );
  });

  testWidgets('no live-database invalidation and no leftover candidate files', (
    tester,
  ) async {
    controller.verifyOutcome = (_) => const VerifyFailure('boom');
    await pumpScreen(tester);
    final container = ProviderScope.containerOf(
      tester.element(find.byType(VerifyBackupScreen)),
    );
    var databaseInvalidated = false;
    var openPlanInvalidated = false;
    container.listen(databaseProvider, (_, _) => databaseInvalidated = true);
    container.listen(
      databaseOpenPlanProvider,
      (_, _) => openPlanInvalidated = true,
    );

    await pick(tester, unknownFile());
    await tester.pumpAndSettle();

    // Verification must not invalidate or replace anything live.
    expect(databaseInvalidated, isFalse);
    expect(openPlanInvalidated, isFalse);

    // No temporary candidate from verification survives the flow.
    final leftovers = tempDir
        .listSync()
        .whereType<File>()
        .where((f) => f.path.contains('.verify.tmp'))
        .toList();
    expect(leftovers, isEmpty);
  });

  testWidgets('failure keeps the screen usable for another verification', (
    tester,
  ) async {
    controller.verifyOutcome = (_) => const VerifyFailure('first attempt');
    await pumpScreen(tester);

    await pick(tester, unknownFile());
    await tester.pumpAndSettle();
    expect(find.textContaining('first attempt'), findsOneWidget);

    controller.verifyOutcome = (_) => const VerifyFailure('second attempt');
    await pick(tester, unknownFile());
    await tester.pumpAndSettle();

    expect(controller.verifyCalls, hasLength(2));
    expect(find.textContaining('second attempt'), findsOneWidget);
  });
}
