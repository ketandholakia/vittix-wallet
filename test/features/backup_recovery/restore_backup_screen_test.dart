/// Widget tests for [RestoreBackupScreen] (M1.4A Step D).
library;

///
/// The restore flow is the destructive path of the feature, so these tests
/// pin: explicit confirmation before any restore, byte-exact passwords,
/// single submission, honest progress (no fabricated percentage), and every
/// result state including rollback outcomes.
///
/// The controller is a recording stub so every result variant can be driven
/// without running real crypto; coordinator-level behavior is covered by
/// `restore_coordinator_test.dart` and the lifecycle tests in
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
import 'package:vittix_wallet/features/backup_recovery/presentation/restore_backup_screen.dart';

import 'test_fakes.dart';

void main() {
  late Directory tempDir;
  late Directory docsDir;
  late StubBackupRecoveryController controller;
  late FakeBackupService fakeBackupService;
  late FakeRestoreCoordinator fakeCoordinator;
  late FakeFilePicker fakePicker;
  late File v2File;
  late File v1File;
  late File unknownFile;
  late File plainFile;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('vittix_restore_screen');
    docsDir = await Directory.systemTemp.createTemp('vittix_restore_docs');
    FakePathProviderPlatform.install(tempDir: tempDir, docsDir: docsDir);

    v2File = File('${tempDir.path}/portable.enc');
    await v2File.writeAsBytes(utf8.encode('VITTIXENC2') + List.filled(64, 1));
    v1File = File('${tempDir.path}/device.enc');
    await v1File.writeAsBytes(utf8.encode('VITTIXENC1') + List.filled(64, 2));
    unknownFile = File('${tempDir.path}/unknown.bin');
    await unknownFile.writeAsBytes(utf8.encode('NOT A BACKUP FILE AT ALL'));
    plainFile = File('${tempDir.path}/plain.db');
    await plainFile.writeAsBytes(
      utf8.encode('SQLite format 3') + List.filled(32, 0),
    );
  });

  setUp(() {
    fakeBackupService = FakeBackupService(
      AppDatabase.forTesting(NativeDatabase.memory()),
    );
    fakeCoordinator = FakeRestoreCoordinator();
    controller = StubBackupRecoveryController(
      backupService: fakeBackupService,
      restoreCoordinator: fakeCoordinator,
    );
    fakePicker = FakeFilePicker();
    FilePicker.platform = fakePicker;
  });

  Object? poppedResult;

  Future<void> pumpScreen(WidgetTester tester) async {
    poppedResult = null;
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...databaseOnlyOverrides(),
          backupRecoveryControllerProvider.overrideWithValue(controller),
        ],
        child: MaterialApp(
          home: Builder(
            builder: (context) => TextButton(
              onPressed: () async {
                poppedResult = await Navigator.of(context).push<bool>(
                  MaterialPageRoute<bool>(
                    builder: (_) => const RestoreBackupScreen(),
                  ),
                );
              },
              child: const Text('open-restore'),
            ),
          ),
        ),
      ),
    );
    await tester.tap(find.text('open-restore'));
    await tester.pumpAndSettle();

    // Pre-warm the database-key providers the way app startup does, so the
    // screen's `ref.read(databaseKeyProvider)` sees resolved data.
    final container = ProviderScope.containerOf(
      tester.element(find.byType(RestoreBackupScreen)),
    );
    await container.read(databaseOpenPlanProvider.future);
    await container.read(databaseKeyProvider.future);
  }

  bool formatDetected(WidgetTester tester) {
    final finder = find.textContaining('Format:');
    if (finder.evaluate().isEmpty) return false;
    final text = tester.firstWidget<Text>(finder).data;
    return text != null && !text.endsWith('Detecting…');
  }

  Future<void> pick(WidgetTester tester, File file) async {
    fakePicker.result = FakeFilePicker.single(file);
    await tester.tap(find.text('Select backup file'));
    // `_detectFormat` reads the file header with real async I/O; runAsync
    // windows + polling make the hand-off into the fake-async zone
    // deterministic.
    for (var i = 0; i < 50; i++) {
      await tester.runAsync(
        () => Future<void>.delayed(const Duration(milliseconds: 20)),
      );
      await tester.pump();
      if (formatDetected(tester)) break;
    }
    await tester.pumpAndSettle();
  }

  Future<void> cancelPick(WidgetTester tester) async {
    fakePicker.result = null;
    await tester.tap(find.text('Select backup file'));
    await tester.pumpAndSettle();
  }

  /// Waits until the passphrase dialog is on screen (it opens on the frame
  /// after format detection).
  Future<void> waitForPasswordDialog(WidgetTester tester) async {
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
    expect(find.text('Backup passphrase'), findsOneWidget);
  }

  /// Submits the passphrase dialog (when shown) with the given password.
  Future<void> submitPassword(WidgetTester tester, String password) async {
    await waitForPasswordDialog(tester);
    await tester.enterText(find.byType(TextField).first, password);
    await tester.tap(find.text('Continue'));
    // First pump processes the pop; the second finishes the dialog-exit
    // animation without pumpAndSettle (the restore spinner schedules frames
    // indefinitely once the flow starts).
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 400));
  }

  // ------------------------------------------------------- file selection

  testWidgets('renders the screen with file selection', (tester) async {
    await pumpScreen(tester);

    expect(find.text('Restore Backup'), findsOneWidget);
    expect(find.text('Select backup file'), findsOneWidget);
    expect(find.byType(TextField), findsNothing);
  });

  testWidgets('file picker can be invoked', (tester) async {
    await pumpScreen(tester);

    await pick(tester, v2File);

    expect(fakePicker.pickCalls, 1);
  });

  testWidgets('file selection cancellation is handled silently', (
    tester,
  ) async {
    await pumpScreen(tester);

    await cancelPick(tester);

    expect(fakePicker.pickCalls, 1);
    expect(find.textContaining('Format:'), findsNothing);
    expect(controller.restoreCalls, isEmpty);
  });

  testWidgets('VITTIXENC2 file is recognized and asks for a password', (
    tester,
  ) async {
    await pumpScreen(tester);

    await pick(tester, v2File);

    expect(find.text('Format: VITTIXENC2'), findsOneWidget);
    expect(find.text('Type: V2 (password required)'), findsOneWidget);
    expect(find.text('Backup passphrase'), findsOneWidget);
  });

  testWidgets('VITTIXENC1 file is recognized as device-bound', (tester) async {
    await pumpScreen(tester);

    await pick(tester, v1File);

    expect(find.text('Format: VITTIXENC1'), findsOneWidget);
    expect(find.text('Type: Device-bound backup'), findsOneWidget);
    expect(find.text('Backup passphrase'), findsOneWidget);
  });

  testWidgets(
    'unsupported file shows Unknown format without a password prompt',
    (tester) async {
      await pumpScreen(tester);

      await pick(tester, unknownFile);

      expect(find.text('Format: Unknown'), findsOneWidget);
      expect(find.text('Backup passphrase'), findsNothing);
      // The destructive confirmation is still shown; the coordinator will
      // ultimately reject the format before any replacement.
      expect(
        find.text('This will replace the current application database.'),
        findsOneWidget,
      );
    },
  );

  testWidgets('plain SQLite snapshot is recognized and requires confirmation', (
    tester,
  ) async {
    await pumpScreen(tester);

    await pick(tester, plainFile);

    expect(find.text('Format: Unknown'), findsOneWidget);
    expect(find.text('Type: Plain SQLite'), findsOneWidget);
    expect(
      find.text('This will replace the current application database.'),
      findsOneWidget,
    );
  });

  testWidgets('corrupted backup is rejected with the coordinator message', (
    tester,
  ) async {
    controller.restoreOutcome = (_) =>
        const RestoreFailure('Not a recognized backup format: bad magic');
    await pumpScreen(tester);

    await pick(tester, v2File);
    await submitPassword(tester, 'pw');
    await tester.pumpAndSettle();

    expect(
      find.textContaining('Not a recognized backup format'),
      findsOneWidget,
    );
    expect(poppedResult, isNull);
  });

  testWidgets('file-picker failure produces an understandable error', (
    tester,
  ) async {
    fakePicker.error = () => Exception('read_external_storage denied');
    await pumpScreen(tester);

    await tester.tap(find.text('Select backup file'));
    await tester.pumpAndSettle();

    expect(find.textContaining('Cannot open file picker'), findsOneWidget);
    expect(controller.restoreCalls, isEmpty);
  });

  // ------------------------------------------------ password & confirmation

  testWidgets('password visibility toggle works in the dialog', (tester) async {
    await pumpScreen(tester);
    await pick(tester, v2File);
    await waitForPasswordDialog(tester);

    expect(find.byIcon(Icons.visibility_off), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, 'pw');
    await tester.tap(find.byIcon(Icons.visibility_off));
    await tester.pump();

    expect(find.byIcon(Icons.visibility), findsOneWidget);
  });

  testWidgets('password is passed byte-exactly to the controller', (
    tester,
  ) async {
    // RollbackRecovered has no post-success timers, so the pending-timer
    // invariant is not tripped at teardown.
    controller.restoreOutcome = (_) => const RollbackRecovered();
    await pumpScreen(tester);

    await pick(tester, v2File);
    await submitPassword(tester, r'  på$$ 🔐 /\\;  ');
    await tester.pumpAndSettle();

    expect(controller.restoreCalls.single.password, r'  på$$ 🔐 /\\;  ');
  });

  testWidgets('wrong password shows the controller failure message', (
    tester,
  ) async {
    controller.restoreOutcome = (_) =>
        const RestoreFailure('Incorrect passphrase or corrupted container');
    await pumpScreen(tester);

    await pick(tester, v2File);
    await submitPassword(tester, 'wrong');
    await tester.pumpAndSettle();

    expect(
      find.text('Incorrect passphrase or corrupted container'),
      findsOneWidget,
    );
    expect(controller.restoreCalls, hasLength(1));
  });

  testWidgets('destructive confirmation is required before restore', (
    tester,
  ) async {
    await pumpScreen(tester);

    // Picking a plaintext file never auto-restores: confirmation + password
    // dialogs must both be completed first.
    await pick(tester, plainFile);
    expect(controller.restoreCalls, isEmpty);

    await tester.tap(find.text('Restore'));
    await tester.pump();
    expect(controller.restoreCalls, isEmpty);

    // Default outcome replaced with a timer-free variant: this test only
    // proves the invocation gating, not the success UI.
    controller.restoreOutcome = (_) => const RollbackRecovered();
    await submitPassword(tester, 'pw');
    await tester.pumpAndSettle();
    expect(controller.restoreCalls, hasLength(1));
  });

  testWidgets('cancelling the confirmation does not invoke restoration', (
    tester,
  ) async {
    await pumpScreen(tester);

    await pick(tester, plainFile);
    await tester.tap(find.text('Cancel'));
    await tester.pump();

    expect(
      find.text('This will replace the current application database.'),
      findsNothing,
    );
    expect(controller.restoreCalls, isEmpty);
  });

  testWidgets('cancelling the password dialog does not invoke restoration', (
    tester,
  ) async {
    await pumpScreen(tester);

    await pick(tester, v2File);
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();

    expect(controller.restoreCalls, isEmpty);
  });

  testWidgets('confirming invokes the controller exactly once', (tester) async {
    controller.restoreOutcome = (_) => const RollbackRecovered();
    await pumpScreen(tester);

    await pick(tester, v2File);
    await submitPassword(tester, 'pw');
    await tester.pumpAndSettle();

    expect(controller.restoreCalls, hasLength(1));
    expect(controller.restoreCalls.single.backupFile.path, v2File.path);
  });

  testWidgets('duplicate submissions are prevented during restoration', (
    tester,
  ) async {
    final gate = Completer<void>();
    controller.restoreOutcome = (_) =>
        gate.future.then((_) => const RollbackRecovered() as RestoreResult);
    await pumpScreen(tester);

    await pick(tester, v2File);
    await submitPassword(tester, 'pw');
    await tester.pump();

    // While busy the file-selection and confirmation UI is gone.
    expect(find.text('Select backup file'), findsNothing);
    expect(find.byType(TextField), findsNothing);

    gate.complete();
    await tester.pumpAndSettle();
    expect(controller.restoreCalls, hasLength(1));
  });

  // ---------------------------------------------------------------- progress

  testWidgets(
    'progress state shows the preparing message without a fabricated percentage',
    (tester) async {
      final gate = Completer<void>();
      controller.restoreOutcome = (_) =>
          gate.future.then((_) => const RollbackRecovered() as RestoreResult);
      await pumpScreen(tester);

      await pick(tester, v2File);
      await submitPassword(tester, 'pw');
      await tester.pump();

      expect(find.byType(CircularProgressIndicator), findsOneWidget);
      expect(find.text('Preparing restore'), findsOneWidget);
      expect(find.textContaining('%'), findsNothing);

      gate.complete();
      await tester.pumpAndSettle();
    },
  );

  testWidgets('successful restore shows success then pops with result', (
    tester,
  ) async {
    await pumpScreen(tester);

    await pick(tester, v2File);
    await submitPassword(tester, 'pw');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    expect(find.text('Database restored successfully.'), findsOneWidget);

    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
    expect(poppedResult, isTrue);
  });

  testWidgets('rollback success displays a distinct recovery message', (
    tester,
  ) async {
    controller.restoreOutcome = (_) => const RollbackRecovered();
    await pumpScreen(tester);

    await pick(tester, v2File);
    await submitPassword(tester, 'pw');
    await tester.pumpAndSettle();

    expect(
      find.textContaining('previous wallet was safely recovered'),
      findsOneWidget,
    );
    expect(find.text('Recovery required'), findsNothing);
    expect(poppedResult, isNull);
  });

  testWidgets('rollback failure displays the recovery-required warning', (
    tester,
  ) async {
    controller.restoreOutcome = (_) => const RollbackFailed();
    await pumpScreen(tester);

    await pick(tester, v2File);
    await submitPassword(tester, 'pw');
    await tester.pumpAndSettle();

    expect(find.text('Recovery required'), findsOneWidget);
    expect(find.textContaining('could not be verified'), findsOneWidget);
    expect(find.textContaining('preserved on disk'), findsOneWidget);
  });

  testWidgets('unsupported schema displays an understandable error', (
    tester,
  ) async {
    controller.restoreOutcome = (_) =>
        const RestoreFailure('Backup schema version 999 is newer than 19');
    await pumpScreen(tester);

    await pick(tester, v2File);
    await submitPassword(tester, 'pw');
    await tester.pumpAndSettle();

    expect(find.textContaining('schema version 999'), findsOneWidget);
  });

  testWidgets('hard financial violation is reported', (tester) async {
    controller.restoreOutcome = (_) => const RestoreFailure(
      'Financial integrity failure: negative balance without matching debt',
    );
    await pumpScreen(tester);

    await pick(tester, v2File);
    await submitPassword(tester, 'pw');
    await tester.pumpAndSettle();

    expect(find.textContaining('Financial integrity failure'), findsOneWidget);
    expect(find.textContaining('negative balance'), findsOneWidget);
  });

  testWidgets('conversion failure is reported', (tester) async {
    controller.restoreOutcome = (_) =>
        const RestoreFailure('Failed to secure the restored database');
    await pumpScreen(tester);

    await pick(tester, v2File);
    await submitPassword(tester, 'pw');
    await tester.pumpAndSettle();

    expect(find.text('Failed to secure the restored database'), findsOneWidget);
  });

  testWidgets('reopen verification failure is reported', (tester) async {
    controller.restoreOutcome = (_) =>
        const RestoreFailure('Reopened database failed the integrity check');
    await pumpScreen(tester);

    await pick(tester, v2File);
    await submitPassword(tester, 'pw');
    await tester.pumpAndSettle();

    expect(find.textContaining('Reopened database failed'), findsOneWidget);
  });

  // ------------------------------------------------- critical safety assertions

  testWidgets('screen goes through the controller, never the live database', (
    tester,
  ) async {
    controller.restoreOutcome = (_) => const RollbackRecovered();
    await pumpScreen(tester);

    await pick(tester, v2File);
    await submitPassword(tester, 'pw');
    await tester.pumpAndSettle();

    // The only side effect is a single controller invocation carrying the
    // expected live-DB path (resolved from the documents directory); the
    // screen itself performs no file operations.
    expect(controller.restoreCalls, hasLength(1));
    expect(
      controller.restoreCalls.single.liveDbFile.path,
      '${docsDir.path}${Platform.pathSeparator}db.sqlite',
    );
    expect(controller.restoreCalls.single.destinationKey, 'dGVzdC1rZXk=');
  });

  testWidgets('restoration cannot be invoked before explicit confirmation', (
    tester,
  ) async {
    await pumpScreen(tester);

    // Nothing before file selection.
    expect(controller.restoreCalls, isEmpty);

    // Selection alone still does not restore.
    await pick(tester, v1File);
    expect(controller.restoreCalls, isEmpty);

    // Dismissing the password dialog still does not restore.
    await tester.tap(find.text('Cancel'));
    await tester.pumpAndSettle();
    expect(controller.restoreCalls, isEmpty);
  });

  testWidgets('success is displayed only after the controller completes', (
    tester,
  ) async {
    final gate = Completer<void>();
    controller.restoreOutcome = (_) =>
        gate.future.then((_) => const RestoreSuccess() as RestoreResult);
    await pumpScreen(tester);

    await pick(tester, v2File);
    await submitPassword(tester, 'pw');
    await tester.pump();
    await tester.pump(const Duration(milliseconds: 300));

    // Still running: no success message yet.
    expect(find.text('Database restored successfully.'), findsNothing);
    expect(find.text('Preparing restore'), findsOneWidget);

    gate.complete();
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Database restored successfully.'), findsOneWidget);

    // Flush the screen's post-success timers so teardown has none pending.
    await tester.pump(const Duration(seconds: 2));
    await tester.pumpAndSettle();
  });
}
