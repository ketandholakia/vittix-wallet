import 'package:vittix_wallet/features/categories/domain/category.dart';
import 'package:vittix_wallet/domain/entities/transaction.dart';
import 'package:vittix_wallet/features/reports/domain/trend_data_point.dart';

abstract class TransactionRepository {
  Stream<List<Transaction>> watchTransactionsInMonth(DateTime month);
  Stream<List<Transaction>> watchRecentTransactions({int limit = 10});
  Stream<List<Transaction>> watchAllTransactions();
  Future<List<TrendDataPoint>> getMonthlyTrend(int months);
  Future<(double totalIncome, double totalExpense)> getMonthlySummaryTotals(
    DateTime month,
  );
  Future<Transaction?> getTransactionById(int id);
  Future<void> addTransaction(
    Transaction transaction, {
    String source = 'user',
  });

  /// Writes both legs of a transfer atomically, sharing one transfer group id.
  Future<void> addTransfer(
    Transaction outgoing,
    Transaction incoming, {
    String source = 'user',
  });

  /// Writes a single balance-correction entry.
  ///
  /// The row carries a marker group id so, like a transfer, it is left out of
  /// income and expense totals: correcting a balance is not earning or
  /// spending money.
  Future<void> addBalanceAdjustment(
    Transaction adjustment, {
    String source = 'user',
  });

  /// Deletes [ids] atomically and returns how many rows were removed.
  Future<int> deleteTransactions(List<int> ids);

  /// Moves [ids] to [category] atomically and returns how many rows changed.
  Future<int> recategorizeTransactions(List<int> ids, Category category);

  /// Amount already refunded against [originalId].
  Future<double> getRefundedAmount(int originalId);

  /// Records a refund of [amount] against [original]: an opposite-type entry on
  /// the same account and category, linked to it. Throws [ArgumentError] when
  /// [amount] is not positive or exceeds what is still refundable.
  Future<void> addRefund(
    Transaction original, {
    required double amount,
    DateTime? date,
    String? note,
  });

  Future<void> updateTransaction(Transaction transaction);
  Future<void> deleteTransaction(int id);
}
