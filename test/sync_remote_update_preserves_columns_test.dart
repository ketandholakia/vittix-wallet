import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vittix_wallet/core/database/app_database.dart';
import 'package:vittix_wallet/core/database/database_provider.dart';
import 'package:vittix_wallet/features/settings/presentation/settings_providers.dart';
import 'package:vittix_wallet/features/sync/data/sync_service.dart';
import 'package:vittix_wallet/features/users/presentation/active_actor_provider.dart';

/// A remote update applied through `replace()` must not reset columns the
/// remote payload omits: transferGroupId links transfer legs, paymentMethod
/// and refundOfId are ledger facts that would otherwise be silently erased
/// whenever an older peer edited the same transaction.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  late AppDatabase db;
  late ProviderContainer container;

  setUp(() async {
    SharedPreferences.setMockInitialValues({'isSimulatedSync': true});

    db = AppDatabase.forTesting(NativeDatabase.memory());

    final walletId = await db
        .into(db.wallets)
        .insert(const WalletsCompanion(name: Value('Sync Wallet')));
    final accountId = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            walletId: Value(walletId),
            name: 'Sync Account',
            type: AccountType.bank,
            icon: 0,
            color: '000000',
          ),
        );
    await db
        .into(db.walletMembers)
        .insert(
          WalletMembersCompanion.insert(
            walletId: walletId,
            accountId: accountId,
            role: WalletRole.owner,
          ),
        );

    final selectedMember = (await db.walletDao.getMembersForWallet(
      walletId,
    )).single;
    container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        activeActorProvider.overrideWith((ref) => Stream.value(selectedMember)),
        isSimulatedSyncProvider.overrideWith(
          (ref) => IsSimulatedSyncNotifier(null)..updateIsSimulatedSync(true),
        ),
      ],
    );
    await container.read(activeActorProvider.future);
  });

  tearDown(() async {
    await db.close();
    container.dispose();
  });

  test(
    'remote transaction update preserves transferGroupId, paymentMethod and refundOfId',
    () async {
      final localTime = DateTime(2026, 6, 1, 10, 0, 0);
      final newerTime = DateTime(2026, 6, 1, 12, 0, 0);

      final categoryUuid = 'cat-pres-1';
      await db
          .into(db.categories)
          .insert(
            CategoriesCompanion.insert(
              uuid: Value(categoryUuid),
              name: 'Food',
              icon: 1,
              color: 'FFFFFF',
              updatedAt: Value(localTime),
            ),
          );
      final accountUuid = 'acc-pres-1';
      final accountId = await db
          .into(db.accounts)
          .insert(
            AccountsCompanion.insert(
              walletId: const Value(1),
              name: 'Preserve Account',
              type: AccountType.bank,
              icon: 0,
              color: 'FFFFFF',
              uuid: Value(accountUuid),
              updatedAt: Value(localTime),
            ),
          );

      // A refund target, so the local row can carry a refundOfId link.
      final refundTarget = await db
          .into(db.transactions)
          .insert(
            TransactionsCompanion.insert(
              walletId: const Value(1),
              uuid: const Value('tx-refund-target'),
              amount: 500.0,
              date: DateTime(2026, 5, 1),
              type: TransactionType.expense,
              categoryId: 1,
              accountId: accountId,
              updatedAt: Value(localTime),
              createdAt: Value(localTime),
            ),
          );

      await db
          .into(db.transactions)
          .insert(
            TransactionsCompanion.insert(
              walletId: const Value(1),
              uuid: const Value('tx-pres-1'),
              amount: 100.0,
              date: DateTime(2026, 6, 1),
              note: const Value('[Refund] partial'),
              type: TransactionType.income,
              categoryId: 1,
              accountId: accountId,
              transferGroupId: const Value('grp-1'),
              paymentMethod: const Value('upi'),
              refundOfId: Value(refundTarget),
              updatedAt: Value(localTime),
              createdAt: Value(localTime),
            ),
          );

      // The simulated "server" holds a newer edit from an older peer whose
      // payload predates the transfer/refund columns entirely.
      final prefs = await SharedPreferences.getInstance();
      final serverState = <String, dynamic>{
        'accounts': <dynamic>[],
        'categories': <dynamic>[],
        'transactions': <dynamic>[
          {
            'uuid': 'tx-pres-1',
            'amount': 120.0,
            'date': DateTime(2026, 6, 1).millisecondsSinceEpoch,
            'note': 'remote edit',
            'type': 'income',
            'categoryUuid': categoryUuid,
            'accountUuid': accountUuid,
            'walletId': 1,
            'createdAt': localTime.millisecondsSinceEpoch,
            'updatedAt': newerTime.millisecondsSinceEpoch,
          },
        ],
        'budgets': <dynamic>[],
        'recurring_transactions': <dynamic>[],
        'deletions': <dynamic>[],
      };
      await prefs.setString('simulated_server_state', jsonEncode(serverState));

      await container.read(syncStateProvider.notifier).performSync();
      expect(container.read(syncStateProvider).status, SyncStatus.success);

      final updated = await (db.select(
        db.transactions,
      )..where((t) => t.uuid.equals('tx-pres-1'))).getSingle();
      expect(updated.amount, 120.0, reason: 'remote edit should apply');
      expect(updated.note, 'remote edit');
      expect(updated.transferGroupId, 'grp-1');
      expect(updated.paymentMethod, 'upi');
      expect(updated.refundOfId, refundTarget);
    },
  );

  test(
    'tombstones survive a sync so offline devices learn about deletions',
    () async {
      final localTime = DateTime(2026, 12, 1, 10, 0, 0);
      final doomedId = await db
          .into(db.accounts)
          .insert(
            AccountsCompanion.insert(
              walletId: const Value(1),
              name: 'Doomed Account',
              type: AccountType.bank,
              icon: 0,
              color: 'FFFFFF',
              updatedAt: Value(localTime),
            ),
          );
      await (db.delete(db.accounts)..where((a) => a.id.equals(doomedId))).go();
      var tombstones = await db.select(db.deletedRecords).get();
      expect(tombstones, hasLength(1));

      await container.read(syncStateProvider.notifier).performSync();
      expect(container.read(syncStateProvider).status, SyncStatus.success);

      // The tombstone must still exist after the sync: deleting it immediately
      // would let a device that missed the push resurrect the row.
      tombstones = await db.select(db.deletedRecords).get();
      expect(tombstones, hasLength(1));
    },
  );
}
