import 'package:vittix_wallet/core/database/database_provider.dart';
import 'package:vittix_wallet/features/recurring/data/recurring_generation_service.dart';
import 'package:vittix_wallet/core/providers/repository_providers.dart';
import 'package:vittix_wallet/features/notifications/data/notification_provider.dart';
import 'package:vittix_wallet/features/settings/presentation/settings_providers.dart';
import 'package:vittix_wallet/features/accounts/domain/usecases/add_account.dart';
import 'package:vittix_wallet/features/transactions/domain/usecases/transaction_batch_actions.dart';
import 'package:vittix_wallet/features/accounts/domain/usecases/adjust_account_balance.dart';
import 'package:vittix_wallet/features/accounts/domain/usecases/delete_account.dart';
import 'package:vittix_wallet/features/accounts/domain/usecases/set_account_archived.dart';
import 'package:vittix_wallet/features/accounts/domain/usecases/update_account.dart';
import 'package:vittix_wallet/features/accounts/domain/usecases/watch_accounts_with_balance.dart';
import 'package:vittix_wallet/features/accounts/domain/usecases/watch_all_accounts.dart';
import 'package:vittix_wallet/features/categories/domain/usecases/add_category.dart';
import 'package:vittix_wallet/features/categories/domain/usecases/delete_category.dart';
import 'package:vittix_wallet/features/categories/domain/usecases/set_category_archived.dart';
import 'package:vittix_wallet/features/categories/domain/usecases/update_category.dart';
import 'package:vittix_wallet/features/categories/domain/usecases/watch_all_categories.dart';
import 'package:vittix_wallet/features/transactions/domain/usecases/add_transfer.dart';
import 'package:vittix_wallet/features/budgets/domain/usecases/add_budget.dart';
import 'package:vittix_wallet/features/budgets/domain/usecases/check_budget_thresholds.dart';
import 'package:vittix_wallet/features/budgets/domain/usecases/delete_budget.dart';
import 'package:vittix_wallet/features/budgets/domain/usecases/get_budget_status.dart';
import 'package:vittix_wallet/features/budgets/domain/usecases/update_budget.dart';
import 'package:vittix_wallet/features/reports/domain/usecases/get_monthly_summary.dart';
import 'package:vittix_wallet/features/reports/domain/usecases/get_trend_report.dart';
import 'package:vittix_wallet/features/transactions/domain/usecases/add_transaction.dart';
import 'package:vittix_wallet/features/transactions/domain/usecases/delete_transaction.dart';
import 'package:vittix_wallet/features/transactions/domain/usecases/update_transaction.dart';
import 'package:vittix_wallet/features/transactions/domain/usecases/watch_recent_transactions.dart';
import 'package:vittix_wallet/features/recurring/domain/usecases/watch_all_recurring.dart';
import 'package:vittix_wallet/features/recurring/domain/usecases/add_recurring.dart';
import 'package:vittix_wallet/features/recurring/domain/usecases/delete_recurring.dart';
import 'package:vittix_wallet/features/recurring/domain/usecases/process_recurring_transactions.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';

// --- Category Use Cases ---

final setCategoryArchivedUseCaseProvider = Provider<SetCategoryArchived>((ref) {
  return SetCategoryArchived(ref.watch(categoryRepositoryProvider));
});

final watchAllCategoriesUseCaseProvider = Provider<WatchAllCategories>((ref) {
  final repo = ref.watch(categoryRepositoryProvider);
  return WatchAllCategories(repo);
});

final addCategoryUseCaseProvider = Provider<AddCategory>((ref) {
  final repo = ref.watch(categoryRepositoryProvider);
  return AddCategory(repo);
});

final updateCategoryUseCaseProvider = Provider<UpdateCategory>((ref) {
  final repo = ref.watch(categoryRepositoryProvider);
  return UpdateCategory(repo);
});

final deleteCategoryUseCaseProvider = Provider<DeleteCategory>((ref) {
  final repo = ref.watch(categoryRepositoryProvider);
  return DeleteCategory(repo);
});

final checkBudgetThresholdsUseCaseProvider = Provider<CheckBudgetThresholds?>((
  ref,
) {
  final prefsAsync = ref.watch(sharedPreferencesProvider);
  return prefsAsync.when(
    data: (prefs) {
      return CheckBudgetThresholds(
        ref.watch(budgetRepositoryProvider),
        ref.watch(transactionRepositoryProvider),
        ref.watch(notificationServiceProvider),
        prefs,
      );
    },
    loading: () => null,
    error: (e, s) => null,
  );
});

final addTransactionUseCaseProvider = Provider<AddTransaction>((ref) {
  return AddTransaction(
    ref.watch(transactionRepositoryProvider),
    ref.watch(checkBudgetThresholdsUseCaseProvider),
  );
});

final addTransferUseCaseProvider = Provider<AddTransfer>((ref) {
  return AddTransfer(ref.watch(transactionRepositoryProvider));
});

final adjustAccountBalanceUseCaseProvider = Provider<AdjustAccountBalance>((
  ref,
) {
  return AdjustAccountBalance(
    ref.watch(transactionRepositoryProvider),
    ref.watch(categoryRepositoryProvider),
  );
});

final updateTransactionUseCaseProvider = Provider<UpdateTransaction>((ref) {
  return UpdateTransaction(
    ref.watch(transactionRepositoryProvider),
    ref.watch(checkBudgetThresholdsUseCaseProvider),
  );
});

final deleteTransactionsUseCaseProvider = Provider<DeleteTransactions>((ref) {
  return DeleteTransactions(ref.watch(transactionRepositoryProvider));
});

final recategorizeTransactionsUseCaseProvider =
    Provider<RecategorizeTransactions>((ref) {
      return RecategorizeTransactions(ref.watch(transactionRepositoryProvider));
    });

final refundTransactionUseCaseProvider = Provider<RefundTransaction>((ref) {
  return RefundTransaction(ref.watch(transactionRepositoryProvider));
});

final deleteTransactionUseCaseProvider = Provider<DeleteTransaction>((ref) {
  final repo = ref.watch(transactionRepositoryProvider);
  return DeleteTransaction(repo);
});

final watchRecentTransactionsUseCaseProvider =
    Provider<WatchRecentTransactions>((ref) {
      final repo = ref.watch(transactionRepositoryProvider);
      return WatchRecentTransactions(repo);
    });

// --- Summary Use Cases ---

final getMonthlySummaryUseCaseProvider = Provider<GetMonthlySummary>((ref) {
  final repo = ref.watch(transactionRepositoryProvider);
  return GetMonthlySummary(repo);
});

final getTrendReportUseCaseProvider = Provider<GetTrendReport>((ref) {
  final repo = ref.watch(transactionRepositoryProvider);
  return GetTrendReport(repo);
});

// --- Budget Use Cases ---

final addBudgetUseCaseProvider = Provider<AddBudget>((ref) {
  final repo = ref.watch(budgetRepositoryProvider);
  return AddBudget(repo);
});

final updateBudgetUseCaseProvider = Provider<UpdateBudget>((ref) {
  final repo = ref.watch(budgetRepositoryProvider);
  return UpdateBudget(repo);
});

final deleteBudgetUseCaseProvider = Provider<DeleteBudget>((ref) {
  final repo = ref.watch(budgetRepositoryProvider);
  return DeleteBudget(repo);
});

final getBudgetStatusUseCaseProvider = Provider<GetBudgetStatus>((ref) {
  final budgetRepo = ref.watch(budgetRepositoryProvider);
  final transactionRepo = ref.watch(transactionRepositoryProvider);
  return GetBudgetStatus(budgetRepo, transactionRepo);
});

// --- Account Use Cases ---

final watchAllAccountsUseCaseProvider = Provider<WatchAllAccounts>((ref) {
  return WatchAllAccounts(ref.watch(accountRepositoryProvider));
});

final watchAccountsWithBalanceUseCaseProvider =
    Provider<WatchAccountsWithBalance>((ref) {
      return WatchAccountsWithBalance(ref.watch(accountRepositoryProvider));
    });

final addAccountUseCaseProvider = Provider<AddAccount>((ref) {
  return AddAccount(ref.watch(accountRepositoryProvider));
});

final updateAccountUseCaseProvider = Provider<UpdateAccount>((ref) {
  return UpdateAccount(ref.watch(accountRepositoryProvider));
});

final setAccountArchivedUseCaseProvider = Provider<SetAccountArchived>((ref) {
  return SetAccountArchived(ref.watch(accountRepositoryProvider));
});

final deleteAccountUseCaseProvider = Provider<DeleteAccount>((ref) {
  return DeleteAccount(ref.watch(accountRepositoryProvider));
});

// --- Recurring Use Cases ---

final watchAllRecurringUseCaseProvider = Provider<WatchAllRecurring>((ref) {
  return WatchAllRecurring(ref.watch(recurringTransactionRepositoryProvider));
});

final addRecurringUseCaseProvider = Provider<AddRecurring>((ref) {
  return AddRecurring(ref.watch(recurringTransactionRepositoryProvider));
});

final deleteRecurringUseCaseProvider = Provider<DeleteRecurring>((ref) {
  return DeleteRecurring(ref.watch(recurringTransactionRepositoryProvider));
});

final processRecurringTransactionsUseCaseProvider =
    Provider<ProcessRecurringTransactions>((ref) {
      return ProcessRecurringTransactions(
        RecurringGenerationService(
          ref.watch(databaseProvider),
          ref.watch(currentWalletIdProvider),
        ),
        ref.watch(notificationServiceProvider),
      );
    });
