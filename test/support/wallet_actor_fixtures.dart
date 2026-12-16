import 'package:vittix_wallet/core/database/app_database.dart';

/// Seed membership rows without invoking a user mutation. Tests exercising the
/// audited mutation supply an actor and continue through the production DAO.
Future<int> seedWalletMember(
  WalletDao dao,
  Insertable<WalletMember> member, {
  int? actorAccountId,
  int? actorUserId,
}) {
  if (actorAccountId != null || actorUserId != null) {
    return dao.insertMember(
      member,
      actorAccountId: actorAccountId,
      actorUserId: actorUserId,
    );
  }
  final db = dao.attachedDatabase;
  return db.into(db.walletMembers).insert(member);
}

/// Explicit owner context for wallet-isolation fixtures predating RBAC.
Future<WalletDao> ownerFixtureDao(AppDatabase db, int walletId) async {
  var members = await db.walletDao.getMembersForWallet(walletId);
  if (!members.any((m) => m.role == WalletRole.owner)) {
    final existingAccounts = await (db.select(
      db.accounts,
    )..where((a) => a.walletId.equals(walletId))).get();
    final accountId = existingAccounts.isNotEmpty
        ? existingAccounts.first.id
        : await db
              .into(db.accounts)
              .insert(
                AccountsCompanion.insert(
                  walletId: Value(walletId),
                  name: 'Test owner identity bridge',
                  type: AccountType.cash,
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
    members = await db.walletDao.getMembersForWallet(walletId);
  }
  return WalletDao.forActor(
    db,
    walletId,
    members.firstWhere((m) => m.role == WalletRole.owner),
  );
}

Future<void> deleteWalletAsFixtureOwner(AppDatabase db, int walletId) async {
  await (await ownerFixtureDao(db, walletId)).deleteWallet(walletId);
}

Future<void> deactivateMemberAsFixtureOwner(
  WalletDao dao,
  int walletId,
  int accountId, {
  int? actorAccountId,
  int? actorUserId,
}) async {
  final authorized = actorAccountId != null || actorUserId != null
      ? dao
      : await ownerFixtureDao(dao.attachedDatabase, walletId);
  await authorized.deactivateMember(
    walletId,
    accountId,
    actorAccountId: actorAccountId,
    actorUserId: actorUserId,
  );
}

Future<bool> updateMemberAsFixtureOwner(
  WalletDao dao,
  Insertable<WalletMember> member, {
  int? actorAccountId,
  int? actorUserId,
}) async {
  final id = member is WalletMember
      ? member.id
      : (member as WalletMembersCompanion).id.value;
  final db = dao.attachedDatabase;
  final row = await (db.select(
    db.walletMembers,
  )..where((m) => m.id.equals(id))).getSingle();
  final authorized = actorAccountId != null || actorUserId != null
      ? dao
      : await ownerFixtureDao(db, row.walletId);
  return authorized.updateMember(
    member,
    actorAccountId: actorAccountId,
    actorUserId: actorUserId,
  );
}

Future<void> deleteMemberAsFixtureOwner(
  WalletDao dao,
  int id, {
  int? actorAccountId,
  int? actorUserId,
}) async {
  final db = dao.attachedDatabase;
  final row = await (db.select(
    db.walletMembers,
  )..where((m) => m.id.equals(id))).getSingle();
  final authorized = actorAccountId != null || actorUserId != null
      ? dao
      : await ownerFixtureDao(db, row.walletId);
  await authorized.deleteMember(
    id,
    actorAccountId: actorAccountId,
    actorUserId: actorUserId,
  );
}
