import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vittix_wallet/core/database/app_database.dart'
    hide
        Transaction,
        Category,
        Account,
        TransactionType,
        AccountType,
        isNull,
        isNotNull;
import 'package:vittix_wallet/core/database/database_enums.dart' as db_enums;
import 'package:vittix_wallet/features/accounts/data/account_repository_impl.dart';
import 'package:vittix_wallet/features/categories/data/category_repository_impl.dart';

void main() {
  late AppDatabase db;
  late int walletId;
  late AccountRepositoryImpl accountRepo;
  late CategoryRepositoryImpl categoryRepo;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    walletId = await db
        .into(db.wallets)
        .insert(const WalletsCompanion(name: Value('Wallet A')));
    accountRepo = AccountRepositoryImpl(db.accountDao);
    categoryRepo = CategoryRepositoryImpl(db.categoryDao);
  });

  tearDown(() => db.close());

  Future<int> addAccount(String name) => db
      .into(db.accounts)
      .insert(
        AccountsCompanion.insert(
          walletId: Value(walletId),
          name: name,
          type: db_enums.AccountType.bank,
          icon: 0,
          color: '0000FF',
        ),
      );

  test('archived accounts are hidden by default and restorable', () async {
    final keep = await addAccount('Keep');
    final old = await addAccount('Old');

    await db.accountDao.setArchived(old, true, walletId);

    final active = await db.accountDao.watchAllAccounts(walletId, false).first;
    expect(active.map((a) => a.id), contains(keep));
    expect(active.map((a) => a.id), isNot(contains(old)));

    final all = await db.accountDao.watchAllAccounts(walletId, true).first;
    expect(all.map((a) => a.id), containsAll([keep, old]));

    await db.accountDao.setArchived(old, false, walletId);
    final restored = await db.accountDao
        .watchAllAccounts(walletId, false)
        .first;
    expect(restored.map((a) => a.id), contains(old));
  });

  test('archiving does not cross wallets', () async {
    final other = await db
        .into(db.wallets)
        .insert(const WalletsCompanion(name: Value('Wallet B')));
    final id = await addAccount('Mine');

    final changed = await db.accountDao.setArchived(id, true, other);

    expect(changed, isFalse);
    final row = await db.accountDao.getAccountById(id, walletId);
    expect(row!.isArchived, isFalse);
  });

  test('archiving a category archives its subcategories only', () async {
    final parent = await db
        .into(db.categories)
        .insert(
          const CategoriesCompanion(
            name: Value('Food'),
            icon: Value(0),
            color: Value('FF0000'),
          ),
        );
    final child = await db
        .into(db.categories)
        .insert(
          CategoriesCompanion(
            name: const Value('Snacks'),
            icon: const Value(0),
            color: const Value('FF0000'),
            parentId: Value(parent),
          ),
        );
    final unrelated = await db
        .into(db.categories)
        .insert(
          const CategoriesCompanion(
            name: Value('Travel'),
            icon: Value(0),
            color: Value('00FF00'),
          ),
        );

    await categoryRepo.setCategoryArchived(parent, true);

    final active = await categoryRepo.watchAllCategories().first;
    expect(active.map((c) => c.id), contains(unrelated));
    expect(active.map((c) => c.id), isNot(contains(parent)));
    expect(active.map((c) => c.id), isNot(contains(child)));
    final everything = await categoryRepo
        .watchAllCategories(includeArchived: true)
        .first;
    expect(
      everything.map((c) => c.id),
      containsAll([parent, child, unrelated]),
    );

    await categoryRepo.setCategoryArchived(parent, false);
    final back = (await categoryRepo.watchAllCategories().first).map(
      (c) => c.id,
    );
    expect(back, containsAll([parent, child, unrelated]));
  });

  test('repository hides archived accounts unless asked', () async {
    final id = await addAccount('Old');
    await accountRepo.setAccountArchived(id, true);

    final active = await accountRepo.watchAllAccounts().first;
    expect(active.map((a) => a.id), isNot(contains(id)));
    final all = await accountRepo.watchAllAccounts(includeArchived: true).first;
    expect(all.firstWhere((a) => a.id == id).isArchived, isTrue);
  });
}
