import 'package:vittix_wallet/core/database/app_database.dart';

abstract class WalletInvitationRepository {
  Future<int> createInvitation({
    required int walletId,
    required int invitedAccountId,
    required WalletRole role,
    required int invitedByAccountId,
    DateTime? expiresAt,
  });

  Future<List<WalletInvitation>> listInvitations(int walletId);

  Future<void> acceptInvitation({
    required int invitationId,
    required String token,
    required int activeAccountId,
    required int walletId,

    /// The accepting device's own local account, overriding the invitation's
    /// account when the invitation arrived from another device through sync
    /// (the invitation's accountId is device-local to the sender).
    int? memberAccountId,
  });

  Future<void> revokeInvitation({
    required int invitationId,
    required int activeAccountId,
    required int walletId,
  });

  Future<void> expireInvitation(int invitationId);
}

class WalletInvitationRepositoryImpl implements WalletInvitationRepository {
  final WalletDao _walletDao;
  final WalletDao _actorDao;

  WalletInvitationRepositoryImpl(this._walletDao, {WalletDao? actorDao})
    : _actorDao = actorDao ?? _walletDao;

  @override
  Future<int> createInvitation({
    required int walletId,
    required int invitedAccountId,
    required WalletRole role,
    required int invitedByAccountId,
    DateTime? expiresAt,
  }) async {
    final inviterRole = await _actorDao.getRoleInWallet(
      walletId,
      actorAccountId: invitedByAccountId,
    );

    await _actorDao.checkPermission(
      walletId: walletId,
      permissionCheck: (s, r) => s.canManageMembers(r),
      actorAccountId: invitedByAccountId,
      actionName: 'manage invitations',
    );

    if (role == WalletRole.owner || role == WalletRole.admin) {
      if (inviterRole != WalletRole.owner) {
        throw Exception('Permission denied: Only OWNER can grant $role role');
      }
    }

    if (expiresAt != null && expiresAt.isBefore(DateTime.now())) {
      throw Exception('Invalid expiration date');
    }

    return _actorDao.insertInvitation(
      WalletInvitationsCompanion.insert(
        walletId: walletId,
        invitedByAccountId: Value(invitedByAccountId),
        accountId: invitedAccountId,
        status: WalletInvitationStatus.pending,
        role: role,
        expiresAt: Value(expiresAt),
      ),
    );
  }

  @override
  Future<List<WalletInvitation>> listInvitations(int walletId) {
    return _walletDao.getInvitationsForWallet(walletId);
  }

  @override
  Future<void> acceptInvitation({
    required int invitationId,
    required String token,
    required int activeAccountId,
    required int walletId,
    int? memberAccountId,
  }) async {
    final invitation = await _walletDao.getInvitationByIdAndToken(
      invitationId,
      token,
    );
    if (invitation == null) {
      throw Exception('Invitation not found or invalid token');
    }

    if (invitation.walletId != walletId) {
      throw Exception('Invitation does not belong to this wallet');
    }

    // Identity binding: on the inviting device the invitation names its own
    // local account (checked against the active account). A foreign device
    // overrides the binding with its own local account instead — the synced
    // invitation's accountId belongs to the sender's database.
    final bindingAccountId = memberAccountId ?? invitation.accountId;
    if (memberAccountId == null && invitation.accountId != activeAccountId) {
      throw Exception('Target account identity mismatch');
    }

    await _walletDao.attachedDatabase.transaction(() async {
      final rowsUpdated = await _walletDao.consumeInvitationAtomically(
        invitationId,
        token,
        WalletInvitationStatus.accepted,
      );
      if (rowsUpdated != 1) {
        throw Exception(
          'Invitation acceptance failed due to invalid state or concurrency conflict',
        );
      }

      // Token consumption above is the authorization for joining. Do not route
      // an invitee through the existing-member management permission boundary.
      final database = _walletDao.attachedDatabase;
      await database
          .into(database.walletMembers)
          .insert(
            WalletMembersCompanion.insert(
              walletId: invitation.walletId,
              accountId: bindingAccountId,
              role: invitation.role,
            ),
          );

      // The audit events are logged as the JOINING member: the member row was
      // inserted above in this transaction, so the joiner now has standing in
      // the wallet. The caller's activeAccountId is only the legacy
      // single-device identity check — on an accepting foreign device it
      // names an account that has no membership here, and the activity
      // permission check would deny its own join.
      await _walletDao.logInvitationActivity(
        walletId: invitation.walletId,
        invitationId: invitation.id,
        action: 'INVITATION_ACCEPTED',
        actorAccountId: bindingAccountId,
      );

      await _walletDao.logMemberAdded(
        walletId: invitation.walletId,
        accountId: bindingAccountId,
        actorAccountId: bindingAccountId,
      );
    });
  }

  @override
  Future<void> revokeInvitation({
    required int invitationId,
    required int activeAccountId,
    required int walletId,
  }) async {
    await _actorDao.checkPermission(
      walletId: walletId,
      permissionCheck: (s, r) => s.canManageMembers(r),
      actorAccountId: activeAccountId,
      actionName: 'revoke invitation',
    );

    final invitation = await _walletDao.getInvitationById(invitationId);
    if (invitation == null || invitation.walletId != walletId) {
      throw Exception('Invitation not found in this wallet');
    }

    if (invitation.status != WalletInvitationStatus.pending) {
      throw Exception('Cannot revoke non-pending invitation');
    }

    await _walletDao.attachedDatabase.transaction(() async {
      final rowsUpdated = await _walletDao.consumeInvitationAtomically(
        invitationId,
        invitation.token,
        WalletInvitationStatus.revoked,
      );
      if (rowsUpdated != 1) {
        throw Exception('Revocation failed due to state conflict');
      }

      await _actorDao.logInvitationActivity(
        walletId: invitation.walletId,
        invitationId: invitation.id,
        action: 'INVITATION_REVOKED',
        actorAccountId: activeAccountId,
      );
    });
  }

  @override
  Future<void> expireInvitation(int invitationId) async {
    final invitation = await _walletDao.getInvitationById(invitationId);
    if (invitation == null) return;
    if (invitation.status != WalletInvitationStatus.pending) return;

    await _walletDao.attachedDatabase.transaction(() async {
      final rowsUpdated = await _walletDao.consumeInvitationAtomically(
        invitationId,
        invitation.token,
        WalletInvitationStatus.expired,
      );
      if (rowsUpdated == 1) {
        await _walletDao.logInvitationActivity(
          walletId: invitation.walletId,
          invitationId: invitation.id,
          action: 'INVITATION_EXPIRED',
          actorAccountId: null,
        );
      }
    });
  }
}
