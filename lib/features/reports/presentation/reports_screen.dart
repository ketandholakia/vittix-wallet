// BROKEN DEPENDENCY: Experimental

import 'package:vittix_wallet/features/dashboard/presentation/dashboard_providers.dart';
import 'package:vittix_wallet/features/categories/presentation/category_report_screen.dart';
import 'package:vittix_wallet/features/settings/presentation/settings_providers.dart';
import 'package:vittix_wallet/features/reports/presentation/trend_report_screen.dart';
import 'package:vittix_wallet/features/reports/presentation/spending_insights_widget.dart';
import 'package:vittix_wallet/core/presentation/error_display_widget.dart';
import 'package:vittix_wallet/features/accounts/presentation/account_report_screen.dart';
import 'package:vittix_wallet/features/reports/presentation/spending_heatmap_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:vittix_wallet/core/presentation/app_drawer.dart';

class ReportsScreen extends ConsumerWidget {
  const ReportsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final monthlyReportAsync = ref.watch(monthlyReportProvider);
    final textTheme = Theme.of(context).textTheme;
    final currencyFormat = ref.watch(currencyFormatProvider);

    return Scaffold(
      drawer: const AppDrawer(),
      appBar: AppBar(title: const Text('Reports & Insights')),
      body: monthlyReportAsync.when(
        data: (report) {
          return ListView(
            padding: const EdgeInsets.all(16.0),
            children: [
              // Monthly Report (TODO 8.1)
              Text('This Month\'s Summary', style: textTheme.titleLarge),
              const SizedBox(height: 16),
              Card(
                child: Padding(
                  padding: const EdgeInsets.all(16.0),
                  child: Column(
                    children: [
                      _buildSummaryRow(
                        'Income',
                        currencyFormat.format(report.totalIncome),
                        Colors.green,
                        textTheme,
                      ),
                      const Divider(),
                      _buildSummaryRow(
                        'Expense',
                        currencyFormat.format(report.totalExpense),
                        Colors.red,
                        textTheme,
                      ),
                      const Divider(),
                      _buildSummaryRow(
                        'Savings',
                        currencyFormat.format(report.balance),
                        Theme.of(context).colorScheme.primary,
                        textTheme,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 24),

              // Spending Insights (TODO 8.4)
              Text('Spending Insights', style: textTheme.titleLarge),
              const SizedBox(height: 16),
              SpendingInsightsWidget(transactions: report.transactions),
              const SizedBox(height: 24),

              // Navigation to other reports
              _ReportLink(
                icon: Icons.bar_chart,
                color: const Color(0xFF3B82F6),
                title: 'Category Spending Report',
                subtitle: 'View expenses by category for the month',
                builder: (ctx) =>
                    CategoryReportScreen(transactions: report.transactions),
              ),
              _ReportLink(
                icon: Icons.account_balance_wallet,
                color: const Color(0xFFF59E0B),
                title: 'Account Spending Report',
                subtitle: 'View expenses by account for the month',
                builder: (ctx) =>
                    AccountReportScreen(transactions: report.transactions),
              ),
              _ReportLink(
                icon: Icons.trending_up,
                color: const Color(0xFF6366F1),
                title: 'Spending Trend Report',
                subtitle: 'Compare your spending over time',
                builder: (ctx) => const TrendReportScreen(),
              ),
              _ReportLink(
                icon: Icons.calendar_month,
                color: const Color(0xFFEC4899),
                title: 'Spending Heatmap',
                subtitle: 'Visualize daily spending intensity',
                builder: (ctx) => const SpendingHeatmapScreen(),
              ),
            ],
          );
        },
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (err, stack) => ErrorDisplayWidget(
          message: err.toString(),
          onRetry: () => ref.invalidate(monthlyReportProvider),
        ),
      ),
    );
  }

  Widget _buildSummaryRow(
    String title,
    String amount,
    Color color,
    TextTheme textTheme,
  ) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8.0),
      child: Row(
        mainAxisAlignment: MainAxisAlignment.spaceBetween,
        children: [
          Text(title, style: textTheme.titleMedium),
          Text(
            amount,
            style: textTheme.titleMedium?.copyWith(
              color: color,
              fontWeight: FontWeight.bold,
            ),
          ),
        ],
      ),
    );
  }
}

/// A tappable report entry: tinted icon tile on a card, matching the drawer.
class _ReportLink extends StatelessWidget {
  const _ReportLink({
    required this.icon,
    required this.color,
    required this.title,
    required this.subtitle,
    required this.builder,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String subtitle;
  final WidgetBuilder builder;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.only(bottom: 10),
      child: Card(
        child: InkWell(
          borderRadius: BorderRadius.circular(20),
          onTap: () => Navigator.of(
            context,
          ).push(MaterialPageRoute<void>(builder: builder)),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(
              children: [
                Container(
                  width: 42,
                  height: 42,
                  decoration: BoxDecoration(
                    color: color.withValues(alpha: 0.12),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Icon(icon, color: color, size: 22),
                ),
                const SizedBox(width: 14),
                Expanded(
                  child: Column(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      Text(
                        title,
                        style: Theme.of(context).textTheme.titleMedium,
                      ),
                      const SizedBox(height: 2),
                      Text(
                        subtitle,
                        style: Theme.of(context).textTheme.bodySmall?.copyWith(
                          color: const Color(0xFF64748B),
                        ),
                      ),
                    ],
                  ),
                ),
                const Icon(
                  Icons.chevron_right_rounded,
                  color: Color(0xFF94A3B8),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}
