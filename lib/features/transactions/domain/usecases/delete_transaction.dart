import 'package:vittix_wallet/features/transactions/domain/transaction_repository.dart';

class DeleteTransaction {
  final TransactionRepository repository;

  DeleteTransaction(this.repository);

  Future<void> call(int id) {
    return repository.deleteTransaction(id);
  }
}
