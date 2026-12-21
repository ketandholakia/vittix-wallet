import 'package:vittix_wallet/features/categories/domain/category.dart';
import 'package:vittix_wallet/domain/entities/transaction.dart';
import 'package:vittix_wallet/features/transactions/domain/transaction_repository.dart';

class DeleteTransactions {
  final TransactionRepository repository;

  DeleteTransactions(this.repository);

  Future<int> call(List<int> ids) => repository.deleteTransactions(ids);
}

class RecategorizeTransactions {
  final TransactionRepository repository;

  RecategorizeTransactions(this.repository);

  Future<int> call(List<int> ids, Category category) =>
      repository.recategorizeTransactions(ids, category);
}

class RefundTransaction {
  final TransactionRepository repository;

  RefundTransaction(this.repository);

  /// Amount still refundable on [original].
  Future<double> refundable(Transaction original) async =>
      original.amount - await repository.getRefundedAmount(original.id);

  Future<void> call(
    Transaction original, {
    required double amount,
    DateTime? date,
    String? note,
  }) => repository.addRefund(original, amount: amount, date: date, note: note);
}
