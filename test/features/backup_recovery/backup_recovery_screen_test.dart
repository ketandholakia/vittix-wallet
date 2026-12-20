/// Widget tests for the Backup & Recovery entry screen (M1.4A Step B).
library;

///
/// All navigation is exercised through real [MaterialPageRoute] pushes; the
/// destination screens are rendered for real (with database providers
/// overridden so nothing touches a live database or platform channel).

import 'dart:io';

import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vittix_wallet/core/database/app_database.dart'
        // Hide drift's generated names that clash with flutter_test / widgets.
        hide
        Transaction,
        Category,
        Account,
        TransactionType,
        AccountType,
        isNull,
        isNotNull;
import 'package:vittix_wallet/core/database/database_provider.dart';
import 'package:vittix_wallet/core/services/auto_backup.dart';
import 'package:vittix_wallet/features/backup_recovery/presentation/backup_recovery_screen.dart';
import 'package:vittix_wallet/features/backup_recovery/presentation/create_backup_screen.dart';
import 'package:vittix_wallet/features/backup_recovery/presentation/restore_backup_screen.dart';
import 'package:vittix_wallet/features/backup_recovery/presentation/verify_backup_screen.dart';
import 'package:vittix_wallet/features/settings/presentation/auto_backup_screen.dart';

import 'test_fakes.dart';

void main() {
  late Directory tempDir;
  late Directory docsDir;
  late FakeBackupService fakeBackupService;

  setUpAll(() async {
    tempDir = await Directory.systemTemp.createTemp('vittix_brs_screen');
    docsDir = await Directory.systemTemp.createTemp('vittix_brs_docs');
    FakePathProviderPlatform.install(tempDir: tempDir, docsDir: docsDir);
    SharedPreferences.setMockInitialValues(<String, Object>{});
  });

  setUp(() {
    fakeBackupService = FakeBackupService(
      // The database is never opened by these tests; drift only needs an
      // executor at construction time.
      AppDatabase.forTesting(NativeDatabase.memory()),
    );
  });

  Future<void> pumpScreen(WidgetTester tester) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [
          ...databaseOnlyOverrides(),
          autoBackupServiceProvider.overrideWith(
            (ref) => AutoBackupService(
              fakeBackupService,
              passphraseReader: () async => null,
            ),
          ),
        ],
        child: const MaterialApp(home: BackupRecoveryScreen()),
      ),
    );
    await tester.pumpAndSettle();
  }

  Future<void> popWith(WidgetTester tester, Object? result) async {
    tester.state<NavigatorState>(find.byType(Navigator).first).pop(result);
    await tester.pumpAndSettle();
  }

  /// The screen body is a lazy ListView; off-screen sections must be scrolled
  /// into view before they exist in the tree.
  Future<void> scrollUntilText(WidgetTester tester, String text) async {
    await tester.scrollUntilVisible(
      find.text(text),
      200.0,
      scrollable: find.byType(Scrollable).first,
    );
    await tester.pumpAndSettle();
  }

  testWidgets('renders the screen with all sections', (tester) async {
    await pumpScreen(tester);

    expect(find.text('Backup & Recovery'), findsOneWidget);
    expect(find.text('Create backup'), findsOneWidget);
    expect(find.text('Restore backup'), findsOneWidget);
    expect(find.text('Create encrypted backup'), findsOneWidget);
    expect(find.text('Restore from backup'), findsOneWidget);
    expect(find.text('Verify backup integrity'), findsOneWidget);

    // Below-the-fold sections (lazy ListView).
    await scrollUntilText(tester, 'Verify backup');
    expect(find.text('Verify backup'), findsOneWidget);
    await scrollUntilText(tester, 'Automatic backup');
    expect(find.text('Automatic backup'), findsOneWidget);
    expect(find.text('Automatic backup settings'), findsOneWidget);
    await scrollUntilText(tester, 'Recovery information');
    expect(find.text('Recovery information'), findsOneWidget);
  });

  testWidgets('empty history shows no fabricated backup timestamp', (
    tester,
  ) async {
    await pumpScreen(tester);

    expect(find.text('No backup created yet.'), findsOneWidget);
    // No invented "last backup" date or success state.
    expect(find.textContaining('2026'), findsNothing);
    expect(find.text('Backup created successfully.'), findsNothing);
  });

  testWidgets('shows the create result after CreateBackupScreen pops true', (
    tester,
  ) async {
    await pumpScreen(tester);

    await tester.tap(find.text('Create encrypted backup'));
    await tester.pumpAndSettle();
    expect(find.byType(CreateBackupScreen), findsOneWidget);

    await popWith(tester, true);
    expect(find.text('Backup created successfully.'), findsOneWidget);
  });

  testWidgets('does not report success when CreateBackupScreen pops false', (
    tester,
  ) async {
    await pumpScreen(tester);

    await tester.tap(find.text('Create encrypted backup'));
    await tester.pumpAndSettle();
    await popWith(tester, false);

    expect(find.text('Backup created successfully.'), findsNothing);
    expect(find.text('No backup created yet.'), findsOneWidget);
  });

  testWidgets('create backup navigation works', (tester) async {
    await pumpScreen(tester);

    await tester.tap(find.text('Create encrypted backup'));
    await tester.pumpAndSettle();

    expect(find.byType(CreateBackupScreen), findsOneWidget);
  });

  testWidgets('restore backup navigation works', (tester) async {
    await pumpScreen(tester);

    await tester.tap(find.text('Restore from backup'));
    await tester.pumpAndSettle();

    expect(find.byType(RestoreBackupScreen), findsOneWidget);
  });

  testWidgets('verify backup navigation works', (tester) async {
    await pumpScreen(tester);

    await tester.tap(find.text('Verify backup integrity'));
    await tester.pumpAndSettle();

    expect(find.byType(VerifyBackupScreen), findsOneWidget);
  });

  testWidgets('automatic backup settings navigation works', (tester) async {
    await pumpScreen(tester);

    await scrollUntilText(tester, 'Automatic backup settings');
    await tester.tap(find.text('Automatic backup settings'));
    await tester.pumpAndSettle();

    expect(find.byType(AutoBackupScreen), findsOneWidget);
  });

  testWidgets('recovery information is visible and accurate', (tester) async {
    await pumpScreen(tester);

    await scrollUntilText(tester, 'Recovery information');
    expect(
      find.textContaining(
        'Portable encrypted backups can be restored on another device',
      ),
      findsOneWidget,
    );
    expect(
      find.textContaining('VITTIXENC1 backups remain supported'),
      findsOneWidget,
    );
  });

  // The screen has no in-place loading or error state today: `_busy` is only
  // ever set to false and no error branch exists. These tests pin the honest
  // observable behavior — nothing pretends to be a loading or error state.
  testWidgets('no fake loading or error state is rendered', (tester) async {
    await pumpScreen(tester);

    expect(find.byType(CircularProgressIndicator), findsNothing);
    expect(find.textContaining('Error'), findsNothing);
    expect(find.textContaining('Failed'), findsNothing);
  });
}
