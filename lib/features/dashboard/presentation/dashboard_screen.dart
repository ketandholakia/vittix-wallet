// BROKEN DEPENDENCY: Experimental

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:vittix_wallet/core/domain/attention_needed_widget.dart';
import 'package:vittix_wallet/core/domain/brand_assets.dart';
import 'package:vittix_wallet/core/domain/forecast_history_widget.dart';
import 'package:vittix_wallet/core/presentation/app_drawer.dart';
import 'package:vittix_wallet/core/presentation/dashboard_shimmer.dart';
import 'package:vittix_wallet/core/presentation/error_display_widget.dart';
import 'package:vittix_wallet/domain/entities/monthly_report.dart';
import 'package:vittix_wallet/domain/entities/transaction.dart' as domain;
import 'package:vittix_wallet/features/accounts/presentation/accounts_overview_widget.dart';
import 'package:vittix_wallet/features/budgets/presentation/budget_overview_widget.dart';
import 'package:vittix_wallet/features/dashboard/presentation/dashboard_providers.dart';
import 'package:vittix_wallet/features/family/domain/family_automation_dashboard.dart';
import 'package:vittix_wallet/features/family/presentation/family_financial_summary_widget.dart';
import 'package:vittix_wallet/features/family/presentation/family_goal_summary_widget.dart';
import 'package:vittix_wallet/features/family/presentation/wallet_member_summary_widget.dart';
import 'package:vittix_wallet/features/family/presentation/wallet_members_screen.dart';
import 'package:vittix_wallet/features/reports/presentation/spending_insights_summary_widget.dart';
import 'package:vittix_wallet/features/reports/presentation/spending_streak_widget.dart';
import 'package:vittix_wallet/features/settings/presentation/beta_metrics_widget.dart';
import 'package:vittix_wallet/features/settings/presentation/guided_onboarding_screen.dart'
    as guided_onboarding_alias;
import 'package:vittix_wallet/features/settings/presentation/settings_providers.dart';
import 'package:vittix_wallet/features/transactions/presentation/add_transaction_screen.dart';
import 'package:vittix_wallet/features/users/presentation/active_actor_prompt.dart';
import 'package:vittix_wallet/features/transactions/presentation/recent_transactions_list.dart';
import 'package:vittix_wallet/features/users/presentation/active_actor_provider.dart';
import 'package:vittix_wallet/presentation/screens/dashboard/customize_dashboard_screen.dart';
import 'package:vittix_wallet/presentation/screens/dashboard/widgets/assets_overview_widget.dart';

class DashboardScreen extends ConsumerStatefulWidget {
  const DashboardScreen({super.key});

  @override
  ConsumerState<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends ConsumerState<DashboardScreen> {
  bool _showSecondarySections = false;
  bool _hideBalance = false;
  final Stopwatch _buildTimer = Stopwatch()..start();

  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) {
      if (!mounted) return;
      if (kDebugMode) {
        debugPrint(
          'Dashboard first frame built in ${_buildTimer.elapsedMilliseconds}ms',
        );
      }
      setState(() => _showSecondarySections = true);
    });
  }

  void _openTransaction(domain.TransactionType type) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => AddTransactionScreen(initialType: type),
      ),
    );
  }

  @override
  Widget build(BuildContext context) {
    final monthlyReportAsync = ref.watch(monthlyReportProvider);
    final recentTransactionsAsync = ref.watch(recentTransactionsProvider);
    final walletsAsync = ref.watch(availableWalletsProvider);
    final currentWalletId = ref.watch(currentWalletIdProvider);
    final activeActor = ref.watch(activeActorProvider).asData?.value;
    final currencyFormat = ref.watch(currencyFormatProvider);

    // The header is dark navy, so the status bar icons must be light.
    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        backgroundColor: const Color(0xFFF3F6FA),
        drawer: const AppDrawer(),
        body: RefreshIndicator(
          onRefresh: () async {
            ref.invalidate(monthlyReportProvider);
            ref.invalidate(recentTransactionsProvider);
          },
          child: ListView(
            padding: EdgeInsets.zero,
            children: [
              _buildTopNavyHeader(
                context: context,
                walletsAsync: walletsAsync,
                currentWalletId: currentWalletId,
                activeActorName: activeActor != null
                    ? (ref
                              .watch(actorNamesProvider)
                              .asData
                              ?.value[activeActor.userId] ??
                          'Local member ${activeActor.id}')
                    : null,
                activeActorRole: activeActor?.role.name,
                monthlyReportAsync: monthlyReportAsync,
                currencyFormat: currencyFormat,
              ),
              const SizedBox(height: 16),
              _buildQuickActionsRow(context)
                  .animate()
                  .fade(duration: 350.ms)
                  .slideY(begin: 0.06, curve: Curves.easeOutQuad),
              const SizedBox(height: 16),
              monthlyReportAsync.when(
                data: (report) {
                  final widgetsOrder = ref.watch(dashboardWidgetsOrderProvider);
                  final widgetsHidden = ref.watch(
                    dashboardWidgetsHiddenProvider,
                  );

                  final widgetMap = <String, Widget>{
                    'spending_streak': const SpendingStreakWidget(),
                    'accounts_overview': const AccountsOverviewWidget(),
                    'assets_overview': const AssetsOverviewWidget(),
                    'attention_needed': const AttentionNeededWidget(),
                    'family_automation': const FamilyAutomationDashboard(),
                    'budget_overview': const BudgetOverviewWidget(),
                    'debts_overview': const SizedBox.shrink(),
                    'wallet_member_summary': const WalletMemberSummaryWidget(),
                    'family_financial_summary':
                        const FamilyFinancialSummaryWidget(),
                    'forecast_history': const ForecastHistoryWidget(),
                    'family_goal_summary': const FamilyGoalSummaryWidget(),
                    'spending_insights_summary':
                        const SpendingInsightsSummaryWidget(),
                    'beta_metrics': const BetaMetricsWidget(),
                    'wallet_activity_feed': const SizedBox.shrink(),
                  };

                  final visibleWidgets = widgetsOrder
                      .where(
                        (id) =>
                            widgetsHidden[id] != true &&
                            widgetMap.containsKey(id),
                      )
                      .map((id) => widgetMap[id]!)
                      .toList();

                  return Column(
                    children: [
                      _buildThisMonthCard(context, report, currencyFormat)
                          .animate()
                          .fade(duration: 380.ms)
                          .slideY(begin: 0.06, curve: Curves.easeOutQuad),
                      const SizedBox(height: 16),
                      recentTransactionsAsync.when(
                        data: (transactions) =>
                            _buildRecentTransactionsCard(context, transactions),
                        loading: () => const SizedBox.shrink(),
                        error: (err, stack) => Padding(
                          padding: const EdgeInsets.symmetric(horizontal: 16),
                          child: Text(
                            'Error loading recent transactions: $err',
                          ),
                        ),
                      ),
                      if (_showSecondarySections) ...[
                        const SizedBox(height: 8),
                        ...visibleWidgets.asMap().entries.map((entry) {
                          final idx = entry.key;
                          final widget = entry.value;
                          return widget
                              .animate()
                              .fade(
                                duration: 400.ms,
                                delay: (25 + (idx * 25)).ms,
                              )
                              .slideY(begin: 0.08, curve: Curves.easeOutQuad);
                        }),
                        const SizedBox(height: 16),
                        TextButton.icon(
                          onPressed: () {
                            Navigator.of(context).push(
                              MaterialPageRoute<void>(
                                builder: (ctx) =>
                                    const CustomizeDashboardScreen(),
                              ),
                            );
                          },
                          icon: const Icon(Icons.tune),
                          label: const Text('Customize Dashboard'),
                        ),
                      ] else ...[
                        const SizedBox(height: 24),
                        const DashboardShimmer(),
                      ],
                    ],
                  );
                },
                loading: () =>
                    const SizedBox(height: 200, child: DashboardShimmer()),
                error: (err, stack) => ErrorDisplayWidget(
                  message: err.toString(),
                  onRetry: () => ref.invalidate(monthlyReportProvider),
                ),
              ),
              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildTopNavyHeader({
    required BuildContext context,
    required AsyncValue<List<dynamic>> walletsAsync,
    required int currentWalletId,
    required String? activeActorName,
    required String? activeActorRole,
    required AsyncValue<MonthlyReport> monthlyReportAsync,
    required NumberFormat currencyFormat,
  }) {
    final initial = (activeActorName != null && activeActorName.isNotEmpty)
        ? activeActorName[0].toUpperCase()
        : 'V';

    return Container(
      decoration: const BoxDecoration(
        gradient: LinearGradient(
          colors: [Color(0xFF0A1E3D), Color(0xFF10315E)],
          begin: Alignment.topCenter,
          end: Alignment.bottomCenter,
        ),
        borderRadius: BorderRadius.only(
          bottomLeft: Radius.circular(28),
          bottomRight: Radius.circular(28),
        ),
      ),
      child: SafeArea(
        bottom: false,
        child: Padding(
          padding: const EdgeInsets.fromLTRB(16, 8, 16, 20),
          child: Column(
            children: [
              // Top bar: menu, logo, bell, avatar
              Row(
                children: [
                  Builder(
                    builder: (ctx) => _CircleIconButton(
                      icon: Icons.menu_rounded,
                      onTap: () => Scaffold.of(ctx).openDrawer(),
                    ),
                  ),
                  const SizedBox(width: 12),
                  const BrandLogo(size: 32),
                  const SizedBox(width: 10),
                  const Text(
                    'Vittix Wallet',
                    style: TextStyle(
                      color: Colors.white,
                      fontSize: 17,
                      fontWeight: FontWeight.w700,
                      letterSpacing: 0.3,
                    ),
                  ),
                  const Spacer(),
                  _CircleIconButton(
                    icon: Icons.notifications_none_rounded,
                    onTap: () {
                      ScaffoldMessenger.of(context).showSnackBar(
                        const SnackBar(content: Text('No new notifications')),
                      );
                    },
                  ),
                  const SizedBox(width: 10),
                  CircleAvatar(
                    radius: 18,
                    backgroundColor: Colors.white.withValues(alpha: 0.16),
                    child: Text(
                      initial,
                      style: const TextStyle(
                        color: Colors.white,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                  ),
                ],
              ),
              const SizedBox(height: 16),

              // Active Wallet Selector Card
              walletsAsync.when(
                data: (wallets) {
                  final wallet = wallets
                      .where((w) => w.id == currentWalletId)
                      .firstOrNull;
                  return PopupMenuButton<int>(
                    tooltip: 'Switch wallet',
                    onSelected: (value) {
                      if (value == -1) {
                        Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) =>
                                const guided_onboarding_alias.GuidedOnboardingScreen(),
                          ),
                        );
                      } else {
                        ref
                            .read(currentWalletIdProvider.notifier)
                            .selectWallet(value);
                      }
                    },
                    itemBuilder: (context) {
                      final items = wallets
                          .map(
                            (walletItem) => PopupMenuItem<int>(
                              value: walletItem.id as int,
                              child: Row(
                                children: [
                                  Expanded(
                                    child: Text(walletItem.name as String),
                                  ),
                                  if (walletItem.id == currentWalletId)
                                    const Icon(Icons.check, size: 18),
                                ],
                              ),
                            ),
                          )
                          .toList();
                      items.add(
                        const PopupMenuItem<int>(
                          value: -1,
                          child: Row(
                            children: [
                              Icon(Icons.add),
                              SizedBox(width: 8),
                              Text('Create new wallet'),
                            ],
                          ),
                        ),
                      );
                      return items;
                    },
                    child: Container(
                      padding: const EdgeInsets.symmetric(
                        horizontal: 14,
                        vertical: 12,
                      ),
                      decoration: BoxDecoration(
                        color: Colors.white.withValues(alpha: 0.09),
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(
                          color: Colors.white.withValues(alpha: 0.12),
                        ),
                      ),
                      child: Row(
                        children: [
                          Container(
                            width: 40,
                            height: 40,
                            decoration: BoxDecoration(
                              color: const Color(
                                0xFF1BC5BD,
                              ).withValues(alpha: 0.2),
                              borderRadius: BorderRadius.circular(12),
                            ),
                            child: const Icon(
                              Icons.account_balance_wallet_rounded,
                              color: Color(0xFF2EE5DC),
                              size: 22,
                            ),
                          ),
                          const SizedBox(width: 12),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  'Active Wallet',
                                  style: TextStyle(
                                    color: Colors.white.withValues(alpha: 0.7),
                                    fontSize: 11,
                                  ),
                                ),
                                const SizedBox(height: 2),
                                Row(
                                  children: [
                                    Flexible(
                                      child: Text(
                                        (wallet?.name as String?) ??
                                            'Select Wallet',
                                        overflow: TextOverflow.ellipsis,
                                        style: const TextStyle(
                                          color: Colors.white,
                                          fontSize: 16,
                                          fontWeight: FontWeight.w700,
                                        ),
                                      ),
                                    ),
                                    const SizedBox(width: 4),
                                    const Icon(
                                      Icons.keyboard_arrow_down_rounded,
                                      color: Colors.white70,
                                      size: 20,
                                    ),
                                  ],
                                ),
                              ],
                            ),
                          ),
                          _CircleIconButton(
                            icon: Icons.sync_alt_rounded,
                            onTap: () {
                              Navigator.of(context).push(
                                MaterialPageRoute<void>(
                                  builder: (_) =>
                                      const guided_onboarding_alias.GuidedOnboardingScreen(),
                                ),
                              );
                            },
                          ),
                        ],
                      ),
                    ),
                  );
                },
                loading: () => const SizedBox.shrink(),
                error: (_, _) => const SizedBox.shrink(),
              ),
              const SizedBox(height: 10),

              // Active Member Pill
              PopupMenuButton<int>(
                tooltip: 'Switch active member',
                position: PopupMenuPosition.under,
                onSelected: (value) async {
                  if (value == -1) {
                    await Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const WalletMembersScreen(),
                      ),
                    );
                  } else {
                    await selectActiveActor(ref, value);
                  }
                },
                itemBuilder: (_) {
                  final choices =
                      ref.read(actorChoicesProvider).asData?.value ?? [];
                  final names =
                      ref.read(actorNamesProvider).asData?.value ?? {};
                  return [
                    for (final m in choices)
                      PopupMenuItem<int>(
                        value: m.id,
                        child: Text(
                          '${names[m.userId] ?? 'Local member ${m.id}'} '
                          '(${m.role.name})',
                        ),
                      ),
                    const PopupMenuDivider(),
                    const PopupMenuItem<int>(
                      value: -1,
                      child: Text('Manage members'),
                    ),
                  ];
                },
                child: Container(
                  padding: const EdgeInsets.symmetric(
                    horizontal: 14,
                    vertical: 10,
                  ),
                  decoration: BoxDecoration(
                    color: Colors.white.withValues(alpha: 0.08),
                    borderRadius: BorderRadius.circular(24),
                    border: Border.all(
                      color: Colors.white.withValues(alpha: 0.1),
                    ),
                  ),
                  child: Row(
                    children: [
                      const Icon(
                        Icons.people_outline_rounded,
                        color: Colors.white70,
                        size: 18,
                      ),
                      const SizedBox(width: 8),
                      Text(
                        'Active Member',
                        style: TextStyle(
                          color: Colors.white.withValues(alpha: 0.75),
                          fontSize: 13,
                        ),
                      ),
                      const Spacer(),
                      Text(
                        activeActorName != null
                            ? '$activeActorName (${activeActorRole ?? 'Member'})'
                            : 'Select Member',
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 13,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(width: 4),
                      const Icon(
                        Icons.keyboard_arrow_down_rounded,
                        color: Colors.white70,
                        size: 18,
                      ),
                    ],
                  ),
                ),
              ),
              const SizedBox(height: 14),

              // Current Balance Card
              monthlyReportAsync.when(
                data: (report) {
                  final savings = report.totalIncome - report.totalExpense;
                  final balanceText = _hideBalance
                      ? '••••••'
                      : currencyFormat.format(report.balance);
                  final incomeText = _hideBalance
                      ? '••••'
                      : currencyFormat.format(report.totalIncome);
                  final expenseText = _hideBalance
                      ? '••••'
                      : currencyFormat.format(report.totalExpense);
                  final savingsText = _hideBalance
                      ? '••••'
                      : currencyFormat.format(savings);

                  return Container(
                    width: double.infinity,
                    padding: const EdgeInsets.all(16),
                    decoration: BoxDecoration(
                      gradient: const LinearGradient(
                        colors: [Color(0xFF0F2D59), Color(0xFF143C73)],
                        begin: Alignment.topLeft,
                        end: Alignment.bottomRight,
                      ),
                      borderRadius: BorderRadius.circular(22),
                      border: Border.all(
                        color: Colors.white.withValues(alpha: 0.12),
                      ),
                    ),
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          'Current Balance',
                          style: TextStyle(
                            color: Colors.white.withValues(alpha: 0.75),
                            fontSize: 13,
                            fontWeight: FontWeight.w500,
                          ),
                        ),
                        const SizedBox(height: 6),
                        Row(
                          children: [
                            Text(
                              balanceText,
                              style: const TextStyle(
                                color: Colors.white,
                                fontSize: 30,
                                fontWeight: FontWeight.w800,
                                letterSpacing: -0.5,
                              ),
                            ),
                            const SizedBox(width: 10),
                            IconButton(
                              visualDensity: VisualDensity.compact,
                              onPressed: () =>
                                  setState(() => _hideBalance = !_hideBalance),
                              icon: Icon(
                                _hideBalance
                                    ? Icons.visibility_off_outlined
                                    : Icons.visibility_outlined,
                                color: Colors.white70,
                                size: 20,
                              ),
                            ),
                          ],
                        ),
                        const SizedBox(height: 14),
                        Row(
                          children: [
                            Expanded(
                              child: _BalanceMiniTile(
                                label: 'Income',
                                amount: incomeText,
                                icon: Icons.arrow_downward_rounded,
                                iconColor: const Color(0xFF34D399),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: _BalanceMiniTile(
                                label: 'Expense',
                                amount: expenseText,
                                icon: Icons.arrow_upward_rounded,
                                iconColor: const Color(0xFFF87171),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: _BalanceMiniTile(
                                label: 'Savings',
                                amount: savingsText,
                                icon: Icons.savings_rounded,
                                iconColor: const Color(0xFFFBBF24),
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  );
                },
                loading: () => const SizedBox(height: 140),
                error: (_, _) => const SizedBox.shrink(),
              ),
            ],
          ),
        ),
      ),
    );
  }

  Widget _buildQuickActionsRow(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(horizontal: 16),
      child: Row(
        children: [
          Expanded(
            child: _QuickActionTile(
              label: 'Add\nIncome',
              icon: Icons.add_circle_rounded,
              iconColor: const Color(0xFF10B981),
              onTap: () => _openTransaction(domain.TransactionType.income),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _QuickActionTile(
              label: 'Add\nExpense',
              icon: Icons.remove_circle_rounded,
              iconColor: const Color(0xFFEF4444),
              onTap: () => _openTransaction(domain.TransactionType.expense),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _QuickActionTile(
              label: 'Transfer',
              icon: Icons.swap_horiz_rounded,
              iconColor: const Color(0xFF2563EB),
              onTap: () => _openTransaction(domain.TransactionType.expense),
            ),
          ),
          const SizedBox(width: 10),
          Expanded(
            child: _QuickActionTile(
              label: 'New\nBudget',
              icon: Icons.track_changes_rounded,
              iconColor: const Color(0xFF8B5CF6),
              onTap: () {
                ScaffoldMessenger.of(context).showSnackBar(
                  const SnackBar(
                    content: Text('Open Budgets tab to manage budgets'),
                  ),
                );
              },
            ),
          ),
        ],
      ),
    );
  }

  Widget _buildThisMonthCard(
    BuildContext context,
    MonthlyReport report,
    NumberFormat currencyFormat,
  ) {
    final net = report.totalIncome - report.totalExpense;
    final spentRatio = report.totalIncome > 0
        ? (report.totalExpense / report.totalIncome).clamp(0.0, 1.0)
        : 0.0;
    final spentPercent = (spentRatio * 100).round();
    final monthLabel = DateFormat('MMM yyyy').format(DateTime.now());

    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        children: [
          Row(
            children: [
              const Icon(
                Icons.calendar_today_rounded,
                size: 18,
                color: Color(0xFF1E293B),
              ),
              const SizedBox(width: 8),
              const Text(
                'This Month',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF0F172A),
                ),
              ),
              const Spacer(),
              Text(
                monthLabel,
                style: const TextStyle(
                  fontSize: 13,
                  color: Color(0xFF64748B),
                  fontWeight: FontWeight.w500,
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: Column(
                  children: [
                    _MonthStatRow(
                      icon: Icons.arrow_upward_rounded,
                      iconColor: const Color(0xFF10B981),
                      label: 'Income',
                      amount: currencyFormat.format(report.totalIncome),
                    ),
                    const SizedBox(height: 10),
                    _MonthStatRow(
                      icon: Icons.arrow_downward_rounded,
                      iconColor: const Color(0xFFEF4444),
                      label: 'Expense',
                      amount: currencyFormat.format(report.totalExpense),
                    ),
                    const Padding(
                      padding: EdgeInsets.symmetric(vertical: 10),
                      child: Divider(height: 1),
                    ),
                    Row(
                      children: [
                        const Text(
                          'Net',
                          style: TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 14,
                            color: Color(0xFF0F172A),
                          ),
                        ),
                        const Spacer(),
                        Text(
                          currencyFormat.format(net),
                          style: const TextStyle(
                            fontWeight: FontWeight.w700,
                            fontSize: 15,
                            color: Color(0xFF0F172A),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
              const SizedBox(width: 20),
              SizedBox(
                width: 92,
                height: 92,
                child: Stack(
                  alignment: Alignment.center,
                  children: [
                    SizedBox(
                      width: 86,
                      height: 86,
                      child: CircularProgressIndicator(
                        value: spentRatio,
                        strokeWidth: 9,
                        backgroundColor: const Color(0xFFE2E8F0),
                        valueColor: const AlwaysStoppedAnimation<Color>(
                          Color(0xFF0D9488),
                        ),
                      ),
                    ),
                    Column(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text(
                          '$spentPercent%',
                          style: const TextStyle(
                            fontSize: 18,
                            fontWeight: FontWeight.w800,
                            color: Color(0xFF0F172A),
                          ),
                        ),
                        const Text(
                          'Spent',
                          style: TextStyle(
                            fontSize: 11,
                            color: Color(0xFF64748B),
                          ),
                        ),
                      ],
                    ),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }

  Widget _buildRecentTransactionsCard(
    BuildContext context,
    List<domain.Transaction> transactions,
  ) {
    return Container(
      margin: const EdgeInsets.symmetric(horizontal: 16),
      padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
      decoration: BoxDecoration(
        color: Colors.white,
        borderRadius: BorderRadius.circular(20),
        boxShadow: [
          BoxShadow(
            color: Colors.black.withValues(alpha: 0.04),
            blurRadius: 12,
            offset: const Offset(0, 4),
          ),
        ],
      ),
      child: Column(
        children: [
          Row(
            children: [
              const Text(
                'Recent Transactions',
                style: TextStyle(
                  fontSize: 16,
                  fontWeight: FontWeight.w700,
                  color: Color(0xFF0F172A),
                ),
              ),
              const Spacer(),
              TextButton(
                onPressed: () {
                  ScaffoldMessenger.of(context).showSnackBar(
                    const SnackBar(
                      content: Text('Open Activity tab to view all'),
                    ),
                  );
                },
                child: const Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('View All'),
                    SizedBox(width: 2),
                    Icon(Icons.chevron_right_rounded, size: 18),
                  ],
                ),
              ),
            ],
          ),
          RecentTransactionsList(transactions: transactions),
        ],
      ),
    );
  }
}

class _CircleIconButton extends StatelessWidget {
  final IconData icon;
  final VoidCallback onTap;

  const _CircleIconButton({required this.icon, required this.onTap});

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(20),
      onTap: onTap,
      child: Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(
          color: Colors.white.withValues(alpha: 0.12),
          shape: BoxShape.circle,
        ),
        child: Icon(icon, color: Colors.white, size: 20),
      ),
    );
  }
}

class _BalanceMiniTile extends StatelessWidget {
  final String label;
  final String amount;
  final IconData icon;
  final Color iconColor;

  const _BalanceMiniTile({
    required this.label,
    required this.amount,
    required this.icon,
    required this.iconColor,
  });

  @override
  Widget build(BuildContext context) {
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 10),
      decoration: BoxDecoration(
        color: Colors.white.withValues(alpha: 0.08),
        borderRadius: BorderRadius.circular(14),
        border: Border.all(color: Colors.white.withValues(alpha: 0.1)),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Icon(icon, color: iconColor, size: 15),
              const SizedBox(width: 4),
              Text(
                label,
                style: TextStyle(
                  color: Colors.white.withValues(alpha: 0.75),
                  fontSize: 11,
                ),
              ),
            ],
          ),
          const SizedBox(height: 6),
          FittedBox(
            fit: BoxFit.scaleDown,
            alignment: Alignment.centerLeft,
            child: Text(
              amount,
              style: const TextStyle(
                color: Colors.white,
                fontSize: 13,
                fontWeight: FontWeight.w700,
              ),
            ),
          ),
        ],
      ),
    );
  }
}

class _QuickActionTile extends StatelessWidget {
  final String label;
  final IconData icon;
  final Color iconColor;
  final VoidCallback onTap;

  const _QuickActionTile({
    required this.label,
    required this.icon,
    required this.iconColor,
    required this.onTap,
  });

  @override
  Widget build(BuildContext context) {
    return InkWell(
      borderRadius: BorderRadius.circular(18),
      onTap: onTap,
      child: Container(
        height: 92,
        padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 10),
        decoration: BoxDecoration(
          color: Colors.white,
          borderRadius: BorderRadius.circular(18),
          boxShadow: [
            BoxShadow(
              color: Colors.black.withValues(alpha: 0.04),
              blurRadius: 10,
              offset: const Offset(0, 3),
            ),
          ],
        ),
        child: Column(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            Icon(icon, color: iconColor, size: 30),
            const SizedBox(height: 6),
            Text(
              label,
              textAlign: TextAlign.center,
              maxLines: 2,
              style: const TextStyle(
                fontSize: 11.5,
                fontWeight: FontWeight.w600,
                color: Color(0xFF1E293B),
                height: 1.15,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _MonthStatRow extends StatelessWidget {
  final IconData icon;
  final Color iconColor;
  final String label;
  final String amount;

  const _MonthStatRow({
    required this.icon,
    required this.iconColor,
    required this.label,
    required this.amount,
  });

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Icon(icon, color: iconColor, size: 16),
        const SizedBox(width: 6),
        Text(
          label,
          style: const TextStyle(fontSize: 13.5, color: Color(0xFF475569)),
        ),
        const Spacer(),
        Text(
          amount,
          style: const TextStyle(
            fontSize: 14,
            fontWeight: FontWeight.w700,
            color: Color(0xFF0F172A),
          ),
        ),
      ],
    );
  }
}
