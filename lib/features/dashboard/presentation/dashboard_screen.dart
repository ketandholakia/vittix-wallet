// Redesigned Vittix Wallet dashboard (home tab).
//
// Drop-in replacement for lib/features/dashboard/presentation/dashboard_screen.dart.
// Keeps every feature of the current screen: drawer, wallet switching and
// "Create new wallet", pull to refresh, the user-customisable widget list and
// the Customize Dashboard link. Adds: real total balance, one month card with
// budget progress, a right-hand wallet and profile sidebar, a new-user checklist and a
// hide-amounts toggle that covers the whole screen.
//
// Not compiled or analyzed yet. See README.md for what was
// assumed and what to check first.

import 'package:flutter/foundation.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_animate/flutter_animate.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import 'package:vittix_wallet/core/domain/attention_needed_widget.dart';
import 'package:vittix_wallet/core/domain/forecast_history_widget.dart';
import 'package:vittix_wallet/core/presentation/app_drawer.dart';
import 'package:vittix_wallet/core/presentation/dashboard_shimmer.dart';
import 'package:vittix_wallet/core/presentation/empty_state_widget.dart';
import 'package:vittix_wallet/core/presentation/error_display_widget.dart';
import 'package:vittix_wallet/core/theme/vittix_colors.dart';
import 'package:vittix_wallet/domain/entities/transaction.dart' as domain;
import 'package:vittix_wallet/features/accounts/domain/account.dart';
import 'package:vittix_wallet/features/accounts/presentation/account_form_dialog.dart';
import 'package:vittix_wallet/features/accounts/presentation/accounts_overview_widget.dart';
import 'package:vittix_wallet/features/budgets/presentation/budget_form_dialog.dart';
import 'package:vittix_wallet/features/budgets/presentation/budget_overview_widget.dart';
import 'package:vittix_wallet/features/dashboard/presentation/dashboard_providers.dart';
import 'package:vittix_wallet/features/dashboard/presentation/dashboard_redesign_providers.dart';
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
import 'package:vittix_wallet/features/transactions/presentation/quick_add_widget.dart';
import 'package:vittix_wallet/features/transactions/presentation/transaction_list_screen.dart';
import 'package:vittix_wallet/features/transactions/presentation/transfer_form_screen.dart';
import 'package:vittix_wallet/presentation/screens/dashboard/customize_dashboard_screen.dart';
import 'package:vittix_wallet/presentation/screens/dashboard/widgets/assets_overview_widget.dart';

// Colours that pass 4.5:1 on white for text. VittixColors.successGreen and
// errorRed are kept for fills; these darker shades are for amounts.
const _incomeText = Color(0xFF15803D);
const _expenseText = Color(0xFFB91C1C);
const _warnText = Color(0xFFB45309);
const _mutedText = Color(0xFF475569);

/// Navy in light mode, the theme's dark surface in dark mode, as in the
/// Add Transaction redesign's header.
Color _headerColor(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
    ? VittixColors.darkSurface
    : VittixColors.primaryNavy;

/// Keys of the customisable widgets. The repo's default order list uses
/// different keys ('accounts', 'budgets', ...) that match nothing here, so a
/// fresh install showed no secondary widgets. These are used when the stored
/// order matches none of the known keys.
const _defaultWidgetOrder = <String>[
  'attention_needed',
  'budget_overview',
  'accounts_overview',
  'family_automation',
  'spending_insights_summary',
];

class DashboardScreen extends ConsumerStatefulWidget {
  const DashboardScreen({super.key, this.onViewAllTransactions});

  /// Lets MainScreen switch to the Transactions tab instead of pushing a new
  /// route. When null, "View all" pushes TransactionListScreen.
  final VoidCallback? onViewAllTransactions;

  @override
  ConsumerState<DashboardScreen> createState() => _DashboardScreenState();
}

class _DashboardScreenState extends ConsumerState<DashboardScreen> {
  bool _showSecondarySections = false;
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

  Future<void> _refresh() async {
    ref.invalidate(monthlyReportProvider);
    ref.invalidate(recentTransactionsProvider);
    ref.invalidate(familyBudgetSummaryProvider);
    ref.invalidate(dashboardAccountsProvider);
    ref.invalidate(dashboardMembersProvider);
  }

  @override
  Widget build(BuildContext context) {
    final monthlyReportAsync = ref.watch(monthlyReportProvider);
    final recentAsync = ref.watch(recentTransactionsProvider);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        drawer: const AppDrawer(),
        endDrawer: const _WalletSidebar(),
        backgroundColor: Theme.of(context).brightness == Brightness.light
            ? const Color(0xFFF1F5F9)
            : null,
        body: RefreshIndicator(
          onRefresh: _refresh,
          edgeOffset: MediaQuery.paddingOf(context).top,
          child: ListView(
            padding: EdgeInsets.zero,
            children: [
              const _Header(),
              const _QuickActionsBand(),
              const SizedBox(height: 16),
              monthlyReportAsync.when(
                data: (report) => Column(
                  children: [
                    _GetStartedCard(recent: recentAsync.valueOrNull),
                    _MonthCard(
                      income: report.totalIncome,
                      expense: report.totalExpense,
                    ),
                  ],
                ),
                loading: () => const Padding(
                  padding: EdgeInsets.symmetric(horizontal: 16),
                  child: SizedBox(height: 200, child: DashboardShimmer()),
                ),
                error: (err, _) => ErrorDisplayWidget(
                  message: err.toString(),
                  onRetry: () => ref.invalidate(monthlyReportProvider),
                ),
              ),
              _RecentCard(
                async: recentAsync,
                onViewAll:
                    widget.onViewAllTransactions ??
                    () => Navigator.of(context).push(
                      MaterialPageRoute<void>(
                        builder: (_) => const TransactionListScreen(),
                      ),
                    ),
              ),
              if (_showSecondarySections)
                const _CustomWidgets()
              else
                // DashboardShimmer is a ListView, so it needs a bounded height.
                const SizedBox(height: 240, child: DashboardShimmer()),
              const SizedBox(height: 24),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Money helpers
// ---------------------------------------------------------------------------

String _fmt(WidgetRef ref, double amount, {bool signed = false}) {
  if (ref.watch(hideAmountsProvider)) return '••••';
  final f = ref.watch(currencyFormatProvider);
  final text = f.format(amount.abs());
  if (!signed) return amount < 0 ? '−$text' : text;
  if (amount > 0) return '+$text';
  if (amount < 0) return '−$text';
  return text;
}

/// Splits "₹1,24,580.50" into whole part and ".50" so the paise can be drawn
/// smaller. Falls back to one piece for currencies without decimals.
(String, String) _splitDecimals(String text) {
  final i = text.lastIndexOf('.');
  if (i <= 0 || i < text.length - 3) return (text, '');
  return (text.substring(0, i), text.substring(i));
}

// ---------------------------------------------------------------------------
// Header: menu, wallet chip, notifications, avatar, total balance, accounts
// ---------------------------------------------------------------------------

class _Header extends ConsumerWidget {
  const _Header();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hidden = ref.watch(hideAmountsProvider);
    final totalAsync = ref.watch(totalBalanceProvider);
    final report = ref.watch(monthlyReportProvider).valueOrNull;
    final accounts = ref.watch(dashboardAccountsProvider).valueOrNull ?? [];
    const onNavyMuted = Color(0xC7FFFFFF); // white at 78%

    return Container(
      color: _headerColor(context),
      padding: EdgeInsets.fromLTRB(
        12,
        MediaQuery.paddingOf(context).top + 8,
        12,
        16,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Builder(
                builder: (ctx) => IconButton(
                  tooltip: 'Open menu',
                  color: Colors.white,
                  icon: const Icon(Icons.menu_rounded),
                  onPressed: () => Scaffold.of(ctx).openDrawer(),
                ),
              ),
              const SizedBox(width: 4),
              const Expanded(child: _WalletTitle()),
              const SizedBox(width: 4),
              const _NotificationsButton(),
              const _ProfileAvatar(),
            ],
          ),
          const SizedBox(height: 20),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    const Text(
                      'Total balance',
                      style: TextStyle(color: onNavyMuted, fontSize: 14),
                    ),
                    IconButton(
                      visualDensity: VisualDensity.compact,
                      tooltip: hidden ? 'Show amounts' : 'Hide amounts',
                      color: onNavyMuted,
                      iconSize: 18,
                      icon: Icon(
                        hidden
                            ? Icons.visibility_off_outlined
                            : Icons.visibility_outlined,
                      ),
                      onPressed: () =>
                          ref.read(hideAmountsProvider.notifier).state =
                              !hidden,
                    ),
                  ],
                ),
                totalAsync.when(
                  data: (total) {
                    final (whole, decimals) = _splitDecimals(_fmt(ref, total));
                    return Semantics(
                      label: hidden ? 'Total balance hidden' : null,
                      child: Text.rich(
                        TextSpan(
                          text: whole,
                          children: [
                            TextSpan(
                              text: decimals,
                              style: const TextStyle(
                                fontSize: 24,
                                color: onNavyMuted,
                              ),
                            ),
                          ],
                        ),
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 40,
                          fontWeight: FontWeight.w700,
                          letterSpacing: -1,
                          height: 1.05,
                        ),
                      ),
                    );
                  },
                  loading: () => const SizedBox(
                    height: 42,
                    child: Align(
                      alignment: Alignment.centerLeft,
                      child: SizedBox.square(
                        dimension: 20,
                        child: CircularProgressIndicator(strokeWidth: 2),
                      ),
                    ),
                  ),
                  error: (_, _) => const Text(
                    'Balance unavailable',
                    style: TextStyle(color: Colors.white, fontSize: 20),
                  ),
                ),
                const SizedBox(height: 8),
                if (accounts.isEmpty)
                  const Text(
                    'Add your accounts and their balances to see your real total.',
                    style: TextStyle(color: onNavyMuted, fontSize: 14),
                  )
                else if (report != null)
                  _NetThisMonthChip(net: report.balance),
              ],
            ),
          ),
          const SizedBox(height: 20),
          if (accounts.isEmpty)
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: OutlinedButton.icon(
                style: OutlinedButton.styleFrom(
                  foregroundColor: Colors.white,
                  side: const BorderSide(color: Color(0x73FFFFFF)),
                  shape: const StadiumBorder(),
                  minimumSize: const Size(0, 44),
                ),
                onPressed: () => showAccountFormDialog(context, ref),
                icon: const Icon(Icons.add),
                label: const Text('Add account'),
              ),
            )
          else
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  for (final a in accounts) ...[
                    _AccountPill(item: a),
                    const SizedBox(width: 8),
                  ],
                ],
              ),
            ),
        ],
      ),
    );
  }
}

class _NetThisMonthChip extends ConsumerWidget {
  const _NetThisMonthChip({required this.net});
  final double net;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final positive = net >= 0;
    return Row(
      children: [
        Container(
          padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
          decoration: BoxDecoration(
            color: positive ? const Color(0x295AD84F) : const Color(0x33EF4444),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Text(
            _fmt(ref, net, signed: true),
            style: TextStyle(
              color: positive
                  ? const Color(0xFF7BE472)
                  : const Color(0xFFFCA5A5),
              fontWeight: FontWeight.w600,
              fontSize: 14,
            ),
          ),
        ),
        const SizedBox(width: 6),
        const Text(
          'net this month',
          style: TextStyle(color: Color(0xD9FFFFFF), fontSize: 14),
        ),
      ],
    );
  }
}

class _AccountPill extends ConsumerWidget {
  const _AccountPill({required this.item});
  final AccountWithBalance item;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // A card or loan balance is the amount owed (see accountTransactionEffect),
    // so it is shown as negative.
    final balance = item.account.type.isLiability
        ? -item.balance
        : item.balance;
    return Container(
      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
      decoration: BoxDecoration(
        color: const Color(0x14FFFFFF),
        borderRadius: BorderRadius.circular(14),
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(
            item.account.name,
            style: const TextStyle(color: Color(0xC7FFFFFF), fontSize: 12),
          ),
          Text(
            _fmt(ref, balance),
            style: const TextStyle(
              color: Colors.white,
              fontSize: 14,
              fontWeight: FontWeight.w600,
            ),
          ),
        ],
      ),
    );
  }
}

/// The wallet's name as the header title. Wallet switching, the member you
/// record as and your role now live in the right-hand sidebar
/// ([_WalletSidebar]); tapping the name opens it too.
class _WalletTitle extends ConsumerWidget {
  const _WalletTitle();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final wallet = ref.watch(currentWalletProvider).valueOrNull;
    final name = wallet?.name ?? 'Vittix Wallet';
    return Semantics(
      button: true,
      label: '$name, open wallet and profile',
      excludeSemantics: true,
      child: InkWell(
        borderRadius: BorderRadius.circular(12),
        onTap: () => Scaffold.of(context).openEndDrawer(),
        child: SizedBox(
          height: 44,
          child: Align(
            alignment: Alignment.centerLeft,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Text(
                name,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: const TextStyle(
                  color: Color(0xD9FFFFFF), // white at 85%
                  fontSize: 14,
                  fontWeight: FontWeight.w500,
                ),
              ),
            ),
          ),
        ),
      ),
    );
  }
}

class _NotificationsButton extends ConsumerWidget {
  const _NotificationsButton();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final unread = (ref.watch(walletNotificationsProvider).valueOrNull ?? [])
        .where((n) => n.readAt == null && n.dismissedAt == null)
        .length;
    return IconButton(
      tooltip: unread > 0 ? 'Notifications, $unread unread' : 'Notifications',
      color: Colors.white,
      onPressed: () {
        // ASSUMED: your current build opens a notification screen from the
        // bell. Wire it here; the repo commit has no such screen.
      },
      icon: Badge(
        isLabelVisible: unread > 0,
        backgroundColor: VittixColors.accent,
        smallSize: 9,
        child: const Icon(Icons.notifications_none_rounded),
      ),
    );
  }
}

/// The member shown as "you": the chosen active member, else the owner,
/// else the first member.
DashboardMember? _currentMember(WidgetRef ref) {
  final members = ref.watch(dashboardMembersProvider).valueOrNull ?? [];
  final activeId = ref.watch(activeMemberIdProvider);
  return members.where((m) => m.memberId == activeId).firstOrNull ??
      members.where((m) => m.roleLabel == 'Owner').firstOrNull ??
      members.firstOrNull;
}

String _initial(String name) =>
    name.isEmpty ? '?' : name.characters.first.toUpperCase();

class _ProfileAvatar extends ConsumerWidget {
  const _ProfileAvatar();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final me = _currentMember(ref);
    return Padding(
      padding: const EdgeInsets.only(left: 2, right: 4),
      child: Semantics(
        button: true,
        label: 'Open wallet and profile',
        excludeSemantics: true,
        child: InkResponse(
          radius: 24,
          onTap: () => Scaffold.of(context).openEndDrawer(),
          child: Stack(
            clipBehavior: Clip.none,
            children: [
              CircleAvatar(
                radius: 20,
                backgroundColor: const Color(0xFF1E3A61),
                child: Text(
                  _initial(me?.name ?? ''),
                  style: const TextStyle(
                    color: Colors.white,
                    fontWeight: FontWeight.w600,
                    fontSize: 16,
                  ),
                ),
              ),
              // Small wallet badge so the avatar reads as "wallet and profile".
              Positioned(
                right: -2,
                bottom: -2,
                child: Container(
                  width: 18,
                  height: 18,
                  decoration: BoxDecoration(
                    color: VittixColors.accent,
                    shape: BoxShape.circle,
                    border: Border.all(color: _headerColor(context), width: 2),
                  ),
                  child: const Icon(
                    Icons.account_balance_wallet_outlined,
                    size: 10,
                    color: VittixColors.primaryNavy,
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Right-hand sidebar: you, the current wallet, who you record as, switching
// ---------------------------------------------------------------------------

class _WalletSidebar extends ConsumerWidget {
  const _WalletSidebar();

  Future<void> _select(BuildContext context, WidgetRef ref, int id) async {
    final messenger = ScaffoldMessenger.of(context);
    final nav = Navigator.of(context);
    try {
      await ref.read(currentWalletIdProvider.notifier).selectWallet(id);
      ref.read(activeMemberIdProvider.notifier).state = null;
      nav.pop(); // close the sidebar
    } on Object catch (_) {
      messenger.showSnackBar(
        const SnackBar(content: Text("You can't open that wallet right now.")),
      );
    }
  }

  void _open(BuildContext context, Widget screen) {
    Navigator.of(context)
      ..pop()
      ..push(MaterialPageRoute<void>(builder: (_) => screen));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final wallets = ref.watch(availableWalletsProvider).valueOrNull ?? [];
    final currentId = ref.watch(currentWalletIdProvider);
    final current = wallets.where((w) => w.id == currentId).firstOrNull;
    final members = ref.watch(dashboardMembersProvider).valueOrNull ?? [];
    final me = _currentMember(ref);
    final others = wallets.where((w) => w.id != currentId).toList();

    return Drawer(
      width: 320,
      shape: const RoundedRectangleBorder(
        borderRadius: BorderRadius.horizontal(left: Radius.circular(28)),
      ),
      child: SafeArea(
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            Expanded(
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 16, 16, 8),
                children: [
                  // You
                  Row(
                    crossAxisAlignment: CrossAxisAlignment.start,
                    children: [
                      CircleAvatar(
                        radius: 28,
                        backgroundColor: VittixColors.primaryNavy,
                        foregroundColor: Colors.white,
                        child: Text(
                          _initial(me?.name ?? ''),
                          style: const TextStyle(
                            fontSize: 22,
                            fontWeight: FontWeight.w700,
                          ),
                        ),
                      ),
                      const SizedBox(width: 12),
                      Expanded(
                        child: Padding(
                          padding: const EdgeInsets.only(top: 4),
                          child: Column(
                            crossAxisAlignment: CrossAxisAlignment.start,
                            children: [
                              Text(
                                me?.name ?? 'You',
                                style: theme.textTheme.titleMedium?.copyWith(
                                  fontWeight: FontWeight.w700,
                                ),
                              ),
                              if (me != null && current != null)
                                Text(
                                  '${me.roleLabel} of ${current.name}',
                                  style: const TextStyle(
                                    fontSize: 13,
                                    color: _mutedText,
                                  ),
                                ),
                            ],
                          ),
                        ),
                      ),
                      IconButton.filledTonal(
                        tooltip: 'Close',
                        onPressed: () => Navigator.of(context).pop(),
                        icon: const Icon(Icons.close_rounded, size: 20),
                      ),
                    ],
                  ),
                  const SizedBox(height: 16),

                  // Current wallet and who new entries are recorded under
                  if (current != null)
                    Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(
                        color: theme.colorScheme.surfaceContainerLow,
                        borderRadius: BorderRadius.circular(18),
                        border: Border.all(
                          color: theme.colorScheme.outlineVariant,
                        ),
                      ),
                      child: Column(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          const Text(
                            'CURRENT WALLET',
                            style: TextStyle(
                              fontSize: 12,
                              fontWeight: FontWeight.w600,
                              letterSpacing: 0.3,
                              color: _mutedText,
                            ),
                          ),
                          const SizedBox(height: 8),
                          Row(
                            children: [
                              Container(
                                width: 36,
                                height: 36,
                                decoration: BoxDecoration(
                                  color: VittixColors.accent,
                                  borderRadius: BorderRadius.circular(12),
                                ),
                                child: const Icon(
                                  Icons.account_balance_wallet_outlined,
                                  size: 18,
                                  color: VittixColors.primaryNavy,
                                ),
                              ),
                              const SizedBox(width: 10),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(
                                      current.name,
                                      style: const TextStyle(
                                        fontSize: 15,
                                        fontWeight: FontWeight.w600,
                                      ),
                                    ),
                                    Text(
                                      members.length > 1
                                          ? '${_walletTypeLabel(current.type)} · ${members.length} members'
                                          : _walletTypeLabel(current.type),
                                      style: const TextStyle(
                                        fontSize: 13,
                                        color: _mutedText,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          ),
                          if (members.length > 1) ...[
                            const SizedBox(height: 12),
                            const Text(
                              'Adding as',
                              style: TextStyle(
                                fontSize: 13,
                                fontWeight: FontWeight.w600,
                              ),
                            ),
                            const SizedBox(height: 6),
                            Wrap(
                              spacing: 6,
                              runSpacing: 6,
                              children: [
                                for (final m in members)
                                  ChoiceChip(
                                    avatar: CircleAvatar(
                                      child: Text(_initial(m.name)),
                                    ),
                                    label: Text(m.name),
                                    tooltip: '${m.name}, ${m.roleLabel}',
                                    selected: m.memberId == me?.memberId,
                                    onSelected: (_) =>
                                        ref
                                            .read(
                                              activeMemberIdProvider.notifier,
                                            )
                                            .state = m
                                            .memberId,
                                  ),
                              ],
                            ),
                          ],
                        ],
                      ),
                    ),
                  const SizedBox(height: 16),

                  // Switch wallet
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          'Switch wallet',
                          style: theme.textTheme.titleSmall?.copyWith(
                            fontWeight: FontWeight.w700,
                            fontSize: 16,
                          ),
                        ),
                      ),
                      FilledButton.tonalIcon(
                        onPressed: () => _open(
                          context,
                          const guided_onboarding_alias.GuidedOnboardingScreen(),
                        ),
                        icon: const Icon(Icons.add, size: 16),
                        label: const Text('New'),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  if (current != null)
                    _WalletTile(
                      name: current.name,
                      subtitle: me?.roleLabel ?? _walletTypeLabel(current.type),
                      selected: true,
                      onTap: () => Navigator.of(context).pop(),
                    ),
                  for (final w in others)
                    _WalletTile(
                      name: w.name,
                      subtitle: _walletTypeLabel(w.type),
                      selected: false,
                      onTap: () => _select(context, ref, w.id),
                    ),
                ],
              ),
            ),
            const Divider(height: 1),
            ListTile(
              contentPadding: const EdgeInsets.symmetric(horizontal: 20),
              leading: const Icon(Icons.group_outlined),
              title: const Text(
                'Manage members and invites',
                style: TextStyle(fontWeight: FontWeight.w600),
              ),
              onTap: () => _open(context, const WalletMembersScreen()),
            ),
            const SizedBox(height: 8),
          ],
        ),
      ),
    );
  }
}

String _walletTypeLabel(String type) => switch (type) {
  'personal' => 'Personal',
  'family' => 'Family',
  'shared' => 'Shared',
  _ => type.isEmpty ? 'Wallet' : '${type[0].toUpperCase()}${type.substring(1)}',
};

class _WalletTile extends StatelessWidget {
  const _WalletTile({
    required this.name,
    required this.subtitle,
    required this.selected,
    required this.onTap,
  });

  final String name;
  final String subtitle;
  final bool selected;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return ListTile(
      contentPadding: const EdgeInsets.symmetric(horizontal: 10),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14)),
      tileColor: selected
          ? VittixColors.successGreen.withValues(alpha: 0.08)
          : null,
      onTap: onTap,
      selected: selected,
      leading: Container(
        width: 36,
        height: 36,
        decoration: BoxDecoration(
          color: VittixColors.primaryNavy,
          borderRadius: BorderRadius.circular(12),
        ),
        alignment: Alignment.center,
        child: Text(
          _initial(name),
          style: const TextStyle(
            color: Colors.white,
            fontWeight: FontWeight.w700,
          ),
        ),
      ),
      title: Text(
        name,
        style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
      ),
      subtitle: Text(subtitle, style: const TextStyle(fontSize: 12)),
      trailing: selected
          ? const Icon(Icons.check_rounded, color: _incomeText)
          : null,
    );
  }
}

// ---------------------------------------------------------------------------
// Quick actions, overlapping the bottom of the navy header
// ---------------------------------------------------------------------------

class _QuickActionsBand extends StatelessWidget {
  const _QuickActionsBand();

  @override
  Widget build(BuildContext context) {
    return Stack(
      children: [
        Positioned(
          top: 0,
          left: 0,
          right: 0,
          height: 40,
          child: Container(
            decoration: BoxDecoration(
              color: _headerColor(context),
              borderRadius: const BorderRadius.vertical(
                bottom: Radius.circular(28),
              ),
            ),
          ),
        ),
        const Padding(
          padding: EdgeInsets.symmetric(horizontal: 16),
          child: _QuickActions(),
        ),
      ],
    );
  }
}

class _QuickActions extends ConsumerWidget {
  const _QuickActions();

  void _addTransaction(BuildContext context, domain.TransactionType type) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => AddTransactionScreen(initialType: type),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Card(
      elevation: 3,
      shadowColor: VittixColors.primaryNavy.withValues(alpha: 0.12),
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 14, horizontal: 8),
        child: Row(
          children: [
            _ActionButton(
              label: 'Expense',
              icon: Icons.remove_rounded,
              fg: _expenseText,
              bg: const Color(0xFFFEE2E2),
              onTap: () =>
                  _addTransaction(context, domain.TransactionType.expense),
            ),
            _ActionButton(
              label: 'Income',
              icon: Icons.add_rounded,
              fg: _incomeText,
              bg: const Color(0xFFDCFCE7),
              onTap: () =>
                  _addTransaction(context, domain.TransactionType.income),
            ),
            _ActionButton(
              label: 'Transfer',
              icon: Icons.swap_horiz_rounded,
              fg: const Color(0xFF1D4ED8),
              bg: const Color(0xFFDBEAFE),
              onTap: () => Navigator.of(context).push(
                MaterialPageRoute<void>(
                  builder: (_) => const TransferFormScreen(),
                ),
              ),
            ),
            _ActionButton(
              label: 'Budget',
              icon: Icons.pie_chart_outline_rounded,
              fg: const Color(0xFF6D28D9),
              bg: const Color(0xFFEDE9FE),
              onTap: () async {
                await showBudgetFormDialog(context, ref);
                ref.invalidate(familyBudgetSummaryProvider);
              },
            ),
          ],
        ),
      ),
    );
  }
}

class _ActionButton extends StatelessWidget {
  const _ActionButton({
    required this.label,
    required this.icon,
    required this.fg,
    required this.bg,
    required this.onTap,
  });

  final String label;
  final IconData icon;
  final Color fg;
  final Color bg;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return Expanded(
      child: Semantics(
        button: true,
        label: label,
        excludeSemantics: true,
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 2),
            child: Column(
              mainAxisSize: MainAxisSize.min,
              children: [
                Container(
                  width: 52,
                  height: 52,
                  decoration: BoxDecoration(
                    color: bg,
                    borderRadius: BorderRadius.circular(18),
                  ),
                  child: Icon(icon, color: fg, size: 26),
                ),
                const SizedBox(height: 6),
                Text(
                  label,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: const TextStyle(
                    fontSize: 13,
                    fontWeight: FontWeight.w500,
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Month card: money in / out once, plus budget progress
// ---------------------------------------------------------------------------

class _MonthCard extends ConsumerWidget {
  const _MonthCard({required this.income, required this.expense});

  final double income;
  final double expense;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final theme = Theme.of(context);
    final now = DateTime.now();
    final lastDay = DateTime(now.year, now.month + 1, 0).day;
    final daysLeft = lastDay - now.day;
    final budgetAsync = ref.watch(familyBudgetSummaryProvider);

    // Brand-new wallet with nothing this month: the Get started card covers it.
    if (income == 0 && expense == 0 && budgetAsync.valueOrNull == null) {
      return const SizedBox.shrink();
    }

    return _SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            crossAxisAlignment: CrossAxisAlignment.baseline,
            textBaseline: TextBaseline.alphabetic,
            children: [
              Expanded(
                child: Text(
                  DateFormat.MMMM().format(now),
                  style: theme.textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                    fontSize: 18,
                  ),
                ),
              ),
              Text(
                daysLeft == 1 ? '1 day left' : '$daysLeft days left',
                style: const TextStyle(fontSize: 13, color: _mutedText),
              ),
            ],
          ),
          const SizedBox(height: 16),
          Row(
            children: [
              Expanded(
                child: _MoneyFigure(
                  label: 'Money in',
                  amount: _fmt(ref, income),
                  icon: Icons.south_west_rounded,
                  fg: _incomeText,
                  bg: const Color(0xFFDCFCE7),
                ),
              ),
              const SizedBox(width: 12),
              Expanded(
                child: _MoneyFigure(
                  label: 'Money out',
                  amount: _fmt(ref, expense),
                  icon: Icons.north_east_rounded,
                  fg: _expenseText,
                  bg: const Color(0xFFFEE2E2),
                ),
              ),
            ],
          ),
          const SizedBox(height: 16),
          const Divider(height: 1),
          const SizedBox(height: 14),
          budgetAsync.when(
            data: (b) => b.totalBudget <= 0
                ? _NoBudget(onSet: () => showBudgetFormDialog(context, ref))
                : _BudgetProgress(
                    spent: b.totalSpent,
                    budget: b.totalBudget,
                    daysLeft: daysLeft,
                  ),
            loading: () => const LinearProgressIndicator(),
            error: (_, _) =>
                _NoBudget(onSet: () => showBudgetFormDialog(context, ref)),
          ),
        ],
      ),
    );
  }
}

class _MoneyFigure extends StatelessWidget {
  const _MoneyFigure({
    required this.label,
    required this.amount,
    required this.icon,
    required this.fg,
    required this.bg,
  });

  final String label;
  final String amount;
  final IconData icon;
  final Color fg;
  final Color bg;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: bg,
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(icon, size: 18, color: fg),
        ),
        const SizedBox(width: 10),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                label,
                style: const TextStyle(fontSize: 13, color: _mutedText),
              ),
              FittedBox(
                fit: BoxFit.scaleDown,
                alignment: Alignment.centerLeft,
                child: Text(
                  amount,
                  style: TextStyle(
                    fontSize: 17,
                    fontWeight: FontWeight.w700,
                    color: fg,
                  ),
                ),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

class _BudgetProgress extends ConsumerWidget {
  const _BudgetProgress({
    required this.spent,
    required this.budget,
    required this.daysLeft,
  });

  final double spent;
  final double budget;
  final int daysLeft;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final ratio = spent / budget;
    final pct = (ratio * 100).round();
    final left = budget - spent;
    final over = left < 0;
    final barColor = over
        ? VittixColors.errorRed
        : ratio >= 0.8
        ? VittixColors.warningAmber
        : VittixColors.successGreen;
    final pctColor = over
        ? _expenseText
        : ratio >= 0.8
        ? _warnText
        : _incomeText;
    final perDay = (!over && daysLeft > 0) ? left / (daysLeft + 1) : null;

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(
          children: [
            const Expanded(
              child: Text(
                'Monthly budget',
                style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600),
              ),
            ),
            Text.rich(
              TextSpan(
                text: _fmt(ref, spent),
                style: const TextStyle(fontWeight: FontWeight.w700),
                children: [
                  TextSpan(
                    text: ' of ${_fmt(ref, budget)}',
                    style: const TextStyle(
                      fontWeight: FontWeight.w400,
                      color: _mutedText,
                    ),
                  ),
                ],
              ),
              style: const TextStyle(fontSize: 14),
            ),
          ],
        ),
        const SizedBox(height: 8),
        Semantics(
          label: '$pct percent of budget used',
          child: ClipRRect(
            borderRadius: BorderRadius.circular(5),
            child: LinearProgressIndicator(
              value: ratio.clamp(0.0, 1.0),
              minHeight: 10,
              color: barColor,
              backgroundColor: VittixColors.border,
            ),
          ),
        ),
        const SizedBox(height: 8),
        Row(
          children: [
            Expanded(
              child: Text.rich(
                TextSpan(
                  children: [
                    TextSpan(
                      text: over ? 'Over by ${_fmt(ref, -left)}' : '$pct% used',
                      style: TextStyle(
                        color: pctColor,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    if (!over) TextSpan(text: ' · ${_fmt(ref, left)} left'),
                  ],
                ),
                style: const TextStyle(fontSize: 13, color: _mutedText),
              ),
            ),
            if (perDay != null)
              Text(
                'about ${_fmt(ref, perDay)} a day',
                style: const TextStyle(fontSize: 13, color: _mutedText),
              ),
          ],
        ),
      ],
    );
  }
}

class _NoBudget extends StatelessWidget {
  const _NoBudget({required this.onSet});
  final VoidCallback onSet;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        const Expanded(
          child: Text(
            'Set a monthly budget to see how much is left each day.',
            style: TextStyle(fontSize: 14, color: _mutedText),
          ),
        ),
        const SizedBox(width: 12),
        OutlinedButton(onPressed: onSet, child: const Text('Set budget')),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Get started (new users)
// ---------------------------------------------------------------------------

class _GetStartedCard extends ConsumerWidget {
  const _GetStartedCard({required this.recent});

  /// Null while loading; the card waits for data so it doesn't flash.
  final List<domain.Transaction>? recent;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(getStartedDismissedProvider) || recent == null) {
      return const SizedBox.shrink();
    }
    final accounts = ref.watch(dashboardAccountsProvider).valueOrNull;
    final budget = ref.watch(familyBudgetSummaryProvider).valueOrNull;
    final members = ref.watch(dashboardMembersProvider).valueOrNull;
    if (accounts == null || budget == null || members == null) {
      return const SizedBox.shrink();
    }

    final hasBalance = accounts.any(
      (a) => a.balance != 0 || a.account.openingBalance != 0,
    );
    final hasTransaction = recent!.isNotEmpty;
    final hasBudget = budget.totalBudget > 0;
    final hasFamily = members.length > 1;

    final steps = <_Step>[
      const _Step('Create a wallet', null, true, null, null),
      _Step(
        'Add an account balance',
        'So your total balance is right',
        hasBalance,
        'Add',
        () => showAccountFormDialog(context, ref),
      ),
      _Step(
        'Record your first expense',
        'Or scan a receipt',
        hasTransaction,
        'Add',
        () => Navigator.of(context).push(
          MaterialPageRoute<void>(
            builder: (_) => const AddTransactionScreen(
              initialType: domain.TransactionType.expense,
            ),
          ),
        ),
      ),
      _Step(
        'Set a monthly budget',
        'See how much is left each day',
        hasBudget,
        'Set',
        () => showBudgetFormDialog(context, ref),
      ),
      _Step(
        'Invite family',
        'Optional, for shared wallets',
        hasFamily,
        'Invite',
        () => Navigator.of(context).push(
          MaterialPageRoute<void>(builder: (_) => const WalletMembersScreen()),
        ),
      ),
    ];
    final done = steps.where((s) => s.done).length;
    // Required steps are the first four; family is optional.
    if (steps.take(4).every((s) => s.done)) return const SizedBox.shrink();
    final firstOpen = steps.indexWhere((s) => !s.done);

    return _SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Row(
            children: [
              Expanded(
                child: Text(
                  'Get started',
                  style: Theme.of(context).textTheme.titleLarge?.copyWith(
                    fontWeight: FontWeight.w700,
                    fontSize: 18,
                  ),
                ),
              ),
              Text(
                '$done of ${steps.length} done',
                style: const TextStyle(fontSize: 13, color: _mutedText),
              ),
              IconButton(
                tooltip: 'Hide checklist',
                visualDensity: VisualDensity.compact,
                icon: const Icon(Icons.close_rounded, size: 20),
                onPressed: () =>
                    ref.read(getStartedDismissedProvider.notifier).state = true,
              ),
            ],
          ),
          const SizedBox(height: 4),
          ClipRRect(
            borderRadius: BorderRadius.circular(3),
            child: LinearProgressIndicator(
              value: done / steps.length,
              minHeight: 6,
              color: VittixColors.accent,
              backgroundColor: VittixColors.border,
            ),
          ),
          const SizedBox(height: 4),
          for (var i = 0; i < steps.length; i++)
            _StepRow(step: steps[i], primary: i == firstOpen),
        ],
      ),
    );
  }
}

class _Step {
  const _Step(this.title, this.subtitle, this.done, this.action, this.onTap);
  final String title;
  final String? subtitle;
  final bool done;
  final String? action;
  final VoidCallback? onTap;
}

class _StepRow extends StatelessWidget {
  const _StepRow({required this.step, required this.primary});
  final _Step step;
  final bool primary;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.symmetric(vertical: 8),
      child: Row(
        children: [
          if (step.done)
            const CircleAvatar(
              radius: 14,
              backgroundColor: _incomeText,
              child: Icon(Icons.check_rounded, size: 16, color: Colors.white),
            )
          else
            Container(
              width: 28,
              height: 28,
              decoration: BoxDecoration(
                shape: BoxShape.circle,
                border: Border.all(color: const Color(0xFFCBD5E1), width: 2),
              ),
            ),
          const SizedBox(width: 12),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  step.title,
                  style: TextStyle(
                    fontSize: 15,
                    fontWeight: step.done ? FontWeight.w500 : FontWeight.w600,
                    color: step.done ? _mutedText : null,
                    decoration: step.done ? TextDecoration.lineThrough : null,
                  ),
                ),
                if (step.subtitle != null && !step.done)
                  Text(
                    step.subtitle!,
                    style: const TextStyle(fontSize: 13, color: _mutedText),
                  ),
              ],
            ),
          ),
          if (!step.done && step.action != null)
            primary
                ? FilledButton(onPressed: step.onTap, child: Text(step.action!))
                : FilledButton.tonal(
                    onPressed: step.onTap,
                    child: Text(step.action!),
                  ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Recent transactions, grouped by day
// ---------------------------------------------------------------------------

class _RecentCard extends ConsumerWidget {
  const _RecentCard({required this.async, required this.onViewAll});

  final AsyncValue<List<domain.Transaction>> async;
  final VoidCallback onViewAll;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return _SectionCard(
      padding: const EdgeInsets.symmetric(vertical: 6),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 4, 8, 0),
            child: Row(
              children: [
                Expanded(
                  child: Text(
                    'Recent',
                    style: Theme.of(context).textTheme.titleLarge?.copyWith(
                      fontWeight: FontWeight.w700,
                      fontSize: 18,
                    ),
                  ),
                ),
                if ((async.valueOrNull ?? []).isNotEmpty)
                  TextButton(
                    onPressed: onViewAll,
                    child: const Row(
                      mainAxisSize: MainAxisSize.min,
                      children: [
                        Text('View all'),
                        Icon(Icons.chevron_right_rounded, size: 18),
                      ],
                    ),
                  ),
              ],
            ),
          ),
          async.when(
            data: (txs) => txs.isEmpty
                ? Padding(
                    padding: const EdgeInsets.symmetric(vertical: 20),
                    child: EmptyStateWidget(
                      icon: Icons.swap_horiz_rounded,
                      message: 'No transactions yet',
                      subMessage:
                          'Your income and expenses will show here, newest first.',
                      action: FilledButton.icon(
                        onPressed: () => Navigator.of(context).push(
                          MaterialPageRoute<void>(
                            builder: (_) => const AddTransactionScreen(
                              initialType: domain.TransactionType.expense,
                            ),
                          ),
                        ),
                        icon: const Icon(Icons.add),
                        label: const Text('Add expense'),
                      ),
                    ),
                  )
                : Column(children: _grouped(txs.take(5).toList())),
            loading: () => const Padding(
              padding: EdgeInsets.all(24),
              child: Center(child: CircularProgressIndicator()),
            ),
            error: (err, _) => Padding(
              padding: const EdgeInsets.all(18),
              child: Text("Couldn't load recent transactions: $err"),
            ),
          ),
        ],
      ),
    );
  }

  List<Widget> _grouped(List<domain.Transaction> txs) {
    final today = DateUtils.dateOnly(DateTime.now());
    String label(DateTime d) {
      final day = DateUtils.dateOnly(d);
      final diff = today.difference(day).inDays;
      if (diff == 0) return 'Today';
      if (diff == 1) return 'Yesterday';
      return DateFormat.MMMEd().format(day);
    }

    final out = <Widget>[];
    String? current;
    for (final tx in txs) {
      final l = label(tx.date);
      if (l != current) {
        current = l;
        out.add(
          Padding(
            padding: const EdgeInsets.fromLTRB(18, 10, 18, 2),
            child: Text(
              l,
              style: const TextStyle(
                fontSize: 12,
                fontWeight: FontWeight.w600,
                color: _mutedText,
              ),
            ),
          ),
        );
      }
      out.add(_TransactionRow(tx: tx));
    }
    return out;
  }
}

class _TransactionRow extends ConsumerWidget {
  const _TransactionRow({required this.tx});
  final domain.Transaction tx;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Same transfer test as TransactionListItem in the repo.
    final isTransfer = domain.isTransferTransaction(tx);
    final isExpense = tx.type == domain.TransactionType.expense;
    final title = isTransfer
        ? (tx.note?.replaceFirst('[Transfer]', '').trim() ?? 'Transfer')
        : (tx.payee?.name ??
              (tx.note?.isNotEmpty == true ? tx.note! : tx.category.name));
    final subtitle = isTransfer
        ? 'Transfer'
        : '${tx.category.name} · ${tx.account.name}';
    final amountColor = isTransfer
        ? _mutedText
        : isExpense
        ? _expenseText
        : _incomeText;
    final amountText = isTransfer
        ? _fmt(ref, tx.amount)
        : _fmt(ref, isExpense ? -tx.amount : tx.amount, signed: true);

    return InkWell(
      onTap: () => Navigator.of(context).push(
        MaterialPageRoute<void>(
          builder: (_) => AddTransactionScreen(existingTransaction: tx),
        ),
      ),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 18, vertical: 10),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: (isTransfer ? Colors.blueGrey : tx.category.color)
                    .withValues(alpha: 0.14),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(
                isTransfer ? Icons.swap_horiz_rounded : tx.category.icon,
                size: 20,
                color: isTransfer
                    ? Colors.blueGrey.shade700
                    : tx.category.color,
              ),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    title.isEmpty ? 'Transfer' : title,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(
                      fontSize: 15,
                      fontWeight: FontWeight.w600,
                    ),
                  ),
                  Text(
                    subtitle,
                    maxLines: 1,
                    overflow: TextOverflow.ellipsis,
                    style: const TextStyle(fontSize: 13, color: _mutedText),
                  ),
                ],
              ),
            ),
            const SizedBox(width: 8),
            Text(
              amountText,
              style: TextStyle(
                fontSize: 15,
                fontWeight: FontWeight.w600,
                color: amountColor,
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// User-customisable widgets (unchanged feature, new defaults)
// ---------------------------------------------------------------------------

class _CustomWidgets extends ConsumerWidget {
  const _CustomWidgets();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final storedOrder = ref.watch(dashboardWidgetsOrderProvider);
    final hidden = ref.watch(dashboardWidgetsHiddenProvider);

    final widgetMap = <String, Widget>{
      // Quick add and recent transactions now have fixed places above, so
      // they are only drawn here if the user put them in their list.
      'quick_add': const Padding(
        padding: EdgeInsets.fromLTRB(16, 12, 16, 0),
        child: QuickAddWidget(),
      ),
      'spending_streak': const SpendingStreakWidget(),
      'accounts_overview': const AccountsOverviewWidget(),
      'assets_overview': const AssetsOverviewWidget(),
      'attention_needed': const AttentionNeededWidget(),
      'family_automation': const FamilyAutomationDashboard(),
      'budget_overview': const BudgetOverviewWidget(),
      'debts_overview': const SizedBox.shrink(),
      'wallet_member_summary': const WalletMemberSummaryWidget(),
      'family_financial_summary': const FamilyFinancialSummaryWidget(),
      'forecast_history': const ForecastHistoryWidget(),
      'family_goal_summary': const FamilyGoalSummaryWidget(),
      'spending_insights_summary': const SpendingInsightsSummaryWidget(),
      'beta_metrics': const BetaMetricsWidget(),
      'wallet_activity_feed': const SizedBox.shrink(),
    };

    final order = storedOrder.any(widgetMap.containsKey)
        ? storedOrder
        : _defaultWidgetOrder;
    final visible = order
        .where((id) => hidden[id] != true && widgetMap.containsKey(id))
        .map((id) => widgetMap[id]!)
        .toList();

    return Column(
      children: [
        for (final (i, w) in visible.indexed)
          w
              .animate()
              .fade(duration: 400.ms, delay: (25 + i * 25).ms)
              .slideY(begin: 0.08, curve: Curves.easeOutQuad),
        const SizedBox(height: 8),
        TextButton.icon(
          onPressed: () => Navigator.of(context).push(
            MaterialPageRoute<void>(
              builder: (_) => const CustomizeDashboardScreen(),
            ),
          ),
          icon: const Icon(Icons.tune_rounded),
          label: const Text('Customize dashboard'),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Shared card shell
// ---------------------------------------------------------------------------

class _SectionCard extends StatelessWidget {
  const _SectionCard({
    required this.child,
    this.padding = const EdgeInsets.all(18),
  });

  final Widget child;
  final EdgeInsets padding;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Card(
        elevation: 0,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        child: Padding(padding: padding, child: child),
      ),
    );
  }
}
