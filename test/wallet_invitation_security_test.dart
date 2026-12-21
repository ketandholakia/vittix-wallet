import 'support/wallet_actor_fixtures.dart';
import 'package:vittix_wallet/core/database/app_database.dart'
    hide isNotNull, isNull;
import 'package:vittix_wallet/features/family/data/wallet_invitation_repository.dart';
import 'package:flutter_test/flutter_test.dart';

import 'package:drift/native.dart';

void main() {
  late AppDatabase db;
  late WalletInvitationRepositoryImpl repository;

  // resetDatabase reseeds the default accounts with fresh autoincrement ids,
  // so resolve the real ids instead of assuming 1 and 2 (foreign keys on
  // wallet_members.accountId reject stale references).
  late int ownerAccountId;
  late int memberAccountId;
  late int thirdAccountId;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    await db.resetDatabase();
    repository = WalletInvitationRepositoryImpl(db.walletDao);
    final defaults = await db.select(db.accounts).get();
    ownerAccountId = defaults[0].id;
    memberAccountId = defaults[1].id;
    thirdAccountId = defaults.length > 2
        ? defaults[2].id
        : ownerAccountId + 100;
  });

  tearDown(() async {
    await db.close();
  });

  test(
    'createInvitation throws if actor does not have OWNER role but tries to invite OWNER',
    () async {
      // Setup
      final walletId = await db
          .into(db.wallets)
          .insert(const WalletsCompanion(name: Value('Test Wallet')));

      // Add an admin member
      await seedWalletMember(
        db.walletDao,
        WalletMembersCompanion.insert(
          walletId: walletId,
          accountId: memberAccountId,
          role: WalletRole.admin,
        ),
      );

      // Admin tries to invite another as owner
      expect(
        () => repository.createInvitation(
          walletId: walletId,
          invitedAccountId: thirdAccountId,
          role: WalletRole.owner,
          invitedByAccountId: memberAccountId,
        ),
        throwsA(
          isA<Exception>().having(
            (e) => e.toString(),
            'message',
            contains('Only OWNER can grant'),
          ),
        ),
      );
    },
  );

  test(
    'acceptInvitation fails if activeAccountId mismatches target account',
    () async {
      final walletId = await db
          .into(db.wallets)
          .insert(const WalletsCompanion(name: Value('Test Wallet')));

      // Add owner
      await seedWalletMember(
        db.walletDao,
        WalletMembersCompanion.insert(
          walletId: walletId,
          accountId: ownerAccountId,
          role: WalletRole.owner,
        ),
      );

      final invitationId = await repository.createInvitation(
        walletId: walletId,
        invitedAccountId: memberAccountId,
        role: WalletRole.member,
        invitedByAccountId: ownerAccountId, // 1 is OWNER
      );

      final invitation = await db.walletDao.getInvitationById(invitationId);
      expect(invitation, isNotNull);

      // Try to accept with accountId 3 instead of 2
      expect(
        () => repository.acceptInvitation(
          invitationId: invitationId,
          token: invitation!.token,
          activeAccountId: thirdAccountId,
          walletId: walletId,
        ),
        throwsA(
          isA<Exception>().having(
            (e) => e.toString(),
            'message',
            contains('Target account identity mismatch'),
          ),
        ),
      );
    },
  );

  test('acceptInvitation fails if token is incorrect', () async {
    final walletId = await db
        .into(db.wallets)
        .insert(const WalletsCompanion(name: Value('Test Wallet')));

    // Add owner
    await seedWalletMember(
      db.walletDao,
      WalletMembersCompanion.insert(
        walletId: walletId,
        accountId: ownerAccountId,
        role: WalletRole.owner,
      ),
    );

    final invitationId = await repository.createInvitation(
      walletId: walletId,
      invitedAccountId: memberAccountId,
      role: WalletRole.member,
      invitedByAccountId: ownerAccountId,
    );

    // Try to accept with wrong token
    expect(
      () => repository.acceptInvitation(
        invitationId: invitationId,
        token: 'invalid-token',
        activeAccountId: memberAccountId,
        walletId: walletId,
      ),
      throwsA(
        isA<Exception>().having(
          (e) => e.toString(),
          'message',
          contains('not found or invalid token'),
        ),
      ),
    );
  });

  test(
    'acceptInvitation works when correct and logs actor correctly',
    () async {
      final walletId = await db
          .into(db.wallets)
          .insert(const WalletsCompanion(name: Value('Test Wallet')));

      // Add owner
      await seedWalletMember(
        db.walletDao,
        WalletMembersCompanion.insert(
          walletId: walletId,
          accountId: ownerAccountId,
          role: WalletRole.owner,
        ),
      );

      final invitationId = await repository.createInvitation(
        walletId: walletId,
        invitedAccountId: memberAccountId,
        role: WalletRole.member,
        invitedByAccountId: ownerAccountId,
      );

      final invitation = await db.walletDao.getInvitationById(invitationId);

      await repository.acceptInvitation(
        invitationId: invitationId,
        token: invitation!.token,
        activeAccountId: memberAccountId,
        walletId: walletId,
      );

      final accepted = await db.walletDao.getInvitationById(invitationId);
      expect(accepted!.status, equals(WalletInvitationStatus.accepted));

      final activities = await db.select(db.walletActivities).get();
      final acceptLog = activities
          .where((a) => a.action == 'INVITATION_ACCEPTED')
          .first;
      expect(
        acceptLog.actorAccountId,
        equals(memberAccountId),
      ); // Target account accepted it
    },
  );

  test('revokeInvitation requires manage member permissions', () async {
    final walletId = await db
        .into(db.wallets)
        .insert(const WalletsCompanion(name: Value('Test Wallet')));

    // Account 1 is owner
    await seedWalletMember(
      db.walletDao,
      WalletMembersCompanion.insert(
        walletId: walletId,
        accountId: ownerAccountId,
        role: WalletRole.owner,
      ),
    );

    // Account 2 is just a member
    await seedWalletMember(
      db.walletDao,
      WalletMembersCompanion.insert(
        walletId: walletId,
        accountId: memberAccountId,
        role: WalletRole.member,
      ),
    );

    final invitationId = await repository.createInvitation(
      walletId: walletId,
      invitedAccountId: thirdAccountId,
      role: WalletRole.member,
      invitedByAccountId: ownerAccountId, // 1 is OWNER
    );

    // Account 2 tries to revoke
    expect(
      () => repository.revokeInvitation(
        invitationId: invitationId,
        activeAccountId: memberAccountId,
        walletId: walletId,
      ),
      throwsA(isA<WalletPermissionDeniedException>()),
    );
  });

  test('accepted invitation cannot be replayed', () async {
    final walletId = await db
        .into(db.wallets)
        .insert(const WalletsCompanion(name: Value('Test Wallet')));
    await seedWalletMember(
      db.walletDao,
      WalletMembersCompanion.insert(
        walletId: walletId,
        accountId: ownerAccountId,
        role: WalletRole.owner,
      ),
    );

    final invitationId = await repository.createInvitation(
      walletId: walletId,
      invitedAccountId: memberAccountId,
      role: WalletRole.member,
      invitedByAccountId: ownerAccountId,
    );
    final invitation = await db.walletDao.getInvitationById(invitationId);

    // First accept works
    await repository.acceptInvitation(
      invitationId: invitationId,
      token: invitation!.token,
      activeAccountId: memberAccountId,
      walletId: walletId,
    );

    // Replay fails
    expect(
      () => repository.acceptInvitation(
        invitationId: invitationId,
        token: invitation.token,
        activeAccountId: memberAccountId,
        walletId: walletId,
      ),
      throwsA(
        isA<Exception>().having(
          (e) => e.toString(),
          'message',
          contains('failed due to invalid state or concurrency conflict'),
        ),
      ),
    );
  });

  test('revoked invitation cannot be accepted', () async {
    final walletId = await db
        .into(db.wallets)
        .insert(const WalletsCompanion(name: Value('Test Wallet')));
    await seedWalletMember(
      db.walletDao,
      WalletMembersCompanion.insert(
        walletId: walletId,
        accountId: ownerAccountId,
        role: WalletRole.owner,
      ),
    );

    final invitationId = await repository.createInvitation(
      walletId: walletId,
      invitedAccountId: memberAccountId,
      role: WalletRole.member,
      invitedByAccountId: ownerAccountId,
    );

    await repository.revokeInvitation(
      invitationId: invitationId,
      activeAccountId: ownerAccountId,
      walletId: walletId,
    );
    final invitation = await db.walletDao.getInvitationById(invitationId);

    expect(
      () => repository.acceptInvitation(
        invitationId: invitationId,
        token: invitation!.token,
        activeAccountId: memberAccountId,
        walletId: walletId,
      ),
      throwsA(
        isA<Exception>().having(
          (e) => e.toString(),
          'message',
          contains('failed due to invalid state or concurrency conflict'),
        ),
      ),
    );
  });

  test('expired invitation cannot be accepted', () async {
    final walletId = await db
        .into(db.wallets)
        .insert(const WalletsCompanion(name: Value('Test Wallet')));
    await seedWalletMember(
      db.walletDao,
      WalletMembersCompanion.insert(
        walletId: walletId,
        accountId: ownerAccountId,
        role: WalletRole.owner,
      ),
    );

    // Create an invitation that expires in the past
    final invitationId = await db.walletDao.insertInvitation(
      WalletInvitationsCompanion.insert(
        walletId: walletId,
        invitedByAccountId: Value(ownerAccountId),
        accountId: memberAccountId,
        status: WalletInvitationStatus.pending,
        role: WalletRole.member,
        token: const Value('test-token'),
        expiresAt: Value(DateTime.now().subtract(const Duration(days: 1))),
      ),
    );

    expect(
      () => repository.acceptInvitation(
        invitationId: invitationId,
        token: 'test-token',
        activeAccountId: memberAccountId,
        walletId: walletId,
      ),
      throwsA(
        isA<Exception>().having(
          (e) => e.toString(),
          'message',
          contains('failed due to invalid state or concurrency conflict'),
        ),
      ),
    );
  });

  test('cross-wallet invitation manipulation is rejected', () async {
    final wallet1 = await db
        .into(db.wallets)
        .insert(const WalletsCompanion(name: Value('Wallet 1')));
    final wallet2 = await db
        .into(db.wallets)
        .insert(const WalletsCompanion(name: Value('Wallet 2')));

    await seedWalletMember(
      db.walletDao,
      WalletMembersCompanion.insert(
        walletId: wallet1,
        accountId: ownerAccountId,
        role: WalletRole.owner,
      ),
    );
    await seedWalletMember(
      db.walletDao,
      WalletMembersCompanion.insert(
        walletId: wallet2,
        accountId: ownerAccountId,
        role: WalletRole.owner,
      ),
    );

    final invitationId = await repository.createInvitation(
      walletId: wallet1,
      invitedAccountId: memberAccountId,
      role: WalletRole.member,
      invitedByAccountId: ownerAccountId,
    );
    final invitation = await db.walletDao.getInvitationById(invitationId);

    // Try to accept in context of wallet 2
    expect(
      () => repository.acceptInvitation(
        invitationId: invitationId,
        token: invitation!.token,
        activeAccountId: memberAccountId,
        walletId: wallet2,
      ),
      throwsA(
        isA<Exception>().having(
          (e) => e.toString(),
          'message',
          contains('Invitation does not belong to this wallet'),
        ),
      ),
    );
  });

  test('invitation token is absent from audit metadata', () async {
    final walletId = await db
        .into(db.wallets)
        .insert(const WalletsCompanion(name: Value('Test Wallet')));
    await seedWalletMember(
      db.walletDao,
      WalletMembersCompanion.insert(
        walletId: walletId,
        accountId: ownerAccountId,
        role: WalletRole.owner,
      ),
    );

    final invitationId = await repository.createInvitation(
      walletId: walletId,
      invitedAccountId: memberAccountId,
      role: WalletRole.member,
      invitedByAccountId: ownerAccountId,
    );
    final invitation = await db.walletDao.getInvitationById(invitationId);

    await repository.acceptInvitation(
      invitationId: invitationId,
      token: invitation!.token,
      activeAccountId: memberAccountId,
      walletId: walletId,
    );

    final activities = await db.select(db.walletActivities).get();
    final acceptLog = activities
        .where((a) => a.action == 'INVITATION_ACCEPTED')
        .first;

    expect(acceptLog.details, isNull);

    // Also explicitly check string representation just in case
    expect(acceptLog.toString().contains(invitation.token), isFalse);
  });
}
