import 'package:vittix_wallet/features/budgets/domain/budget.dart';
import 'package:vittix_wallet/features/budgets/data/budget_repository.dart';

class AddBudget {
  final BudgetRepository repository;

  AddBudget(this.repository);

  Future<void> call(Budget budget) {
    return repository.addBudget(budget);
  }
}
