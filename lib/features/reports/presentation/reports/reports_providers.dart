// Providers for the redesigned Reports screen.
//
// Written against GitHub ketandholakia/vittix-wallet at commit e26eb7e.

import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:vittix_wallet/core/providers/repository_providers.dart';
import 'package:vittix_wallet/core/providers/usecase_providers.dart';
import 'package:vittix_wallet/domain/entities/transaction.dart' as domain;
import 'package:vittix_wallet/features/reports/presentation/reports/report_summary.dart';
import 'package:vittix_wallet/features/settings/presentation/settings_providers.dart';

/// The month the Reports screen shows (always the 1st of a month).
/// Starts at the current month and resets when the wallet changes.
final reportMonthProvider = StateProvider.autoDispose<DateTime>((ref) {
  ref.watch(currentWalletIdProvider);
  return monthStart(DateTime.now());
});

/// All transactions of one month in the current wallet, transfers included
/// (ReportSummary removes them). transactionRepositoryProvider is already
/// scoped to the current wallet.
final reportMonthTransactionsProvider = StreamProvider.autoDispose
    .family<List<domain.Transaction>, DateTime>((ref, month) {
      return ref
          .watch(transactionRepositoryProvider)
          .watchTransactionsInMonth(month);
    });

/// Everything the screen shows for the selected month.
///
/// This replaces monthlyReportProvider on this screen: that provider returns
/// `transactions: const []`, which is why Spending Insights, the Category
/// report and the Account report were always empty.
final reportSummaryProvider = Provider.autoDispose<AsyncValue<ReportSummary>>((
  ref,
) {
  final month = ref.watch(reportMonthProvider);
  final previousMonth = DateTime(month.year, month.month - 1);
  final current = ref.watch(reportMonthTransactionsProvider(month));
  final previous = ref.watch(reportMonthTransactionsProvider(previousMonth));

  if (current.hasError) {
    return AsyncValue.error(current.error!, current.stackTrace!);
  }
  if (previous.hasError) {
    return AsyncValue.error(previous.error!, previous.stackTrace!);
  }
  if (!current.hasValue || !previous.hasValue) {
    return const AsyncValue.loading();
  }
  return AsyncValue.data(
    ReportSummary.compute(
      month: month,
      current: current.requireValue,
      previous: previous.requireValue,
    ),
  );
});

/// Monthly spending for the six months ending at the selected month.
///
/// Uses the existing trend use case (TransactionDao.
/// getMonthlyExpensesForLastNMonths). Note: that query does not skip
/// transfer legs; see README, "Known issues outside this screen".
final reportTrendProvider =
    FutureProvider.autoDispose<({List<MonthTotal> months, double? average})>((
      ref,
    ) async {
      final selected = ref.watch(reportMonthProvider);
      final now = monthStart(DateTime.now());
      final monthsBack =
          (now.year - selected.year) * 12 + (now.month - selected.month);
      final points = await ref
          .watch(getTrendReportUseCaseProvider)
          .call(monthsBack + 6);
      final totals = {
        for (final p in points) DateTime(p.date.year, p.date.month): p.amount,
      };
      return sixMonthWindow(selected, totals);
    });
