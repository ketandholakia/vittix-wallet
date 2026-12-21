part of 'sync_service.dart';

/// Per-entity upsert handlers used by the [SyncNotifier] coordinator.
extension SyncEntityUpserts on SyncNotifier {
  /// Legacy peers predate schema v25's `updatedAt` column: fall back through
  /// the creation timestamps (and the member's joinedAt) so fromJson always
  /// receives a value.
  Map<String, dynamic> _withSyncTimestamp(Map<String, dynamic> data) => {
    ...data,
    'updatedAt':
        data['updatedAt'] ??
        data['createdAt'] ??
        data['joinedAt'] ??
        DateTime.now().millisecondsSinceEpoch,
  };

  Future<void> _upsertWalletMember(
    Map<String, dynamic> data,
    int targetWalletId,
  ) async {
    // Legacy peers predate the member uuid (schema v24): default to an empty
    // uuid, which falls back to the historical id-based matching below.
    final item = WalletMember.fromJson({
      ...data,
      'uuid': data['uuid'] as String? ?? '',
      'updatedAt':
          data['updatedAt'] ??
          data['createdAt'] ??
          data['joinedAt'] ??
          DateTime.now().millisecondsSinceEpoch,
      'isActive': data['isActive'] ?? true,
    });

    // Match device-independently by uuid when present; the sender's
    // device-local row id is never used to create rows here.
    final existing = item.uuid.isNotEmpty
        ? await (db.select(
            db.walletMembers,
          )..where((m) => m.uuid.equals(item.uuid))).getSingleOrNull()
        : await (db.select(
            db.walletMembers,
          )..where((m) => m.id.equals(item.id))).getSingleOrNull();
    if (existing != null && existing.walletId != targetWalletId) {
      throw WalletPermissionDeniedException(
        'Cross-wallet member mutation rejected for member ${item.id}',
      );
    }
    // A remote payload must not be able to demote or deactivate the last
    // active owner, a state every local mutation path refuses to create.
    if (existing != null &&
        existing.isActive &&
        existing.role == WalletRole.owner &&
        (!item.isActive || item.role != WalletRole.owner)) {
      final ownerCount = await db.walletDao.countActiveOwners(targetWalletId);
      if (ownerCount <= 1) {
        debugPrint(
          'Sync skipped member ${item.id}: payload would remove the last '
          'active owner of wallet $targetWalletId.',
        );
        return;
      }
    }
    if (existing == null) {
      // The sender's device-local accountId is meaningless here, but the
      // payload may carry the member's accountUuid (device-independent).
      // Resolve it against local accounts — including accounts that arrived
      // in this same sync — and materialise the membership; otherwise the
      // device could never learn about a member who joined on a peer.
      final accountUuid = data['accountUuid'] as String?;
      int? resolvedAccountId;
      if (accountUuid != null && accountUuid.isNotEmpty) {
        final account = await (db.select(
          db.accounts,
        )..where((a) => a.uuid.equals(accountUuid))).getSingleOrNull();
        resolvedAccountId = account?.id;
      }
      if (resolvedAccountId == null) {
        debugPrint(
          'Sync skipped unknown member ${item.id} (uuid ${item.uuid}) of '
          'wallet $targetWalletId: account could not be resolved locally.',
        );
        return;
      }
      await db
          .into(db.walletMembers)
          .insert(
            item
                .toCompanion(false)
                .copyWith(
                  // Fresh local id (the sender's row id is device-local), scoped
                  // to this wallet and bound to the locally-resolved account.
                  id: const Value.absent(),
                  walletId: Value(targetWalletId),
                  accountId: Value(resolvedAccountId),
                ),
          );
      return;
    } else {
      // Keep the local id, wallet scope, account binding and user identity —
      // every one of them is device-local. Take the remote member state
      // (role, active flag, joined date).
      await db
          .update(db.walletMembers)
          .replace(
            item
                .toCompanion(false)
                .copyWith(
                  id: Value(existing.id),
                  walletId: Value(existing.walletId),
                  accountId: Value(existing.accountId),
                  userId: Value(existing.userId),
                ),
          );
    }
  }

  Future<void> _upsertWalletInvitation(
    Map<String, dynamic> data,
    int targetWalletId,
  ) async {
    final item = WalletInvitation.fromJson(_withSyncTimestamp(data));
    if (item.walletId != targetWalletId) {
      throw WalletPermissionDeniedException(
        'Cross-wallet invitation sync payload rejected (${item.walletId} != $targetWalletId)',
      );
    }
    final existing = await (db.select(
      db.walletInvitations,
    )..where((m) => m.id.equals(item.id))).getSingleOrNull();
    if (existing != null && existing.walletId != targetWalletId) {
      throw WalletPermissionDeniedException(
        'Cross-wallet invitation mutation rejected for invitation ${item.id}',
      );
    }
    if (existing == null) {
      await db.into(db.walletInvitations).insert(item.toCompanion(false));
    } else {
      await db.update(db.walletInvitations).replace(item.toCompanion(false));
    }
  }

  Future<void> _upsertWalletNotification(
    Map<String, dynamic> data,
    int targetWalletId,
  ) async {
    final item = WalletNotification.fromJson(_withSyncTimestamp(data));
    if (item.walletId != targetWalletId) {
      throw WalletPermissionDeniedException(
        'Cross-wallet notification sync payload rejected (${item.walletId} != $targetWalletId)',
      );
    }
    final existing = await (db.select(
      db.walletNotifications,
    )..where((m) => m.id.equals(item.id))).getSingleOrNull();
    if (existing != null && existing.walletId != targetWalletId) {
      throw WalletPermissionDeniedException(
        'Cross-wallet notification mutation rejected for notification ${item.id}',
      );
    }
    if (existing == null) {
      await db.into(db.walletNotifications).insert(item.toCompanion(false));
    } else {
      await db.update(db.walletNotifications).replace(item.toCompanion(false));
    }
  }

  Future<void> _upsertWalletNotificationPreference(
    Map<String, dynamic> data,
    int targetWalletId,
  ) async {
    final item = WalletNotificationPreference.fromJson(
      _withSyncTimestamp(data),
    );
    if (item.walletId != targetWalletId) {
      throw WalletPermissionDeniedException(
        'Cross-wallet notification preference sync payload rejected (${item.walletId} != $targetWalletId)',
      );
    }
    final existing = await (db.select(
      db.walletNotificationPreferences,
    )..where((m) => m.id.equals(item.id))).getSingleOrNull();
    if (existing != null && existing.walletId != targetWalletId) {
      throw WalletPermissionDeniedException(
        'Cross-wallet notification preference mutation rejected for pref ${item.id}',
      );
    }
    if (existing == null) {
      await db
          .into(db.walletNotificationPreferences)
          .insert(item.toCompanion(false));
    } else {
      await db
          .update(db.walletNotificationPreferences)
          .replace(item.toCompanion(false));
    }
  }

  Future<void> _upsertWalletGoal(
    Map<String, dynamic> data,
    int targetWalletId,
  ) async {
    final item = WalletGoal.fromJson(_withSyncTimestamp(data));
    if (item.walletId != targetWalletId) {
      throw WalletPermissionDeniedException(
        'Cross-wallet goal sync payload rejected (${item.walletId} != $targetWalletId)',
      );
    }
    final existing = await (db.select(
      db.walletGoals,
    )..where((m) => m.id.equals(item.id))).getSingleOrNull();
    if (existing != null && existing.walletId != targetWalletId) {
      throw WalletPermissionDeniedException(
        'Cross-wallet goal mutation rejected for goal ${item.id}',
      );
    }
    if (existing == null) {
      await db.into(db.walletGoals).insert(item.toCompanion(false));
    } else {
      await db.update(db.walletGoals).replace(item.toCompanion(false));
    }
  }

  Future<void> _upsertWalletGoalContribution(
    Map<String, dynamic> data,
    int targetWalletId,
  ) async {
    final item = WalletGoalContribution.fromJson(_withSyncTimestamp(data));
    final parentGoal = await (db.select(
      db.walletGoals,
    )..where((g) => g.id.equals(item.goalId))).getSingleOrNull();
    if (parentGoal == null || parentGoal.walletId != targetWalletId) {
      throw WalletPermissionDeniedException(
        'Cross-wallet goal contribution parent rejected for goal ${item.goalId}',
      );
    }
    final existing = await (db.select(
      db.walletGoalContributions,
    )..where((m) => m.id.equals(item.id))).getSingleOrNull();
    if (existing == null) {
      await db.into(db.walletGoalContributions).insert(item.toCompanion(false));
    } else {
      await db
          .update(db.walletGoalContributions)
          .replace(item.toCompanion(false));
    }
  }

  Future<void> _upsertWalletAllowance(
    Map<String, dynamic> data,
    int targetWalletId,
  ) async {
    final item = WalletAllowance.fromJson(_withSyncTimestamp(data));
    if (item.walletId != targetWalletId) {
      throw WalletPermissionDeniedException(
        'Cross-wallet allowance sync payload rejected (${item.walletId} != $targetWalletId)',
      );
    }
    final existing = await (db.select(
      db.walletAllowances,
    )..where((m) => m.id.equals(item.id))).getSingleOrNull();
    if (existing != null && existing.walletId != targetWalletId) {
      throw WalletPermissionDeniedException(
        'Cross-wallet allowance mutation rejected for allowance ${item.id}',
      );
    }
    if (existing == null) {
      await db.into(db.walletAllowances).insert(item.toCompanion(false));
    } else {
      await db.update(db.walletAllowances).replace(item.toCompanion(false));
    }
  }

  Future<void> _upsertWalletAllowancePayment(
    Map<String, dynamic> data,
    int targetWalletId,
  ) async {
    final item = WalletAllowancePayment.fromJson(_withSyncTimestamp(data));
    final parentAllowance = await (db.select(
      db.walletAllowances,
    )..where((a) => a.id.equals(item.allowanceId))).getSingleOrNull();
    if (parentAllowance == null || parentAllowance.walletId != targetWalletId) {
      throw WalletPermissionDeniedException(
        'Cross-wallet allowance payment parent rejected for allowance ${item.allowanceId}',
      );
    }
    final existing = await (db.select(
      db.walletAllowancePayments,
    )..where((m) => m.id.equals(item.id))).getSingleOrNull();
    if (existing == null) {
      await db.into(db.walletAllowancePayments).insert(item.toCompanion(false));
    } else {
      await db
          .update(db.walletAllowancePayments)
          .replace(item.toCompanion(false));
    }
  }

  Future<void> _upsertWalletGoalSchedule(
    Map<String, dynamic> data,
    int targetWalletId,
  ) async {
    final item = WalletGoalSchedule.fromJson(_withSyncTimestamp(data));
    final parentGoal = await (db.select(
      db.walletGoals,
    )..where((g) => g.id.equals(item.walletGoalId))).getSingleOrNull();
    if (parentGoal == null || parentGoal.walletId != targetWalletId) {
      throw WalletPermissionDeniedException(
        'Cross-wallet goal schedule parent rejected for goal ${item.walletGoalId}',
      );
    }
    final existing = await (db.select(
      db.walletGoalSchedules,
    )..where((m) => m.id.equals(item.id))).getSingleOrNull();
    if (existing == null) {
      await db.into(db.walletGoalSchedules).insert(item.toCompanion(false));
    } else {
      await db.update(db.walletGoalSchedules).replace(item.toCompanion(false));
    }
  }

  Future<void> _upsertWalletBill(
    Map<String, dynamic> data,
    int targetWalletId,
  ) async {
    final item = WalletBill.fromJson(_withSyncTimestamp(data));
    if (item.walletId != targetWalletId) {
      throw WalletPermissionDeniedException(
        'Cross-wallet bill sync payload rejected (${item.walletId} != $targetWalletId)',
      );
    }
    final existing = await (db.select(
      db.walletBills,
    )..where((m) => m.id.equals(item.id))).getSingleOrNull();
    if (existing != null && existing.walletId != targetWalletId) {
      throw WalletPermissionDeniedException(
        'Cross-wallet bill mutation rejected for bill ${item.id}',
      );
    }
    if (existing == null) {
      await db.into(db.walletBills).insert(item.toCompanion(false));
    } else {
      await db.update(db.walletBills).replace(item.toCompanion(false));
    }
  }

  /// Records a concurrent remote edit instead of dropping it silently.
  Future<void> _recordSyncConflict(
    int walletId,
    String entity,
    Map<String, dynamic> data,
    DateTime localUpdatedAt,
  ) async {
    final uuid = data['uuid'] as String;
    final remoteUpdatedAt = _parseDateTime(data['updatedAt']);
    // Deduplicate: every sync echoes unchanged rows, and they must not grow an
    // unbounded conflict log.
    final existing =
        await (db.select(db.syncConflicts)
              ..where(
                (c) =>
                    c.entity.equals(entity) &
                    c.uuid.equals(uuid) &
                    c.remoteUpdatedAt.equals(remoteUpdatedAt),
              )
              ..limit(1))
            .getSingleOrNull();
    if (existing != null) return;

    await db
        .into(db.syncConflicts)
        .insert(
          SyncConflictsCompanion.insert(
            walletId: Value(walletId),
            entity: entity,
            uuid: uuid,
            localUpdatedAt: localUpdatedAt,
            remoteUpdatedAt: remoteUpdatedAt,
            remoteJson: jsonEncode(_jsonSafeValue(data)),
          ),
        );
  }

  Future<bool> _hasAnyTombstone(String uuid, String table) async {
    final row =
        await (db.select(db.deletedRecords)
              ..where((d) => d.uuid.equals(uuid) & d.deletedTable.equals(table))
              ..limit(1))
            .getSingleOrNull();
    return row != null;
  }

  Future<void> _upsertWalletExpenseSplit(
    Map<String, dynamic> data,
    int targetWalletId,
  ) async {
    final item = WalletExpenseSplit.fromJson(_withSyncTimestamp(data));
    if (await _hasAnyTombstone(item.uuid, 'wallet_expense_splits')) return;
    if (item.walletId != targetWalletId) {
      throw WalletPermissionDeniedException(
        'Cross-wallet split sync payload rejected (${item.walletId} != $targetWalletId)',
      );
    }
    final existing = await (db.select(
      db.walletExpenseSplits,
    )..where((m) => m.id.equals(item.id))).getSingleOrNull();
    if (existing != null && existing.walletId != targetWalletId) {
      throw WalletPermissionDeniedException(
        'Cross-wallet split mutation rejected for split ${item.id}',
      );
    }
    if (existing == null) {
      await db.into(db.walletExpenseSplits).insert(item.toCompanion(false));
    } else {
      await db.update(db.walletExpenseSplits).replace(item.toCompanion(false));
    }
  }

  Future<void> _upsertWalletSettlement(
    Map<String, dynamic> data,
    int targetWalletId,
  ) async {
    final item = WalletSettlement.fromJson(_withSyncTimestamp(data));
    if (await _hasAnyTombstone(item.uuid, 'wallet_settlements')) return;
    if (item.walletId != targetWalletId) {
      throw WalletPermissionDeniedException(
        'Cross-wallet settlement sync payload rejected (${item.walletId} != $targetWalletId)',
      );
    }
    final existing = await (db.select(
      db.walletSettlements,
    )..where((m) => m.id.equals(item.id))).getSingleOrNull();
    if (existing != null && existing.walletId != targetWalletId) {
      throw WalletPermissionDeniedException(
        'Cross-wallet settlement mutation rejected for settlement ${item.id}',
      );
    }
    if (existing == null) {
      await db.into(db.walletSettlements).insert(item.toCompanion(false));
    } else {
      await db.update(db.walletSettlements).replace(item.toCompanion(false));
    }
  }

  Future<void> _upsertWallet(
    Map<String, dynamic> data,
    int targetWalletId,
  ) async {
    final walletId = data['id'] as int;
    final updatedAt = _parseDateTime(data['updatedAt'] ?? data['createdAt']);
    final tombstone =
        await (db.select(db.deletedRecords)
              ..where(
                (d) =>
                    d.uuid.equals(data['uuid'] as String) &
                    d.deletedTable.equals('wallets'),
              )
              ..orderBy([(d) => OrderingTerm.desc(d.deletedAt)])
              ..limit(1))
            .getSingleOrNull();
    if (tombstone != null && !tombstone.deletedAt.isBefore(updatedAt)) return;

    final createdAt = data['createdAt'] ?? data['updatedAt'];
    final companion = WalletsCompanion(
      uuid: Value(data['uuid'] as String),
      name: Value(data['name'] as String),
      type: Value(data['type'] as String),
      createdByAccountId: Value(data['createdByAccountId'] as int?),
      createdAt: Value(_parseDateTime(createdAt)),
    );

    // Current peers: identity is the wallet uuid. The local row keeps its own
    // id (every local reference is by id); a wallet unknown on this device is
    // skipped rather than created under a foreign device-local id.
    final remoteUuid = data['uuid'] as String?;
    if (remoteUuid != null && remoteUuid.isNotEmpty) {
      final local = await (db.select(
        db.wallets,
      )..where((w) => w.uuid.equals(remoteUuid))).getSingleOrNull();
      if (local == null) {
        debugPrint(
          'Sync skipped wallet payload $remoteUuid: this device has no '
          'membership row for that wallet.',
        );
        return;
      }
      await db
          .update(db.wallets)
          .replace(companion.copyWith(id: Value(local.id)));
      return;
    }

    // Legacy peer without a wallet uuid: fall back to the historical
    // id-matching behaviour.
    if (walletId != targetWalletId) {
      throw WalletPermissionDeniedException(
        'Cross-wallet sync payload wallet mismatch ($walletId != $targetWalletId)',
      );
    }
    final existing = await db
        .customSelect(
          'SELECT id FROM wallets WHERE id = ?',
          variables: [Variable<int>(walletId)],
        )
        .getSingleOrNull();
    final legacyCompanion = companion.copyWith(id: Value(walletId));
    if (existing == null) {
      await db.into(db.wallets).insert(legacyCompanion);
    } else {
      await db.update(db.wallets).replace(legacyCompanion);
    }
  }
}
