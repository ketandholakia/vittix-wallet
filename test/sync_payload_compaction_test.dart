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

/// Payload compaction (schema v25): the per-table cutoff filters only push
/// rows whose `updatedAt` is newer than the last sync, and the merge only
/// applies remote rows newer than that cutoff.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const walletUuid = 'W-compact-uuid';
  final cutoff = DateTime(2026, 12, 15, 12, 0, 0);
  final beforeCutoff = DateTime(2026, 12, 10);
  final afterCutoff = DateTime(2026, 12, 20);

  late AppDatabase db;
  late ProviderContainer container;
  late int walletId;

  setUp(() async {
    SharedPreferences.setMockInitialValues({
      'isSimulatedSync': true,
      'lastSyncTime': cutoff.toIso8601String(),
    });
    db = AppDatabase.forTesting(NativeDatabase.memory());

    walletId = await db
        .into(db.wallets)
        .insert(
          WalletsCompanion.insert(
            name: 'Compact Wallet',
            uuid: const Value(walletUuid),
          ),
        );
    final accountId = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            walletId: Value(walletId),
            name: 'Account',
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
            uuid: const Value('M-owner-uuid'),
          ),
        );
    // A second owner so the remote demotion in the second test does not trip
    // the last-owner guard.
    final accountId2 = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            walletId: Value(walletId),
            name: 'Second owner account',
            type: AccountType.bank,
            icon: 0,
            color: 'FFFFFF',
          ),
        );
    await db
        .into(db.walletMembers)
        .insert(
          WalletMembersCompanion.insert(
            walletId: walletId,
            accountId: accountId2,
            role: WalletRole.owner,
            uuid: const Value('M-owner-2-uuid'),
          ),
        );

    final selectedMember = (await db.walletDao.getMembersForWallet(
      walletId,
    )).first;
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
    // Ensure the prefs-backed providers (lastSync cutoff) resolve before the
    // notifier chain reads them.
    await container.read(sharedPreferencesProvider.future);
  });

  tearDown(() async {
    await db.close();
    container.dispose();
  });

  Future<Map<String, dynamic>> serverMembersAfterSync() async {
    await container.read(syncStateProvider.notifier).performSync();
    expect(container.read(syncStateProvider).status, SyncStatus.success);
    final prefs = await SharedPreferences.getInstance();
    final state =
        jsonDecode(prefs.getString('simulated_server_state')!)
            as Map<String, dynamic>;
    return {
      for (final row in state['wallet_members'] as List<dynamic>)
        ((row as Map<String, dynamic>)['uuid'] as String): row,
    };
  }

  test(
    'local rows older than the cutoff are not pushed, newer ones are',
    () async {
      // Fresh member: pushed.
      final freshAccountId = await db
          .into(db.accounts)
          .insert(
            AccountsCompanion.insert(
              walletId: Value(walletId),
              name: 'Fresh member account',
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
              accountId: freshAccountId,
              role: WalletRole.member,
              uuid: const Value('M-fresh-uuid'),
            ),
          );
      // Stale member: its watermark is rolled back under the cutoff, so the
      // payload filter must exclude it.
      final staleAccountId = await db
          .into(db.accounts)
          .insert(
            AccountsCompanion.insert(
              walletId: Value(walletId),
              name: 'Stale member account',
              type: AccountType.bank,
              icon: 0,
              color: '000000',
            ),
          );
      final staleId = await db
          .into(db.walletMembers)
          .insert(
            WalletMembersCompanion.insert(
              walletId: walletId,
              accountId: staleAccountId,
              role: WalletRole.member,
              uuid: const Value('M-stale-uuid'),
            ),
          );
      await db.customStatement(
        'UPDATE wallet_members SET updated_at = ? WHERE id = ?',
        [beforeCutoff.millisecondsSinceEpoch ~/ 1000, staleId],
      );

      final members = await serverMembersAfterSync();
      expect(members.containsKey('M-fresh-uuid'), isTrue);
      expect(members.containsKey('M-stale-uuid'), isFalse);
    },
  );

  test(
    'remote rows older than the cutoff are not applied, newer ones are',
    () async {
      // Both remote rows target the same local member; only the newer one
      // may land. The remote member's accountId is device-local to the peer
      // and must not override the local binding.
      final localOwner = await (db.select(
        db.walletMembers,
      )..where((m) => m.uuid.equals('M-owner-uuid'))).getSingle();

      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        'simulated_server_state',
        jsonEncode({
          'accounts': <dynamic>[],
          'categories': <dynamic>[],
          'transactions': <dynamic>[],
          'budgets': <dynamic>[],
          'recurring_transactions': <dynamic>[],
          'loans': <dynamic>[],
          'peer_debts': <dynamic>[],
          'wallets': <dynamic>[],
          'wallet_members': <dynamic>[
            {
              'id': 501,
              'uuid': 'M-owner-uuid',
              'walletId': walletId,
              'accountId': 900,
              'userId': null,
              'role': 'member',
              'joinedAt': beforeCutoff.millisecondsSinceEpoch,
              'updatedAt': beforeCutoff.millisecondsSinceEpoch,
            },
            {
              'id': 502,
              'uuid': 'M-owner-uuid',
              'walletId': walletId,
              'accountId': 901,
              'userId': null,
              'role': 'viewer',
              'joinedAt': afterCutoff.millisecondsSinceEpoch,
              'updatedAt': afterCutoff.millisecondsSinceEpoch,
            },
          ],
          'wallet_invitations': <dynamic>[],
          'wallet_activities': <dynamic>[],
          'wallet_notifications': <dynamic>[],
          'wallet_notification_preferences': <dynamic>[],
          'wallet_goals': <dynamic>[],
          'wallet_goal_contributions': <dynamic>[],
          'wallet_allowances': <dynamic>[],
          'wallet_allowance_payments': <dynamic>[],
          'wallet_goal_schedules': <dynamic>[],
          'wallet_bills': <dynamic>[],
          'wallet_expense_splits': <dynamic>[],
          'wallet_settlements': <dynamic>[],
          'deletions': <dynamic>[],
        }),
      );

      await container.read(syncStateProvider.notifier).performSync();
      expect(container.read(syncStateProvider).status, SyncStatus.success);

      final applied = await (db.select(
        db.walletMembers,
      )..where((m) => m.id.equals(localOwner.id))).getSingle();
      // The pre-cutoff demotion never arrived; the post-cutoff one did. The
      // local account binding survived the merge.
      expect(applied.role, WalletRole.viewer);
      expect(applied.accountId, localOwner.accountId);
    },
  );
}
