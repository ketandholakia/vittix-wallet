// Unit tests for transfer classification via transferGroupId (with the
// legacy "[Transfer]" note prefix fallback) and the DB -> domain mapping.
import 'dart:ui' show Color;

import 'package:drift/native.dart';
import 'package:flutter/widgets.dart' show IconData;
import 'package:flutter_test/flutter_test.dart';
// Hide the generated data classes and drift's matcher-clashing helpers so
// the domain models and flutter_test matchers below are unambiguous.
import 'package:vittix_wallet/core/database/app_database.dart'
    hide Category, Account, AccountType, isNull, isNotNull;
import 'package:vittix_wallet/domain/entities/transaction.dart' as domain;
import 'package:vittix_wallet/features/accounts/domain/account.dart';
import 'package:vittix_wallet/features/accounts/domain/default_accounts.dart';
import 'package:vittix_wallet/features/categories/domain/category.dart';
import 'package:vittix_wallet/features/transactions/data/transaction_mapper.dart';

void main() {
  group('isTransferTransaction', () {
    domain.Transaction buildTx({String? transferGroupId, String? note}) {
      return domain.Transaction(
        id: 1,
        amount: 100,
        date: DateTime(2024, 7, 15),
        note: note,
        type: domain.TransactionType.expense,
        category: Category(
          id: 1,
          name: 'Groceries',
          icon: const IconData(0xe59c),
          color: const Color(0xFFFF9800),
        ),
        account: const Account(
          id: 1,
          name: 'Cash',
          type: AccountType.cash,
          icon: IconData(0xe333),
          color: Color(0xFF2196F3),
        ),
        transferGroupId: transferGroupId,
        createdAt: DateTime(2024, 7, 15),
        updatedAt: DateTime(2024, 7, 15),
      );
    }

    test('transferGroupId set classifies as transfer', () {
      final tx = buildTx(transferGroupId: 'group-1');
      expect(domain.isTransferTransaction(tx), isTrue);
    });

    test(
      'transferGroupId set with unrelated note still classifies as transfer',
      () {
        final tx = buildTx(transferGroupId: 'adjustment:abc', note: 'top-up');
        expect(domain.isTransferTransaction(tx), isTrue);
      },
    );

    test('legacy "[Transfer]" note prefix without group id is a transfer', () {
      final tx = buildTx(note: '[Transfer] → Savings');
      expect(tx.transferGroupId, isNull);
      expect(domain.isTransferTransaction(tx), isTrue);
    });

    test('other note without group id is not a transfer', () {
      final tx = buildTx(note: 'Weekly shopping');
      expect(domain.isTransferTransaction(tx), isFalse);
    });

    test('no note and no group id is not a transfer', () {
      final tx = buildTx();
      expect(domain.isTransferTransaction(tx), isFalse);
    });
  });

  group('transaction mapper round trip', () {
    late AppDatabase database;

    setUp(() async {
      database = AppDatabase.forTesting(NativeDatabase.memory());
      await database.batch((batch) {
        batch.insertAll(database.accounts, DefaultAccounts.defaultAccounts);
      });
    });

    tearDown(() async {
      await database.close();
    });

    test(
      'maps transferGroupId from the DB row into the domain model',
      () async {
        final categoryDao = database.categoryDao;
        final transactionDao = database.transactionDao;

        final categoryId = await categoryDao.insertCategory(
          const CategoriesCompanion(
            name: Value('Test'),
            icon: Value(0),
            color: Value('FFFFFF'),
          ),
        );

        await transactionDao.insertTransaction(
          TransactionsCompanion(
            amount: const Value(100),
            date: Value(DateTime(2024, 7, 15)),
            type: const Value(TransactionType.expense),
            categoryId: Value(categoryId),
            accountId: const Value(1),
            note: const Value('[Transfer] → Savings'),
            transferGroupId: const Value('group-1'),
          ),
        );
        // Legacy row: same note marker, no group id.
        await transactionDao.insertTransaction(
          TransactionsCompanion(
            amount: const Value(150),
            date: Value(DateTime(2024, 7, 16)),
            type: const Value(TransactionType.expense),
            categoryId: Value(categoryId),
            accountId: const Value(1),
            note: const Value('[Transfer] ← Cash'),
          ),
        );

        final rows = await transactionDao
            .watchTransactionsInMonth(DateTime(2024, 7, 15))
            .first;
        expect(rows.length, 2);

        final withGroup = rows
            .map((row) => row.toDomain())
            .singleWhere((tx) => tx.amount == 100.0);
        expect(withGroup.transferGroupId, 'group-1');
        expect(domain.isTransferTransaction(withGroup), isTrue);

        final legacy = rows
            .map((row) => row.toDomain())
            .singleWhere((tx) => tx.amount == 150.0);
        expect(legacy.transferGroupId, isNull);
        expect(domain.isTransferTransaction(legacy), isTrue);
      },
    );

    test('toCompanion keeps transferGroupId for round trips', () async {
      final categoryDao = database.categoryDao;
      final transactionDao = database.transactionDao;

      final categoryId = await categoryDao.insertCategory(
        const CategoriesCompanion(
          name: Value('Test'),
          icon: Value(0),
          color: Value('FFFFFF'),
        ),
      );

      final tx = domain.Transaction(
        id: 0,
        amount: 42,
        date: DateTime(2024, 7, 15),
        note: '[Transfer] → Savings',
        type: domain.TransactionType.expense,
        category: Category(
          id: categoryId,
          name: 'Test',
          icon: const IconData(0xe57f),
          color: const Color(0xFF9E9E9E),
        ),
        account: const Account(
          id: 1,
          name: 'Cash',
          type: AccountType.cash,
          icon: IconData(0xe333),
          color: Color(0xFF2196F3),
        ),
        transferGroupId: 'group-2',
        createdAt: DateTime(2024, 7, 15),
        updatedAt: DateTime(2024, 7, 15),
      );

      await transactionDao.insertTransaction(tx.toCompanion());

      final rows = await transactionDao
          .watchTransactionsInMonth(DateTime(2024, 7, 15))
          .first;
      expect(rows, hasLength(1));

      final restored = rows.first.toDomain();
      expect(restored.transferGroupId, 'group-2');
      expect(domain.isTransferTransaction(restored), isTrue);
    });
  });
}
