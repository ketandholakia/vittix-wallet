import 'dart:convert';

import 'package:vittix_wallet/core/database/app_database.dart';
import 'package:vittix_wallet/features/family/data/wallet_invitation_repository.dart';

class WalletInvitationService {
  final WalletInvitationRepository _repository;
  final WalletDao? walletDao;

  WalletInvitationService(this._repository, {this.walletDao});

  /// Builds the shareable invitation code.
  ///
  /// v2 (cross-device): carries the wallet uuid and the token — never the
  /// device-local row ids, which mean nothing on another device. The
  /// invitation row itself reaches the invitee through sync; the code only
  /// proves possession of the token.
  String buildInvitationCode(
    WalletInvitation invitation, {
    String? walletUuid,
  }) {
    final Map<String, dynamic> payload;
    if (walletUuid != null && walletUuid.isNotEmpty) {
      payload = {'walletUuid': walletUuid, 'token': invitation.token};
    } else {
      // Legacy single-device format, matched by local row id.
      payload = {
        'id': invitation.id,
        'walletId': invitation.walletId,
        'token': invitation.token,
      };
    }
    return base64UrlEncode(utf8.encode(jsonEncode(payload)));
  }

  Future<WalletInvitation?> resolveInvitation(String code) async {
    Map<String, dynamic> payload;
    try {
      payload =
          jsonDecode(utf8.decode(base64Url.decode(code)))
              as Map<String, dynamic>;
    } on FormatException {
      return null;
    } on ArgumentError {
      return null;
    }
    final token = payload['token'];
    if (token is! String) return null;

    // v2 (cross-device): resolve the wallet by uuid, then match the synced
    // invitation by token alone — the sender's row id is device-local.
    final walletUuid = payload['walletUuid'];
    final dao = walletDao;
    if (walletUuid is String && walletUuid.isNotEmpty && dao != null) {
      final walletId = await dao.getWalletIdByUuid(walletUuid);
      if (walletId == null) return null;
      return _matchInvitation(
        await _repository.listInvitations(walletId),
        token,
      );
    }

    // Legacy single-device format: matched by local row id + wallet.
    final invitationId = payload['id'];
    if (invitationId is! int) return null;
    final walletId = payload['walletId'];
    if (walletId is! int) return null;
    final invitations = await _repository.listInvitations(walletId);
    return _matchInvitation(
      invitations.where((item) => item.id == invitationId).toList(),
      token,
    );
  }

  WalletInvitation? _matchInvitation(
    List<WalletInvitation> invitations,
    String token,
  ) {
    final invitation = invitations
        .where((item) => item.token == token)
        .firstOrNull;
    if (invitation == null) return null;
    if (invitation.status != WalletInvitationStatus.pending) return null;
    if (invitation.expiresAt != null &&
        invitation.expiresAt!.isBefore(DateTime.now())) {
      return null;
    }
    return invitation;
  }
}

extension _FirstOrNull<E> on Iterable<E> {
  E? get firstOrNull => isEmpty ? null : first;
}
