import 'package:drift/native.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:shared_preferences/shared_preferences.dart';
import 'package:vittix_wallet/core/database/app_database.dart'
    hide isNull, isNotNull;
import 'package:vittix_wallet/core/database/database_provider.dart';
import 'package:vittix_wallet/core/providers/repository_providers.dart';
import 'package:vittix_wallet/features/settings/presentation/settings_providers.dart';
import 'package:vittix_wallet/features/users/presentation/active_actor_provider.dart';
import 'package:vittix_wallet/features/family/presentation/wallet_invitation_screen.dart';

void main() {
  late AppDatabase db;
  late ProviderContainer container;
  late WalletMember owner;
  late WalletMember viewer;

  setUp(() async {
    SharedPreferences.setMockInitialValues({});
    db = AppDatabase.forTesting(NativeDatabase.memory());
    owner = await db.walletDao.createLocalWallet(
      name: 'One',
      ownerName: 'Alice',
    );
    final account = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            walletId: Value(owner.walletId),
            name: 'Viewer bridge',
            type: AccountType.cash,
            icon: 0,
            color: '000000',
          ),
        );
    final id = await db
        .into(db.walletMembers)
        .insert(
          WalletMembersCompanion.insert(
            walletId: owner.walletId,
            accountId: account,
            role: WalletRole.viewer,
          ),
        );
    viewer = await (db.select(
      db.walletMembers,
    )..where((m) => m.id.equals(id))).getSingle();
    container = ProviderContainer(
      overrides: [
        databaseProvider.overrideWithValue(db),
        currentWalletIdProvider.overrideWith(
          (ref) =>
              CurrentWalletIdNotifier(null)
                ..forceSetStateForTest(owner.walletId),
        ),
      ],
    );
    await container.read(sharedPreferencesProvider.future);
  });
  tearDown(() async {
    container.dispose();
    await db.close();
  });

  test(
    'no selection does not infer first owner and production writes deny',
    () async {
      expect(await container.read(activeActorProvider.future), isNull);
      await expectLater(
        container
            .read(debtsRepositoryProvider)
            .createPeerDebt(
              name: 'Peer',
              type: PeerDebtType.lent,
              amount: 1,
              date: DateTime(2026),
              note: '',
            ),
        throwsA(isA<WalletPermissionDeniedException>()),
      );
      await expectLater(
        db.walletDao.deleteWallet(owner.walletId),
        throwsA(isA<WalletPermissionDeniedException>()),
      );
      expect(await db.select(db.wallets).get(), hasLength(1));
      await expectLater(
        container
            .read(walletInvitationRepositoryProvider)
            .createInvitation(
              walletId: owner.walletId,
              invitedAccountId: viewer.accountId,
              role: WalletRole.member,
              invitedByAccountId: owner.accountId,
            ),
        throwsA(isA<WalletPermissionDeniedException>()),
      );
    },
  );

  test('selected viewer cannot impersonate owner through bound DAO', () async {
    container
            .read(selectedActorMemberIdProvider(owner.walletId).notifier)
            .state =
        viewer.id;
    expect((await container.read(activeActorProvider.future))!.id, viewer.id);
    await expectLater(
      container
          .read(activeWalletDaoProvider)
          .checkPermission(
            walletId: owner.walletId,
            actorAccountId: owner.accountId,
            permissionCheck: (s, r) => s.canManageDebts(r),
          ),
      throwsA(isA<WalletPermissionDeniedException>()),
    );
  });

  test(
    'explicit owner flows into provider writes and real-user audit attribution',
    () async {
      container
              .read(selectedActorMemberIdProvider(owner.walletId).notifier)
              .state =
          owner.id;
      await container.read(activeActorProvider.future);
      final id = await container
          .read(debtsRepositoryProvider)
          .createPeerDebt(
            name: 'Peer',
            type: PeerDebtType.lent,
            amount: 1,
            date: DateTime(2026),
            note: '',
          );
      expect(await db.walletDao.getPeerDebtById(id, owner.walletId), isNotNull);
      final events = await db.walletDao.getActivityForWallet(owner.walletId);
      expect(
        events.firstWhere((e) => e.action == 'PEER_DEBT_CREATED').actorUserId,
        owner.userId,
      );
    },
  );

  test('wallet switch never carries another wallet member as actor', () async {
    container
            .read(selectedActorMemberIdProvider(owner.walletId).notifier)
            .state =
        owner.id;
    await container.read(activeActorProvider.future);
    final other = await db.walletDao.createLocalWallet(
      name: 'Two',
      ownerName: 'Bob',
    );
    container
        .read(currentWalletIdProvider.notifier)
        .forceSetStateForTest(other.walletId);
    container
            .read(selectedActorMemberIdProvider(other.walletId).notifier)
            .state =
        owner.id;
    expect(await container.read(activeActorProvider.future), isNull);
    await expectLater(
      container.read(activeWalletDaoProvider).deleteWallet(other.walletId),
      throwsA(isA<WalletPermissionDeniedException>()),
    );
  });

  test(
    'stale selected membership is rechecked on every authorization',
    () async {
      final dao = WalletDao.forActor(db, owner.walletId, owner);
      await (db.update(db.walletMembers)..where((m) => m.id.equals(owner.id)))
          .write(const WalletMembersCompanion(isActive: Value(false)));
      await expectLater(
        dao.checkPermission(
          walletId: owner.walletId,
          permissionCheck: (s, r) => s.canManageDebts(r),
        ),
        throwsA(isA<WalletPermissionDeniedException>()),
      );
    },
  );

  test(
    'invitation management keeps selected membership when accounts are shared',
    () async {
      container
              .read(selectedActorMemberIdProvider(owner.walletId).notifier)
              .state =
          owner.id;
      await container.read(activeActorProvider.future);
      final invitationId = await container
          .read(walletInvitationRepositoryProvider)
          .createInvitation(
            walletId: owner.walletId,
            invitedAccountId: viewer.accountId,
            role: WalletRole.member,
            invitedByAccountId: owner.accountId,
          );
      final sharedViewerId = await db
          .into(db.walletMembers)
          .insert(
            WalletMembersCompanion.insert(
              walletId: owner.walletId,
              accountId: owner.accountId,
              role: WalletRole.viewer,
            ),
          );
      container
              .read(selectedActorMemberIdProvider(owner.walletId).notifier)
              .state =
          sharedViewerId;
      await container.read(activeActorProvider.future);
      final viewerRepository = container.read(
        walletInvitationRepositoryProvider,
      );
      await expectLater(
        viewerRepository.createInvitation(
          walletId: owner.walletId,
          invitedAccountId: viewer.accountId,
          role: WalletRole.member,
          invitedByAccountId: owner.accountId,
        ),
        throwsA(isA<WalletPermissionDeniedException>()),
      );
      await expectLater(
        viewerRepository.revokeInvitation(
          invitationId: invitationId,
          activeAccountId: owner.accountId,
          walletId: owner.walletId,
        ),
        throwsA(isA<WalletPermissionDeniedException>()),
      );
      expect(
        (await db.walletDao.getInvitationById(invitationId))!.status,
        WalletInvitationStatus.pending,
      );
      expect(await db.select(db.walletInvitations).get(), hasLength(1));

      container
              .read(selectedActorMemberIdProvider(owner.walletId).notifier)
              .state =
          owner.id;
      await container.read(activeActorProvider.future);
      await container
          .read(walletInvitationRepositoryProvider)
          .revokeInvitation(
            invitationId: invitationId,
            activeAccountId: owner.accountId,
            walletId: owner.walletId,
          );
      expect(
        (await db.walletDao.getInvitationById(invitationId))!.status,
        WalletInvitationStatus.revoked,
      );
      final events = await db.walletDao.getActivityForWallet(owner.walletId);
      expect(
        events.firstWhere((e) => e.action == 'INVITATION_REVOKED').actorUserId,
        owner.userId,
      );
    },
  );

  test('bootstrap creates only new wallets and validates names', () async {
    final before = await db.select(db.wallets).get();
    await expectLater(
      db.walletDao.createLocalWallet(name: '', ownerName: 'Alice'),
      throwsArgumentError,
    );
    expect(await db.select(db.wallets).get(), before);
    final member = await db.walletDao.createLocalWallet(
      name: 'New',
      ownerName: 'Bob',
    );
    expect(member.walletId, isNot(owner.walletId));
    expect(member.userId, isNotNull);
    expect(member.role, WalletRole.owner);
  });

  test(
    'merchant mapping permission uses the selected member even with a shared legacy account',
    () async {
      final id = await db
          .into(db.walletMembers)
          .insert(
            WalletMembersCompanion.insert(
              walletId: owner.walletId,
              accountId: owner.accountId,
              role: WalletRole.viewer,
            ),
          );
      container
              .read(selectedActorMemberIdProvider(owner.walletId).notifier)
              .state =
          id;
      await container.read(activeActorProvider.future);
      await expectLater(
        container
            .read(activeSmsParsingDaoProvider)
            .insertMerchantMapping(
              MerchantMappingsCompanion.insert(
                walletId: owner.walletId,
                originalPattern: 'Shop',
                cleanName: 'Shop',
              ),
              authorizedWalletId: owner.walletId,
              actorAccountId: owner.accountId,
            ),
        throwsA(isA<WalletPermissionDeniedException>()),
      );
    },
  );
}
