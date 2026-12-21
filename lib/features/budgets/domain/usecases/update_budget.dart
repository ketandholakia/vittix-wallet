import 'package:vittix_wallet/features/budgets/domain/budget.dart';
import 'package:vittix_wallet/features/budgets/data/budget_repository.dart';

class UpdateBudget {
  final BudgetRepository repository;

  UpdateBudget(this.repository);

  Future<void> call(Budget budget) {
    return repository.updateBudget(budget);
  }
}
