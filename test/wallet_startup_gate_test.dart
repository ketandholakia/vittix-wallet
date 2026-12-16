import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vittix_wallet/core/database/app_database.dart' hide Column;
import 'package:vittix_wallet/core/presentation/wallet_startup_gate.dart';
import 'package:vittix_wallet/features/settings/presentation/settings_providers.dart';

class _FailingWalletDao extends WalletDao {
  _FailingWalletDao(super.db);

  bool fail = true;

  @override
  Future<int?> resolveLocalWalletId(int? preferredId) async {
    if (fail) {
      throw StateError('Simulated wallet resolution failure');
    }
    return super.resolveLocalWalletId(preferredId);
  }
}

void main() {
  late AppDatabase db;
  late _FailingWalletDao dao;
  late CurrentWalletIdNotifier notifier;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    await db
        .into(db.wallets)
        .insert(
          const WalletsCompanion(id: Value(42), name: Value('Existing wallet')),
        );
    dao = _FailingWalletDao(db);
    notifier = CurrentWalletIdNotifier(null, dao);
  });

  tearDown(() async {
    notifier.dispose();
    await db.close();
  });

  test(
    'explicit wallet resolution reports failure and succeeds on retry',
    () async {
      await expectLater(notifier.revalidate(), throwsStateError);
      expect(notifier.state, 0);
      expect((await db.select(db.wallets).get()).single.id, 42);
      dao.fail = false;
      await notifier.revalidate();
      expect(notifier.state, 42);
    },
  );

  testWidgets(
    'failed resolution hides wallet content and background work until retry succeeds',
    (tester) async {
      var backgroundRuns = 0;
      var attempts = 0;
      var fail = true;
      await tester.pumpWidget(
        MaterialApp(
          home: WalletStartupGate(
            initialize: () async {
              attempts++;
              if (fail) {
                throw StateError('Simulated startup failure');
              }
            },
            onReady: () async {
              backgroundRuns++;
            },
            loading: const Text('Loading wallet'),
            child: const Text('Wallet content'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Could not load your wallet'), findsOneWidget);
      expect(find.text('Retry'), findsOneWidget);
      expect(find.text('Wallet content'), findsNothing);
      expect(backgroundRuns, 0);
      fail = false;
      await tester.tap(find.text('Retry'));
      await tester.pumpAndSettle();
      expect(find.text('Wallet content'), findsOneWidget);
      expect(find.text('Retry'), findsNothing);
      expect(attempts, 2);
      expect(backgroundRuns, 1);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'a background failure does not hide a successfully initialized wallet',
    (tester) async {
      await tester.pumpWidget(
        MaterialApp(
          home: WalletStartupGate(
            initialize: () async {},
            onReady: () async => throw StateError('Background job failed'),
            loading: const Text('Loading wallet'),
            child: const Text('Wallet content'),
          ),
        ),
      );
      await tester.pumpAndSettle();
      expect(find.text('Wallet content'), findsOneWidget);
      expect(find.text('Retry'), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
