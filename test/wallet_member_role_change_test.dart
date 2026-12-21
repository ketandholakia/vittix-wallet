import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vittix_wallet/core/database/app_database.dart'
    hide isNull, isNotNull;

void main() {
  late AppDatabase database;
  late int walletId;
  late int ownerAccount;
  late int adminAccount;
  late int memberAccount;

  setUp(() async {
    database = AppDatabase.forTesting(NativeDatabase.memory());
    walletId = await database
        .into(database.wallets)
        .insert(const WalletsCompanion(name: Value('Shared')));

    Future<int> account(String name) => database
        .into(database.accounts)
        .insert(
          AccountsCompanion.insert(
            walletId: Value(walletId),
            name: name,
            type: AccountType.bank,
            icon: 0,
            color: 'FF0000',
          ),
        );
    ownerAccount = await account('Owner');
    adminAccount = await account('Admin');
    memberAccount = await account('Member');

    // A real user row: wallet_members.userId carries a foreign key.
    final linkedUserId = await database
        .into(database.users)
        .insert(const UsersCompanion(displayName: Value('Linked')));

    Future<void> seedMember(int accountId, WalletRole role, {int? userId}) =>
        database
            .into(database.walletMembers)
            .insert(
              WalletMembersCompanion.insert(
                walletId: walletId,
                accountId: accountId,
                role: role,
                userId: Value(userId),
              ),
            );
    await seedMember(ownerAccount, WalletRole.owner);
    await seedMember(adminAccount, WalletRole.admin);
    // The member carries the A7 identity link that role changes must keep.
    await seedMember(memberAccount, WalletRole.member, userId: linkedUserId);
  });

  tearDown(() => database.close());

  Future<WalletMember> memberRow(int accountId) => (database.select(
    database.walletMembers,
  )..where((m) => m.accountId.equals(accountId))).getSingle();

  test('an admin cannot promote a member to owner', () async {
    final row = await memberRow(memberAccount);
    await expectLater(
      database.walletDao.updateMember(
        WalletMembersCompanion(
          id: Value(row.id),
          walletId: Value(walletId),
          accountId: Value(memberAccount),
          role: const Value(WalletRole.owner),
        ),
        actorAccountId: adminAccount,
      ),
      throwsA(isA<WalletPermissionDeniedException>()),
    );
    // Nothing changed.
    expect((await memberRow(memberAccount)).role, WalletRole.member);
  });

  test('an owner can promote a member to owner', () async {
    final row = await memberRow(memberAccount);
    await database.walletDao.updateMember(
      WalletMembersCompanion(
        id: Value(row.id),
        walletId: Value(walletId),
        accountId: Value(memberAccount),
        role: const Value(WalletRole.owner),
      ),
      actorAccountId: ownerAccount,
    );
    expect((await memberRow(memberAccount)).role, WalletRole.owner);
  });

  test('changing a role preserves the member userId identity link', () async {
    final row = await memberRow(memberAccount);
    expect(row.userId, greaterThan(0));

    await database.walletDao.updateMember(
      WalletMembersCompanion(
        id: Value(row.id),
        walletId: Value(walletId),
        accountId: Value(memberAccount),
        role: const Value(WalletRole.admin),
      ),
      actorAccountId: ownerAccount,
    );

    final updated = await memberRow(memberAccount);
    expect(updated.role, WalletRole.admin);
    expect(updated.userId, row.userId);
  });

  test('an admin can still manage non-owner roles', () async {
    final row = await memberRow(memberAccount);
    await database.walletDao.updateMember(
      WalletMembersCompanion(
        id: Value(row.id),
        walletId: Value(walletId),
        accountId: Value(memberAccount),
        role: const Value(WalletRole.viewer),
      ),
      actorAccountId: adminAccount,
    );
    final updated = await memberRow(memberAccount);
    expect(updated.role, WalletRole.viewer);
    expect(updated.userId, row.userId);
  });
}
