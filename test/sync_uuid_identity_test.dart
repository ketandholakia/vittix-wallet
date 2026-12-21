import 'dart:convert';

import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vittix_wallet/core/database/app_database.dart'
    hide isNull, isNotNull;
import 'package:vittix_wallet/core/database/database_provider.dart';
import 'package:vittix_wallet/features/settings/presentation/settings_providers.dart';
import 'package:vittix_wallet/features/sync/data/sync_service.dart';
import 'package:vittix_wallet/features/users/presentation/active_actor_provider.dart';

/// Wallets and members are matched by uuid across devices: a peer whose local
/// row ids differ must still merge cleanly, and the receiver must never create
/// rows under the sender's device-local ids.
void main() {
  TestWidgetsFlutterBinding.ensureInitialized();

  const walletUuid = 'W-shared-uuid';
  const ownerUuid = 'M-owner-uuid';
  final seededAt = DateTime(2026, 12, 1, 10, 0, 0);

  late AppDatabase db;
  late ProviderContainer container;
  late int walletIdB;
  late int accountIdB;
  late int ownerMemberIdB;

  setUp(() async {
    SharedPreferences.setMockInitialValues({'isSimulatedSync': true});
    db = AppDatabase.forTesting(NativeDatabase.memory());

    // Device B's local wallet id is 1 — different from device A's id (2).
    walletIdB = await db
        .into(db.wallets)
        .insert(
          WalletsCompanion.insert(
            name: 'Shared',
            uuid: const Value(walletUuid),
          ),
        );
    accountIdB = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            walletId: Value(walletIdB),
            name: 'Owner B',
            type: AccountType.bank,
            icon: 0,
            color: '000000',
          ),
        );
    ownerMemberIdB = await db
        .into(db.walletMembers)
        .insert(
          WalletMembersCompanion.insert(
            walletId: walletIdB,
            accountId: accountIdB,
            role: WalletRole.owner,
            uuid: const Value(ownerUuid),
          ),
        );
    // A second owner: the remote demotion of the first must not trip the
    // last-owner guard.
    final accountIdB2 = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            walletId: Value(walletIdB),
            name: 'Owner 2 B',
            type: AccountType.bank,
            icon: 0,
            color: '0000FF',
          ),
        );
    await db
        .into(db.walletMembers)
        .insert(
          WalletMembersCompanion.insert(
            walletId: walletIdB,
            accountId: accountIdB2,
            role: WalletRole.owner,
            uuid: const Value('M-owner-2-uuid'),
          ),
        );

    final selectedMember = await (db.select(
      db.walletMembers,
    )..where((m) => m.id.equals(ownerMemberIdB))).getSingle();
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

  Map<String, dynamic> deviceAPayload() {
    // The remote edit is newer than anything on device B, so LWW picks it up.
    final remoteEditedAt = DateTime.now().add(const Duration(hours: 1));
    return {
      'accounts': <dynamic>[],
      'categories': <dynamic>[],
      'transactions': <dynamic>[],
      'budgets': <dynamic>[],
      'recurring_transactions': <dynamic>[],
      'loans': <dynamic>[],
      'peer_debts': <dynamic>[],
      'wallets': <dynamic>[
        {
          // Device A's local id is 2; only the uuid matches device B.
          'id': 2,
          'uuid': walletUuid,
          'name': 'Shared (renamed on A)',
          'type': 'personal',
          'createdByAccountId': null,
          'createdAt': seededAt.millisecondsSinceEpoch,
          'updatedAt': remoteEditedAt.millisecondsSinceEpoch,
        },
      ],
      'wallet_members': <dynamic>[
        {
          // Same person as device B's member 1, A-local id 501.
          'id': 501,
          'uuid': ownerUuid,
          'walletId': 2,
          'accountId': 900,
          'userId': null,
          'role': 'admin',
          'joinedAt': seededAt.millisecondsSinceEpoch,
          'isActive': true,
          // v25 watermarks: without them the peer's edit loses LWW to this
          // device's own echo.
          'updatedAt': remoteEditedAt.millisecondsSinceEpoch,
        },
        {
          // A new member B does not know yet, A-local id 502.
          'id': 502,
          'uuid': 'M-new-uuid',
          'walletId': 2,
          'accountId': 901,
          'userId': null,
          'role': 'member',
          'joinedAt': seededAt.millisecondsSinceEpoch,
          'isActive': true,
          'updatedAt': remoteEditedAt.millisecondsSinceEpoch,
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
    };
  }

  test(
    'wallet and members merge by uuid across differing device-local ids',
    () async {
      final prefs = await SharedPreferences.getInstance();
      await prefs.setString(
        'simulated_server_state',
        jsonEncode(deviceAPayload()),
      );

      final notifier = container.read(syncStateProvider.notifier);
      await notifier.performSync();
      expect(container.read(syncStateProvider).status, SyncStatus.success);
      final prefsNow = await SharedPreferences.getInstance();
      // ignore: avoid_print
      print(
        'SERVER WALLETS: ${(jsonDecode(prefsNow.getString('simulated_server_state')!) as Map<String, dynamic>)['wallets']}',
      );

      // The wallet keeps device B's local id but takes the remote name.
      final wallets = await db.select(db.wallets).get();
      expect(wallets, hasLength(1));
      expect(wallets.single.id, walletIdB);
      expect(wallets.single.uuid, walletUuid);
      expect(wallets.single.name, 'Shared (renamed on A)');

      // The existing member keeps its local id, account binding and wallet
      // scope, but takes the remote role.
      final members = await db.select(db.walletMembers).get();
      final owner = members.where((m) => m.uuid == ownerUuid).single;
      expect(owner.id, ownerMemberIdB);
      expect(owner.role, WalletRole.admin);
      expect(owner.walletId, walletIdB);
      expect(
        owner.accountId,
        members.where((m) => m.id == ownerMemberIdB).single.accountId,
      );

      // A member unknown on this device whose payload carries no accountUuid
      // cannot be materialised: the account binding belongs to the sender's
      // database and there is nothing to resolve it against.
      expect(members.where((m) => m.uuid == 'M-new-uuid'), isEmpty);
    },
  );

  test('a remote member with a resolvable accountUuid joins locally', () async {
    // The sender's new member is bound to an account this device knows (same
    // uuid, e.g. synced earlier or restored) — the receiver can resolve the
    // binding device-independently and materialise the membership.
    final localAccount = await (db.select(
      db.accounts,
    )..where((a) => a.id.equals(accountIdB))).getSingle();
    final payload = deviceAPayload();
    (payload['wallet_members'] as List<dynamic>)[1]['accountUuid'] =
        localAccount.uuid;

    final prefs = await SharedPreferences.getInstance();
    await prefs.setString('simulated_server_state', jsonEncode(payload));

    final notifier = container.read(syncStateProvider.notifier);
    await notifier.performSync();
    expect(container.read(syncStateProvider).status, SyncStatus.success);

    final members = await db.select(db.walletMembers).get();
    final joined = members.where((m) => m.uuid == 'M-new-uuid').single;
    expect(joined.role, WalletRole.member);
    expect(joined.walletId, walletIdB);
    // Fresh local row id (the sender's 502 is device-local), bound to the
    // locally-resolved account.
    expect(joined.id, isNot(502));
    expect(joined.accountId, localAccount.id);
  });
}
