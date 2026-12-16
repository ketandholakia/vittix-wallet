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
import 'package:vittix_wallet/features/transactions/data/transaction_template_repository.dart';
import 'package:vittix_wallet/features/transactions/domain/payment_method.dart';
import 'package:vittix_wallet/features/transactions/domain/transaction.dart'
    show TransactionType;
import 'package:vittix_wallet/features/transactions/domain/transaction_template.dart';

void main() {
  late AppDatabase db;
  late int walletA;
  late int walletB;
  late int accountId;
  late int categoryId;
  late TransactionTemplateRepository repoA;
  late TransactionTemplateRepository repoB;

  setUp(() async {
    db = AppDatabase.forTesting(NativeDatabase.memory());
    walletA = await db
        .into(db.wallets)
        .insert(const WalletsCompanion(name: Value('A')));
    walletB = await db
        .into(db.wallets)
        .insert(const WalletsCompanion(name: Value('B')));
    accountId = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            walletId: Value(walletA),
            name: 'Bank',
            type: db_enums.AccountType.bank,
            icon: 0,
            color: '0000FF',
          ),
        );
    categoryId = await db
        .into(db.categories)
        .insert(
          const CategoriesCompanion(
            name: Value('Coffee'),
            icon: Value(0),
            color: Value('FF0000'),
          ),
        );
    repoA = TransactionTemplateRepository(db.transactionTemplateDao, walletA);
    repoB = TransactionTemplateRepository(db.transactionTemplateDao, walletB);
  });

  tearDown(() => db.close());

  TransactionTemplate template(String name) => TransactionTemplate(
    id: 0,
    name: name,
    type: TransactionType.expense,
    amount: 120.5,
    categoryId: categoryId,
    accountId: accountId,
    note: 'daily',
    paymentMethod: PaymentMethod.upi,
  );

  test('templates round-trip and are scoped to their wallet', () async {
    await repoA.addTemplate(template('Morning coffee'));

    final mine = await repoA.watchTemplates().first;
    expect(mine.single.name, 'Morning coffee');
    expect(mine.single.amount, 120.5);
    expect(mine.single.paymentMethod, PaymentMethod.upi);
    expect(await repoB.watchTemplates().first, isEmpty);
  });

  test('another wallet cannot delete a template', () async {
    await repoA.addTemplate(template('Lunch'));
    final id = (await repoA.watchTemplates().first).single.id;

    await repoB.deleteTemplate(id);
    expect(await repoA.watchTemplates().first, hasLength(1));

    await repoA.deleteTemplate(id);
    expect(await repoA.watchTemplates().first, isEmpty);
  });

  test('deleting a category removes templates that use it', () async {
    await repoA.addTemplate(template('Coffee run'));

    await CategoryRepositoryImpl(db.categoryDao).deleteCategory(categoryId);

    expect(await repoA.watchTemplates().first, isEmpty);
  });

  test('deleting an account removes templates that use it', () async {
    await repoA.addTemplate(template('Coffee run'));

    await AccountRepositoryImpl(db.accountDao).deleteAccount(accountId);

    expect(await repoA.watchTemplates().first, isEmpty);
  });
}
