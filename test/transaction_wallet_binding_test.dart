import 'support/wallet_actor_fixtures.dart';
import 'package:drift/native.dart';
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
import 'package:vittix_wallet/features/transactions/data/transaction_repository_impl.dart';
import 'package:vittix_wallet/domain/entities/transaction.dart';
import 'package:vittix_wallet/features/categories/domain/category.dart';
import 'package:vittix_wallet/features/accounts/domain/account.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  late AppDatabase database;
  late int walletIdA;
  late int walletIdB;
  late int accountA;
  late int accountB;
  late Category categoryEntity;
  late Account accountEntityA;
  late Account accountEntityB;

  setUp(() async {
    database = AppDatabase.forTesting(NativeDatabase.memory());

    walletIdA = await database
        .into(database.wallets)
        .insert(const WalletsCompanion(name: Value('Wallet A')));
    walletIdB = await database
        .into(database.wallets)
        .insert(const WalletsCompanion(name: Value('Wallet B')));

    accountA = await database
        .into(database.accounts)
        .insert(
          AccountsCompanion.insert(
            walletId: Value(walletIdA),
            name: 'Account A',
            type: db_enums.AccountType.bank,
            icon: 0,
            color: '00FF00',
          ),
        );
    accountB = await database
        .into(database.accounts)
        .insert(
          AccountsCompanion.insert(
            walletId: Value(walletIdB),
            name: 'Account B',
            type: db_enums.AccountType.bank,
            icon: 0,
            color: '0000FF',
          ),
        );

    final categoryId = await database
        .into(database.categories)
        .insert(
          const CategoriesCompanion(
            name: Value('Food'),
            icon: Value(0),
            color: Value('FF0000'),
          ),
        );

    categoryEntity = Category(
      id: categoryId,
      name: 'Food',
      icon: Icons.fastfood,
      color: Colors.red,
    );
    accountEntityA = Account(
      id: accountA,
      name: 'Account A',
      type: AccountType.bank,
      icon: Icons.account_balance,
      color: Colors.green,
      openingBalance: 1000.0,
    );
    accountEntityB = Account(
      id: accountB,
      name: 'Account B',
      type: AccountType.bank,
      icon: Icons.account_balance,
      color: Colors.blue,
      openingBalance: 2000.0,
    );
  });

  tearDown(() => database.close());

  Transaction tx(Account account) => Transaction(
    id: 0,
    amount: 100.0,
    date: DateTime(2026, 12, 20),
    note: 'binding test',
    type: TransactionType.expense,
    category: categoryEntity,
    account: account,
    createdAt: DateTime(2026, 12, 20),
    updatedAt: DateTime(2026, 12, 20),
  );

  Future<TransactionRepositoryImpl> repoFor(int walletId) async =>
      TransactionRepositoryImpl(
        database.transactionDao,
        walletId,
        await ownerFixtureDao(database, walletId),
      );

  test('addTransaction rejects an account from another wallet', () async {
    final repo = await repoFor(walletIdA);
    await expectLater(
      repo.addTransaction(tx(accountEntityB)),
      throwsA(isA<WalletPermissionDeniedException>()),
    );
    final rows = await database.select(database.transactions).get();
    expect(rows, isEmpty);
  });

  test('addTransaction accepts an account of the same wallet', () async {
    final repo = await repoFor(walletIdA);
    await repo.addTransaction(tx(accountEntityA));
    final rows = await database.select(database.transactions).get();
    expect(rows, hasLength(1));
    expect(rows.single.accountId, accountA);
  });

  test('addTransfer rejects a foreign counterparty account', () async {
    final repo = await repoFor(walletIdA);
    await expectLater(
      repo.addTransfer(tx(accountEntityA), tx(accountEntityB)),
      throwsA(isA<WalletPermissionDeniedException>()),
    );
    final rows = await database.select(database.transactions).get();
    expect(rows, isEmpty);
  });

  test('addBalanceAdjustment rejects a foreign account', () async {
    final repo = await repoFor(walletIdA);
    await expectLater(
      repo.addBalanceAdjustment(tx(accountEntityB)),
      throwsA(isA<WalletPermissionDeniedException>()),
    );
  });

  test('updateTransaction rejects moving to a foreign account', () async {
    final repo = await repoFor(walletIdA);
    await repo.addTransaction(tx(accountEntityA));
    final stored = await (database.select(
      database.transactions,
    )..where((t) => t.accountId.equals(accountA))).getSingle();

    await expectLater(
      repo.updateTransaction(
        Transaction(
          id: stored.id,
          amount: 100.0,
          date: DateTime(2026, 12, 20),
          note: 'moved',
          type: TransactionType.expense,
          category: categoryEntity,
          account: accountEntityB,
          createdAt: DateTime(2026, 12, 20),
          updatedAt: DateTime(2026, 12, 20),
        ),
      ),
      throwsA(isA<WalletPermissionDeniedException>()),
    );
    final after = await (database.select(
      database.transactions,
    )..where((t) => t.id.equals(stored.id))).getSingle();
    expect(after.accountId, accountA);
  });
}
