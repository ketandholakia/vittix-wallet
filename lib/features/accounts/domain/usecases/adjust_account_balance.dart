import 'package:flutter/material.dart';
import 'package:vittix_wallet/features/accounts/domain/account.dart';
import 'package:vittix_wallet/features/categories/data/category_repository.dart';
import 'package:vittix_wallet/features/categories/domain/category.dart';
import 'package:vittix_wallet/features/transactions/domain/transaction.dart';
import 'package:vittix_wallet/features/transactions/domain/transaction_repository.dart';

/// Brings an account's computed balance in line with the real one by posting
/// a single correcting entry (reconciliation).
class AdjustAccountBalance {
  static const categoryName = 'Balance Adjustment';

  final TransactionRepository transactions;
  final CategoryRepository categories;

  AdjustAccountBalance(this.transactions, this.categories);

  /// The signed change needed to move [currentBalance] to [actualBalance],
  /// rounded to 2 decimals so floating-point noise never posts an entry.
  static double difference(double currentBalance, double actualBalance) {
    final raw = actualBalance - currentBalance;
    return (raw * 100).roundToDouble() / 100;
  }

  /// Posts the correction and returns the signed balance change, or null when
  /// the balances already match.
  Future<double?> call(
    Account account, {
    required double currentBalance,
    required double actualBalance,
    String? note,
    DateTime? date,
  }) async {
    final diff = difference(currentBalance, actualBalance);
    if (diff == 0) return null;

    // Pick the transaction type whose effect on this account equals [diff];
    // liabilities (cards, loans) move the opposite way to assets.
    final type =
        accountTransactionEffect(
              account.type,
              TransactionType.income,
              diff.abs(),
            ) ==
            diff
        ? TransactionType.income
        : TransactionType.expense;

    final category = await _adjustmentCategory();
    final now = DateTime.now();
    final trimmed = note?.trim() ?? '';
    await transactions.addBalanceAdjustment(
      Transaction(
        id: 0,
        amount: diff.abs(),
        date: date ?? now,
        note: trimmed.isEmpty ? '[Adjustment]' : '[Adjustment] $trimmed',
        type: type,
        category: category,
        account: account,
        createdAt: now,
        updatedAt: now,
      ),
    );
    return diff;
  }

  Future<Category> _adjustmentCategory() async {
    Future<Category?> find() async {
      final all = await categories
          .watchAllCategories(includeArchived: true)
          .first;
      for (final c in all) {
        if (c.name.toLowerCase() == categoryName.toLowerCase()) return c;
      }
      return null;
    }

    final existing = await find();
    if (existing != null) return existing;
    await categories.addCategory(
      Category(
        id: 0,
        name: categoryName,
        icon: Icons.balance,
        color: const Color(0xFF9E9E9E),
        isDefault: true,
      ),
    );
    return (await find())!;
  }
}
