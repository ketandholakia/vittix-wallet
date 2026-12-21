import 'support/wallet_actor_fixtures.dart';
import 'package:drift/native.dart';
import 'package:flutter/material.dart';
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
import 'package:vittix_wallet/features/categories/domain/category.dart';
import 'package:vittix_wallet/domain/entities/transaction.dart';
import 'package:vittix_wallet/features/accounts/data/account_mapper.dart';
import 'package:vittix_wallet/features/transactions/data/transaction_repository_impl.dart';

void main() {
  late AppDatabase db;
  late int walletId;
  late int otherWalletId;
  late TransactionRepositoryImpl repo;
  late int accountId;
  late int foodId;
  late int travelId;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    walletId = await db
        .into(db.wallets)
        .insert(const WalletsCompanion(name: Value('A')));
    otherWalletId = await db
        .into(db.wallets)
        .insert(const WalletsCompanion(name: Value('B')));
    final actorDao = await ownerFixtureDao(db, walletId);
    repo = TransactionRepositoryImpl(db.transactionDao, walletId, actorDao);
    accountId = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            walletId: Value(walletId),
            name: 'Bank',
            type: db_enums.AccountType.bank,
            icon: 0,
            color: '0000FF',
          ),
        );
    foodId = await db
        .into(db.categories)
        .insert(
          const CategoriesCompanion(
            name: Value('FoodX'),
            icon: Value(0),
            color: Value('FF0000'),
          ),
        );
    travelId = await db
        .into(db.categories)
        .insert(
          const CategoriesCompanion(
            name: Value('TravelX'),
            icon: Value(0),
            color: Value('00FF00'),
          ),
        );
  });

  tearDown(() => db.close());

  Future<int> insertTx({
    required db_enums.TransactionType type,
    double amount = 100,
    int? wallet,
    int? category,
  }) => db
      .into(db.transactions)
      .insert(
        TransactionsCompanion.insert(
          walletId: Value(wallet ?? walletId),
          amount: amount,
          date: DateTime.now(),
          type: type,
          categoryId: category ?? foodId,
          accountId: accountId,
        ),
      );

  Future<Transaction> domainTx(int id) async {
    final d = (await db.transactionDao.getTransactionWithDetailsById(
      id,
      walletId,
    ))!;
    return Transaction(
      id: id,
      amount: d.transaction.amount,
      date: d.transaction.date,
      type: TransactionType.values.byName(d.transaction.type.name),
      category: Category(
        id: d.category.id,
        name: d.category.name,
        icon: Icons.circle,
        color: Colors.red,
      ),
      account: d.account.toDomain(),
      createdAt: d.transaction.createdAt,
      updatedAt: d.transaction.updatedAt,
    );
  }

  test('bulk delete removes only this wallet\'s rows', () async {
    final a = await insertTx(type: db_enums.TransactionType.expense);
    final b = await insertTx(type: db_enums.TransactionType.expense);
    final foreign = await insertTx(
      type: db_enums.TransactionType.expense,
      wallet: otherWalletId,
    );

    final removed = await repo.deleteTransactions([a, b, foreign]);

    expect(removed, 2);
    final left = await db.select(db.transactions).get();
    expect(left.map((t) => t.id), [foreign]);
  });

  test('bulk recategorize changes category and stays in wallet', () async {
    final mine = await insertTx(type: db_enums.TransactionType.expense);
    final foreign = await insertTx(
      type: db_enums.TransactionType.expense,
      wallet: otherWalletId,
    );

    final changed = await repo.recategorizeTransactions(
      [mine, foreign],
      Category(
        id: travelId,
        name: 'TravelX',
        icon: Icons.flight,
        color: Colors.blue,
      ),
    );

    expect(changed, 1);
    final rows = {
      for (final t in await db.select(db.transactions).get())
        t.id: t.categoryId,
    };
    expect(rows[mine], travelId);
    expect(rows[foreign], foodId);
  });

  test('refund nets against expense and respects the limit', () async {
    final id = await insertTx(
      type: db_enums.TransactionType.expense,
      amount: 100,
    );
    final original = await domainTx(id);

    await repo.addRefund(original, amount: 30);
    expect(await repo.getRefundedAmount(id), 30);

    final totals = await db.transactionDao.getMonthlySummaryTotals(
      DateTime.now(),
      walletId,
    );
    expect(totals.totalExpense, 70);
    expect(totals.totalIncome, 0);

    await expectLater(
      repo.addRefund(original, amount: 80),
      throwsA(isA<ArgumentError>()),
    );
    await repo.addRefund(original, amount: 70);
    expect(await repo.getRefundedAmount(id), 100);
    await expectLater(
      repo.addRefund(original, amount: 1),
      throwsA(isA<ArgumentError>()),
    );
  });

  test('a refund cannot be refunded', () async {
    final id = await insertTx(type: db_enums.TransactionType.expense);
    await repo.addRefund(await domainTx(id), amount: 10);
    final refundRow = (await db.select(db.transactions).get()).firstWhere(
      (t) => t.refundOfId != null,
    );

    await expectLater(
      repo.addRefund(await domainTx(refundRow.id), amount: 5),
      throwsA(isA<ArgumentError>()),
    );
  });
}
