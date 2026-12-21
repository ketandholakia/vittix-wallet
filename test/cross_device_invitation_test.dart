import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vittix_wallet/core/database/app_database.dart'
    hide isNull, isNotNull;
import 'package:drift/drift.dart' hide isNull, isNotNull;
import 'package:vittix_wallet/features/family/data/wallet_invitation_repository.dart';
import 'package:vittix_wallet/features/family/data/wallet_invitation_service.dart';

/// Cross-device shared-wallet invitation: device A creates a wallet and an
/// invitation; the invitation row reaches device B through sync — where it
/// lands with a different local id, wallet id and account binding. Device B
/// resolves the v2 code (walletUuid + token) and accepts, binding the
/// membership to its OWN local account.
void main() {
  const walletUuid = 'W-cross-device-uuid';

  late AppDatabase dbA;
  late AppDatabase dbB;
  late int walletIdB;
  late int accountIdB;
  late WalletInvitationService serviceB;
  late WalletInvitationRepositoryImpl repoB;
  late int syncedInvitationIdB;
  late int invitationAccountIdFromA;
  late String invitationTokenFromA;

  setUp(() async {
    dbA = AppDatabase.forTesting(NativeDatabase.memory());
    dbB = AppDatabase.forTesting(NativeDatabase.memory());

    // --- Device A: shared wallet, owner, invitation for a local account.
    final walletIdA = await dbA
        .into(dbA.wallets)
        .insert(
          WalletsCompanion.insert(
            name: 'Family',
            uuid: const Value(walletUuid),
          ),
        );
    final accountIdA = await dbA
        .into(dbA.accounts)
        .insert(
          AccountsCompanion.insert(
            walletId: Value(walletIdA),
            name: 'A account',
            type: AccountType.bank,
            icon: 0,
            color: '000000',
          ),
        );
    await dbA
        .into(dbA.walletMembers)
        .insert(
          WalletMembersCompanion.insert(
            walletId: walletIdA,
            accountId: accountIdA,
            role: WalletRole.owner,
            uuid: const Value('M-A-owner'),
          ),
        );
    final repoA = WalletInvitationRepositoryImpl(dbA.walletDao);
    final invitationIdA = await repoA.createInvitation(
      walletId: walletIdA,
      invitedAccountId: accountIdA,
      role: WalletRole.member,
      invitedByAccountId: accountIdA,
    );
    final invitationA = await dbA.walletDao.getInvitationById(invitationIdA);
    invitationAccountIdFromA = invitationA!.accountId;
    invitationTokenFromA = invitationA.token;
    final code = WalletInvitationService(
      repoA,
    ).buildInvitationCode(invitationA, walletUuid: walletUuid);

    // --- Device B: the sync brought the wallet (different local id), the
    // invitation (different local id, sender's account binding) and nothing
    // else. B also has its own local identity/account from onboarding.
    walletIdB = await dbB
        .into(dbB.wallets)
        .insert(
          WalletsCompanion.insert(
            name: 'Family',
            uuid: const Value(walletUuid),
          ),
        );
    accountIdB = await dbB
        .into(dbB.accounts)
        .insert(
          AccountsCompanion.insert(
            walletId: Value(walletIdB),
            name: 'B account',
            type: AccountType.bank,
            icon: 0,
            color: 'FFFFFF',
          ),
        );
    await dbB
        .into(dbB.walletMembers)
        .insert(
          WalletMembersCompanion.insert(
            walletId: walletIdB,
            accountId: accountIdB,
            role: WalletRole.owner,
            uuid: const Value('M-B-owner'),
          ),
        );
    // What the sync upsert lands: the invitation row with A's field values
    // under B's local wallet and a fresh local id.
    syncedInvitationIdB = await dbB
        .into(dbB.walletInvitations)
        .insert(
          WalletInvitationsCompanion.insert(
            walletId: walletIdB,
            invitedByAccountId: Value(invitationAccountIdFromA),
            accountId: invitationAccountIdFromA,
            status: WalletInvitationStatus.pending,
            role: WalletRole.member,
            token: Value(invitationTokenFromA),
          ),
        );

    repoB = WalletInvitationRepositoryImpl(dbB.walletDao);
    serviceB = WalletInvitationService(repoB, walletDao: dbB.walletDao);

    // The v2 code resolves on device B even though every local id differs.
    final resolved = await serviceB.resolveInvitation(code);
    expect(resolved != null, isTrue);
    expect(resolved!.id, syncedInvitationIdB);
    expect(resolved.token, invitationTokenFromA);
  });

  tearDown(() async {
    await dbA.close();
    await dbB.close();
  });

  test(
    'device B accepts and binds the membership to its own account',
    () async {
      await repoB.acceptInvitation(
        invitationId: syncedInvitationIdB,
        token: invitationTokenFromA,
        // What the screen passes: the synced invitation's own (sender-local)
        // account binding.
        activeAccountId: invitationAccountIdFromA,
        walletId: walletIdB,
        memberAccountId: accountIdB,
      );

      final members = await dbB.select(dbB.walletMembers).get();
      final invited = members.where((m) => m.role == WalletRole.member).single;
      expect(invited.accountId, accountIdB, reason: 'B binds its own account');
      expect(invited.walletId, walletIdB);

      final invitation = await dbB.walletDao.getInvitationById(
        syncedInvitationIdB,
      );
      expect(invitation!.status, WalletInvitationStatus.accepted);
    },
  );

  test('a legacy v1 code cannot resolve on a foreign device', () async {
    // The old format carries A's local ids: on device B there is no
    // invitation with id=1 inside wallet 2, so resolution fails — which is
    // exactly why the v2 format exists.
    final legacyCode = await serviceB.resolveInvitation(
      'eyJpZCI6IDEsICJ3YWxsZXRJZCI6IDIsICJ0b2tlbiI6ICJjcm9zcy10b2tlbi0xIn0',
    );
    expect(legacyCode, isNull);
  });
}
