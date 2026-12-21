import 'package:vittix_wallet/features/reports/domain/monthly_report.dart';
import 'package:vittix_wallet/features/transactions/domain/transaction_repository.dart';

class GetMonthlySummary {
  final TransactionRepository repository;

  GetMonthlySummary(this.repository);

  Future<MonthlyReport> call(DateTime month) async {
    final totals = await repository.getMonthlySummaryTotals(month);
    final txStream = repository.watchTransactionsInMonth(month);
    final transactions = await txStream.first;
    return MonthlyReport(
      totalIncome: totals.$1,
      totalExpense: totals.$2,
      transactions: transactions,
    );
  }
}
