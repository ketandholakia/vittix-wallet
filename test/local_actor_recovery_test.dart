import 'package:drift/native.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vittix_wallet/core/database/app_database.dart'
    hide Column, isNull, isNotNull;
import 'package:vittix_wallet/core/database/database_provider.dart';
import 'package:vittix_wallet/core/providers/repository_providers.dart';
import 'package:vittix_wallet/features/settings/presentation/settings_providers.dart';
import 'package:vittix_wallet/features/users/presentation/active_actor_prompt.dart';
import 'package:vittix_wallet/features/users/presentation/active_actor_provider.dart';
import 'package:vittix_wallet/features/sync/data/sync_service.dart';

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  late AppDatabase db;
  ProviderContainer? container;
  const walletId = 42;
  late int accountId;
  late int transactionId;

  setUp(() async {
    SharedPreferences.setMockInitialValues({'currentWalletId': walletId});
    db = AppDatabase.forTesting(NativeDatabase.memory());
    await db
        .into(db.wallets)
        .insert(
          const WalletsCompanion(
            id: Value(walletId),
            name: Value('Existing wallet'),
          ),
        );
    accountId = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            walletId: const Value(walletId),
            name: 'Existing bank',
            type: AccountType.bank,
            icon: 0,
            color: '000000',
          ),
        );
    transactionId = await db
        .into(db.transactions)
        .insert(
          TransactionsCompanion.insert(
            walletId: const Value(walletId),
            amount: 12.34,
            date: DateTime(2026),
            type: TransactionType.expense,
            categoryId: 1,
            accountId: accountId,
          ),
        );
  });
  tearDown(() async {
    container?.dispose();
    container = null;
    await db.close();
  });

  Future<ProviderContainer> localContext() async {
    final result = ProviderContainer(
      overrides: [databaseProvider.overrideWithValue(db)],
    );
    container = result;
    await result.read(sharedPreferencesProvider.future);
    await result.read(currentWalletIdProvider.notifier).revalidate();
    return result;
  }

  Future<void> pumpPrompt(
    WidgetTester tester,
    ProviderContainer context,
  ) async {
    await tester.pumpWidget(
      UncontrolledProviderScope(
        container: context,
        child: const MaterialApp(
          home: Scaffold(
            body: ActiveActorPrompt(child: Text('Existing wallet content')),
          ),
        ),
      ),
    );
    await tester.runAsync(() async {
      await context.read(actorNamesProvider.future);
      await context.read(actorChoicesProvider.future);
      await context.read(walletHasMembershipHistoryProvider.future);
    });
    await tester.pumpAndSettle();
  }

  test(
    'startup uses state zero then resolves an existing wallet without guessing wallet one',
    () async {
      SharedPreferences.setMockInitialValues({});
      final context = ProviderContainer(
        overrides: [databaseProvider.overrideWithValue(db)],
      );
      container = context;
      final states = <int>[];
      context.listen(
        currentWalletIdProvider,
        (_, next) => states.add(next),
        fireImmediately: true,
      );
      expect(context.read(currentWalletIdProvider), 0);
      await context.read(sharedPreferencesProvider.future);
      await context.read(currentWalletIdProvider.notifier).revalidate();
      expect(context.read(currentWalletIdProvider), walletId);
      expect(states, isNot(contains(1)));
    },
  );

  test(
    'first sync resolves the real wallet while selection is still loading',
    () async {
      final owner = await db.walletDao.initializeLocalOwner(
        walletId: walletId,
        ownerName: 'Asha',
      );
      SharedPreferences.setMockInitialValues({});
      final context = ProviderContainer(
        overrides: [
          databaseProvider.overrideWithValue(db),
          activeActorProvider.overrideWith((ref) => Stream.value(owner)),
          // Simulated sync is opt-in now (the default is off).
          isSimulatedSyncProvider.overrideWith(
            (ref) => IsSimulatedSyncNotifier(null)..updateIsSimulatedSync(true),
          ),
        ],
      );
      container = context;
      expect(context.read(currentWalletIdProvider), 0);
      await context.read(activeActorProvider.future);
      await context.read(syncStateProvider.notifier).performSync();
      expect(context.read(currentWalletIdProvider), walletId);
      expect(context.read(syncStateProvider).status, SyncStatus.success);
    },
  );

  test(
    'a memberless wallet stays readable through production providers but denies writes',
    () async {
      final context = await localContext();
      expect(context.read(currentWalletIdProvider), walletId);
      expect(await context.read(activeActorProvider.future), isNull);
      final tx = await context
          .read(transactionRepositoryProvider)
          .getTransactionById(transactionId);
      expect(tx, isNotNull);
      expect(
        (await context.read(debtsRepositoryProvider).getAccounts()).single.id,
        accountId,
      );
      await expectLater(
        context.read(activeWalletDaoProvider).deleteWallet(walletId),
        throwsA(isA<WalletPermissionDeniedException>()),
      );
      expect(
        await context
            .read(currentWalletIdProvider.notifier)
            .selectWallet(walletId),
        isTrue,
      );
    },
  );

  test(
    'owner setup reuses this wallet account and leaves all financial rows intact',
    () async {
      final accounts = await db.select(db.accounts).get();
      final transactions = await db.select(db.transactions).get();
      final wallets = await db.select(db.wallets).get();
      final member = await db.walletDao.initializeLocalOwner(
        walletId: walletId,
        ownerName: ' Asha ',
      );
      expect(member.walletId, walletId);
      expect(member.accountId, accountId);
      expect(member.role, WalletRole.owner);
      expect(await db.select(db.accounts).get(), accounts);
      expect(await db.select(db.transactions).get(), transactions);
      expect(await db.select(db.wallets).get(), wallets);
      final audit = (await db.walletDao.getActivityForWallet(walletId)).single;
      expect(audit.action, 'LOCAL_OWNER_INITIALIZED');
      expect(audit.actorUserId, member.userId);
      expect((await db.select(db.users).get()).single.displayName, 'Asha');
    },
  );

  test(
    'a wallet without accounts receives a bridge in its own wallet only',
    () async {
      final emptyId = await db
          .into(db.wallets)
          .insert(const WalletsCompanion(name: Value('Empty wallet')));
      final member = await db.walletDao.initializeLocalOwner(
        walletId: emptyId,
        ownerName: 'Owner',
      );
      final account = await (db.select(
        db.accounts,
      )..where((a) => a.id.equals(member.accountId))).getSingle();
      expect(account.walletId, emptyId);
      expect(account.name, 'Cash');
      expect(await db.select(db.transactions).get(), hasLength(1));
    },
  );

  for (final active in [true, false]) {
    test(
      'any membership history blocks owner setup (active: $active)',
      () async {
        await db
            .into(db.walletMembers)
            .insert(
              WalletMembersCompanion.insert(
                walletId: walletId,
                accountId: accountId,
                role: WalletRole.viewer,
                isActive: Value(active),
              ),
            );
        await expectLater(
          db.walletDao.initializeLocalOwner(
            walletId: walletId,
            ownerName: 'Impostor',
          ),
          throwsA(isA<WalletPermissionDeniedException>()),
        );
        expect(await db.select(db.users).get(), isEmpty);
        expect(
          (await db.select(db.walletMembers).get()).single.role,
          WalletRole.viewer,
        );
      },
    );
  }

  test(
    'failed audit rolls back owner, user and bridge creation atomically',
    () async {
      final emptyId = await db
          .into(db.wallets)
          .insert(const WalletsCompanion(name: Value('Empty wallet')));
      final accounts = await db.select(db.accounts).get();
      await db.customStatement(
        "CREATE TRIGGER reject_setup BEFORE INSERT ON wallet_activities "
        "WHEN NEW.action = 'LOCAL_OWNER_INITIALIZED' BEGIN SELECT RAISE(ABORT, 'reject'); END",
      );
      await expectLater(
        db.walletDao.initializeLocalOwner(
          walletId: emptyId,
          ownerName: 'Owner',
        ),
        throwsA(isA<Exception>()),
      );
      expect(await db.select(db.users).get(), isEmpty);
      expect(await db.select(db.walletMembers).get(), isEmpty);
      expect(await db.select(db.accounts).get(), accounts);
    },
  );

  test('concurrent setup attempts create exactly one owner', () async {
    Future<bool> attempt() async {
      try {
        await db.walletDao.initializeLocalOwner(
          walletId: walletId,
          ownerName: 'Owner',
        );
        return true;
      } on WalletPermissionDeniedException {
        return false;
      }
    }

    expect(
      await Future.wait([attempt(), attempt()]),
      unorderedEquals([true, false]),
    );
    expect(await db.select(db.walletMembers).get(), hasLength(1));
    expect(await db.select(db.users).get(), hasLength(1));
  });

  testWidgets(
    'existing members require explicit selection and persist the selected actor',
    (tester) async {
      final member = await tester.runAsync(
        () => db.walletDao.initializeLocalOwner(
          walletId: walletId,
          ownerName: 'Asha',
        ),
      );
      final context = (await tester.runAsync(localContext))!;
      await pumpPrompt(tester, context);
      expect(context.read(activeActorProvider).asData?.value, isNull);
      expect(find.text('Existing wallet content'), findsOneWidget);
      expect(find.text('Set up owner'), findsNothing);
      await tester.tap(find.byType(DropdownButton<int>));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Asha (owner)').last);
      await tester.pumpAndSettle();
      await tester.runAsync(() => context.read(activeActorProvider.future));
      await tester.pumpAndSettle();
      expect(context.read(activeActorProvider).asData?.value?.id, member!.id);
      expect(
        context
            .read(sharedPreferencesProvider)
            .asData!
            .value
            .getInt('activeActorMemberId.$walletId'),
        member.id,
      );
      expect(context.read(currentWalletIdProvider), walletId);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'owner setup needs confirmation and keeps the existing wallet selected',
    (tester) async {
      final context = (await tester.runAsync(localContext))!;
      await pumpPrompt(tester, context);
      expect(find.text('Existing wallet content'), findsOneWidget);
      await tester.tap(find.text('Set up owner'));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Cancel'));
      await tester.pumpAndSettle();
      expect(
        await tester.runAsync(() => db.select(db.walletMembers).get()),
        isEmpty,
      );
      await tester.tap(find.text('Set up owner'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField), 'Asha');
      await tester.pump();
      await tester.runAsync(() async {
        await tester.tap(find.text('Confirm owner setup'));
      });
      await tester.pumpAndSettle();
      await tester.runAsync(() => context.read(activeActorProvider.future));
      await tester.pumpAndSettle();
      final actor = context.read(activeActorProvider).asData?.value;
      expect(actor, isNotNull);
      expect(actor!.walletId, walletId);
      expect(actor.accountId, accountId);
      expect(context.read(currentWalletIdProvider), walletId);
      expect(
        await tester.runAsync(() => db.select(db.transactions).get()),
        hasLength(1),
      );
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );

  testWidgets(
    'inactive membership history keeps data visible without offering owner setup',
    (tester) async {
      await tester.runAsync(
        () => db
            .into(db.walletMembers)
            .insert(
              WalletMembersCompanion.insert(
                walletId: walletId,
                accountId: accountId,
                role: WalletRole.owner,
                isActive: const Value(false),
              ),
            ),
      );
      final context = (await tester.runAsync(localContext))!;
      await pumpPrompt(tester, context);
      expect(find.text('Set up owner'), findsNothing);
      expect(
        find.text('No active members. This wallet is read-only.'),
        findsOneWidget,
      );
      expect(find.text('Existing wallet content'), findsOneWidget);
      expect(context.read(currentWalletIdProvider), walletId);
      await tester.pumpWidget(const SizedBox.shrink());
    },
  );
}
