import 'package:vittix_wallet/features/reports/domain/trend_data_point.dart';
import 'package:vittix_wallet/features/transactions/domain/transaction_repository.dart';

class GetTrendReport {
  final TransactionRepository repository;

  GetTrendReport(this.repository);

  Future<List<TrendDataPoint>> call(int months) {
    return repository.getMonthlyTrend(months);
  }
}
