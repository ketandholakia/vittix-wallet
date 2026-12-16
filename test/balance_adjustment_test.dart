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
import 'package:vittix_wallet/features/accounts/data/account_mapper.dart';
import 'package:vittix_wallet/features/accounts/domain/account.dart';
import 'package:vittix_wallet/features/accounts/domain/usecases/adjust_account_balance.dart';
import 'package:vittix_wallet/features/categories/data/category_repository_impl.dart';
import 'package:vittix_wallet/features/transactions/data/transaction_repository_impl.dart';

void main() {
  late AppDatabase db;
  late int walletId;
  late AdjustAccountBalance useCase;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    walletId = await db
        .into(db.wallets)
        .insert(const WalletsCompanion(name: Value('Wallet A')));
    final actorDao = await ownerFixtureDao(db, walletId);
    useCase = AdjustAccountBalance(
      TransactionRepositoryImpl(db.transactionDao, walletId, actorDao),
      CategoryRepositoryImpl(db.categoryDao),
    );
  });

  tearDown(() => db.close());

  Future<Account> addAccount(AccountType type, {double opening = 1000}) async {
    final id = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            walletId: Value(walletId),
            name: 'Test ${type.name}',
            type: db_enums.AccountType.values.byName(type.name),
            icon: 0,
            color: '0000FF',
            openingBalance: Value(opening),
          ),
        );
    final row = (await db.accountDao.getAccountById(id, walletId))!;
    return row.toDomain();
  }

  Future<double> balanceOf(Account a) async {
    final row = (await db.accountDao.getAccountById(a.id, walletId))!;
    return db.accountDao.getBalanceForAccount(row, walletId);
  }

  test('difference ignores floating point noise', () {
    expect(AdjustAccountBalance.difference(0.1 + 0.2, 0.3), 0);
    expect(AdjustAccountBalance.difference(100, 130.5), 30.5);
  });

  test('asset account is corrected upward and downward', () async {
    final account = await addAccount(AccountType.bank);

    await useCase(account, currentBalance: 1000, actualBalance: 1200);
    expect(await balanceOf(account), 1200);

    await useCase(account, currentBalance: 1200, actualBalance: 900);
    expect(await balanceOf(account), 900);
  });

  test('liability account balance means amount owed', () async {
    final account = await addAccount(AccountType.creditCard, opening: 500);

    await useCase(account, currentBalance: 500, actualBalance: 800);
    expect(await balanceOf(account), 800);

    await useCase(account, currentBalance: 800, actualBalance: 300);
    expect(await balanceOf(account), 300);
  });

  test('no entry is written when balances already match', () async {
    final account = await addAccount(AccountType.cash);

    final diff = await useCase(
      account,
      currentBalance: 1000,
      actualBalance: 1000,
    );

    expect(diff, isNull);
    expect(await db.select(db.transactions).get(), isEmpty);
  });

  test('adjustment is excluded from income and expense totals', () async {
    final account = await addAccount(AccountType.bank);
    await useCase(account, currentBalance: 1000, actualBalance: 1500);

    final rows = await db.select(db.transactions).get();
    expect(rows.single.transferGroupId, startsWith('adjustment:'));

    final totals = await db.transactionDao.getMonthlySummaryTotals(
      DateTime.now(),
      walletId,
    );
    expect(totals.totalIncome, 0);
    expect(totals.totalExpense, 0);
  });

  test('reuses one Balance Adjustment category', () async {
    final account = await addAccount(AccountType.cash);
    await useCase(account, currentBalance: 1000, actualBalance: 1100);
    await useCase(account, currentBalance: 1100, actualBalance: 1050);

    final cats = await (db.select(
      db.categories,
    )..where((c) => c.name.equals(AdjustAccountBalance.categoryName))).get();
    expect(cats.length, 1);
    expect(Icons.balance, isNotNull);
  });
}
