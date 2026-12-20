// Redesigned Vittix Wallet Reports tab.
//
// Drop-in replacement for lib/features/reports/presentation/reports_screen.dart.
// `ReportsScreen()` keeps its no-argument constructor, so MainScreen needs no
// change. The four detailed reports (category, account, trend, heatmap) are
// kept and opened from the card they belong to.
//
// Written against GitHub ketandholakia/vittix-wallet at commit e26eb7e.
// See README.md for assumptions.

import 'dart:math' as math;

import 'package:fl_chart/fl_chart.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_riverpod/flutter_riverpod.dart';
import 'package:intl/intl.dart';

import 'package:vittix_wallet/core/presentation/app_drawer.dart';
import 'package:vittix_wallet/core/presentation/error_display_widget.dart';
import 'package:vittix_wallet/core/theme/vittix_colors.dart';
import 'package:vittix_wallet/domain/entities/transaction.dart' as domain;
import 'package:vittix_wallet/features/accounts/presentation/account_report_screen.dart';
import 'package:vittix_wallet/features/categories/presentation/category_report_screen.dart';
import 'package:vittix_wallet/features/reports/presentation/reports/report_summary.dart';
import 'package:vittix_wallet/features/reports/presentation/reports/reports_providers.dart';
import 'package:vittix_wallet/features/reports/presentation/spending_heatmap_screen.dart';
import 'package:vittix_wallet/features/reports/presentation/trend_report_screen.dart';
import 'package:vittix_wallet/features/settings/presentation/settings_providers.dart';
import 'package:vittix_wallet/features/transactions/presentation/add_transaction_screen.dart';

// Text colours that pass 4.5:1 on white. Same values as the dashboard and
// Add Transaction redesigns.
const _incomeText = Color(0xFF15803D);
const _expenseText = Color(0xFFB91C1C);
const _onNavyMuted = Color(0xC7FFFFFF); // white at 78%
const _onNavyTile = Color(0x14FFFFFF); // white at 8%

Color _headerColor(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
    ? VittixColors.darkSurface
    : VittixColors.primaryNavy;

Color _muted(BuildContext context) =>
    Theme.of(context).brightness == Brightness.dark
    ? Theme.of(context).colorScheme.onSurfaceVariant
    : const Color(0xFF475569);

/// A darker shade of a category or account colour for icons and text on a
/// light tint, so pale colours still read.
Color _deep(Color c) {
  final hsl = HSLColor.fromColor(c);
  return hsl.lightness > 0.4 ? hsl.withLightness(0.36).toColor() : c;
}

String _money(WidgetRef ref, double amount) {
  final f = ref.watch(currencyFormatProvider);
  final text = f.format(amount.abs());
  return amount < 0 ? '−$text' : text;
}

/// Currency without paise, for big figures and comparisons.
String _moneyWhole(WidgetRef ref, double amount) {
  final f = ref.watch(currencyFormatProvider);
  final whole = NumberFormat.currency(
    locale: f.locale,
    symbol: f.currencySymbol,
    decimalDigits: 0,
  );
  final text = whole.format(amount.abs());
  return amount < 0 ? '−$text' : text;
}

String _percent(double fraction) => '${(fraction * 100).round()}%';

class ReportsScreen extends ConsumerWidget {
  const ReportsScreen({super.key});

  Future<void> _refresh(WidgetRef ref) async {
    ref.invalidate(reportMonthTransactionsProvider);
    ref.invalidate(reportTrendProvider);
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final summaryAsync = ref.watch(reportSummaryProvider);

    return AnnotatedRegion<SystemUiOverlayStyle>(
      value: SystemUiOverlayStyle.light,
      child: Scaffold(
        drawer: const AppDrawer(),
        backgroundColor: Theme.of(context).brightness == Brightness.light
            ? const Color(0xFFF1F5F9)
            : null,
        body: RefreshIndicator(
          onRefresh: () => _refresh(ref),
          edgeOffset: MediaQuery.paddingOf(context).top,
          child: ListView(
            padding: EdgeInsets.zero,
            children: [
              _Header(summary: summaryAsync),
              const SizedBox(height: 16),
              ...summaryAsync.when(
                data: (s) => s.hasSpending
                    ? [
                        _WhereItWentCard(summary: s),
                        if (s.insights.isNotEmpty) _InsightsCard(summary: s),
                        const _TrendCard(),
                        _DayByDayCard(summary: s),
                        _AccountsCard(summary: s),
                      ]
                    : [_EmptyState(summary: s)],
                loading: () => const [
                  Padding(
                    padding: EdgeInsets.all(48),
                    child: Center(child: CircularProgressIndicator()),
                  ),
                ],
                error: (err, _) => [
                  ErrorDisplayWidget(
                    message: err.toString(),
                    onRetry: () =>
                        ref.invalidate(reportMonthTransactionsProvider),
                  ),
                ],
              ),
              const SizedBox(height: 8),
            ],
          ),
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Header: menu, title, month stepper, headline figure, three small figures
// ---------------------------------------------------------------------------

class _Header extends ConsumerWidget {
  const _Header({required this.summary});

  final AsyncValue<ReportSummary> summary;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final walletName = ref.watch(currentWalletProvider).valueOrNull?.name;
    final s = summary.valueOrNull;

    return Container(
      decoration: BoxDecoration(
        color: _headerColor(context),
        borderRadius: const BorderRadius.vertical(bottom: Radius.circular(28)),
      ),
      padding: EdgeInsets.fromLTRB(
        12,
        MediaQuery.paddingOf(context).top + 8,
        12,
        20,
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
              const Expanded(
                child: Text(
                  'Reports',
                  style: TextStyle(
                    color: Colors.white,
                    fontSize: 20,
                    fontWeight: FontWeight.w700,
                  ),
                ),
              ),
              if (walletName != null)
                Flexible(
                  child: Padding(
                    padding: const EdgeInsets.only(right: 8),
                    child: Text(
                      walletName,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(
                        color: Color(0xD9FFFFFF),
                        fontSize: 14,
                        fontWeight: FontWeight.w500,
                      ),
                    ),
                  ),
                ),
            ],
          ),
          const SizedBox(height: 16),
          const Padding(
            padding: EdgeInsets.symmetric(horizontal: 4),
            child: _MonthStepper(),
          ),
          const SizedBox(height: 16),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 4),
            child: s == null
                ? const SizedBox(height: 96)
                : s.hasSpending
                ? _Headline(summary: s)
                : _EmptyHeadline(summary: s),
          ),
          if (s != null && s.hasSpending) ...[
            const SizedBox(height: 16),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 4),
              child: Row(
                children: [
                  Expanded(
                    child: _StatTile(
                      label: 'Money in',
                      value: _moneyWhole(ref, s.income),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _StatTile(
                      label: 'You kept',
                      value: s.keptRate == null ? '–' : _percent(s.keptRate!),
                      semantics: s.keptRate == null
                          ? 'You kept: no income this month'
                          : null,
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: _StatTile(
                      label: 'Per day',
                      value: _moneyWhole(ref, s.perDay),
                    ),
                  ),
                ],
              ),
            ),
          ],
        ],
      ),
    );
  }
}

class _MonthStepper extends ConsumerWidget {
  const _MonthStepper();

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final month = ref.watch(reportMonthProvider);
    final isCurrent = month == monthStart(DateTime.now());
    final label = DateFormat.yMMMM().format(month);

    void go(int delta) => ref.read(reportMonthProvider.notifier).state =
        DateTime(month.year, month.month + delta);

    return Container(
      height: 44,
      decoration: BoxDecoration(
        color: _onNavyTile,
        borderRadius: BorderRadius.circular(22),
      ),
      child: Row(
        children: [
          IconButton(
            tooltip: 'Previous month',
            color: Colors.white,
            icon: const Icon(Icons.chevron_left_rounded),
            onPressed: () => go(-1),
          ),
          Expanded(
            child: Semantics(
              button: true,
              label: 'Choose month, $label',
              excludeSemantics: true,
              child: InkWell(
                borderRadius: BorderRadius.circular(22),
                onTap: () => _showMonthPicker(context, ref, month),
                child: SizedBox(
                  height: 44,
                  child: Row(
                    mainAxisAlignment: MainAxisAlignment.center,
                    children: [
                      Text(
                        label,
                        style: const TextStyle(
                          color: Colors.white,
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                      const SizedBox(width: 4),
                      const Icon(
                        Icons.expand_more_rounded,
                        color: Colors.white,
                        size: 18,
                      ),
                    ],
                  ),
                ),
              ),
            ),
          ),
          IconButton(
            tooltip: 'Next month',
            color: Colors.white,
            disabledColor: const Color(0x59FFFFFF),
            icon: const Icon(Icons.chevron_right_rounded),
            onPressed: isCurrent ? null : () => go(1),
          ),
        ],
      ),
    );
  }
}

Future<void> _showMonthPicker(
  BuildContext context,
  WidgetRef ref,
  DateTime selected,
) async {
  final now = monthStart(DateTime.now());
  final months = [
    for (var i = 0; i < 24; i++) DateTime(now.year, now.month - i),
  ];
  final picked = await showModalBottomSheet<DateTime>(
    context: context,
    showDragHandle: true,
    builder: (ctx) => SafeArea(
      child: ListView(
        shrinkWrap: true,
        children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(24, 0, 24, 8),
            child: Text(
              'Choose a month',
              style: Theme.of(
                ctx,
              ).textTheme.titleMedium?.copyWith(fontWeight: FontWeight.w700),
            ),
          ),
          for (final m in months)
            ListTile(
              title: Text(DateFormat.yMMMM().format(m)),
              trailing: m == selected ? const Icon(Icons.check_rounded) : null,
              selected: m == selected,
              onTap: () => Navigator.of(ctx).pop(m),
            ),
        ],
      ),
    ),
  );
  if (picked != null) {
    ref.read(reportMonthProvider.notifier).state = picked;
  }
}

class _Headline extends ConsumerWidget {
  const _Headline({required this.summary});

  final ReportSummary summary;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = summary;
    final prevMonth = DateTime(s.month.year, s.month.month - 1);
    final String label;
    if (!s.isCurrentMonth) {
      label = 'Spent in ${DateFormat.MMMM().format(s.month)}';
    } else if (s.daysCounted == 1) {
      label = 'Spent so far · today';
    } else {
      label =
          'Spent so far · 1 to ${s.daysCounted} ${DateFormat.MMM().format(s.month)}';
    }

    final prev = s.previousExpenseSameDays;
    Widget? compare;
    if (prev != null && prev > 0) {
      final diff = s.expense - prev;
      final less = diff < 0;
      final against = s.isCurrentMonth
          ? 'by ${s.daysCounted} ${DateFormat.MMM().format(prevMonth)}'
          : DateFormat.MMMM().format(prevMonth);
      compare = Wrap(
        spacing: 6,
        runSpacing: 4,
        crossAxisAlignment: WrapCrossAlignment.center,
        children: [
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
            decoration: BoxDecoration(
              color: less ? const Color(0x295AD84F) : const Color(0x33EF4444),
              borderRadius: BorderRadius.circular(12),
            ),
            child: Text(
              '${less ? '↓' : '↑'} ${_moneyWhole(ref, diff.abs())}',
              style: TextStyle(
                color: less ? const Color(0xFF7BE472) : const Color(0xFFFCA5A5),
                fontWeight: FontWeight.w600,
                fontSize: 14,
              ),
            ),
          ),
          Text(
            '${less ? 'less' : 'more'} than $against',
            style: const TextStyle(color: Color(0xD9FFFFFF), fontSize: 14),
          ),
        ],
      );
    }

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(label, style: const TextStyle(color: _onNavyMuted, fontSize: 14)),
        const SizedBox(height: 4),
        FittedBox(
          fit: BoxFit.scaleDown,
          alignment: Alignment.centerLeft,
          child: Text(
            _moneyWhole(ref, s.expense),
            style: const TextStyle(
              color: Colors.white,
              fontSize: 40,
              fontWeight: FontWeight.w700,
              letterSpacing: -1,
              height: 1.05,
            ),
          ),
        ),
        if (compare != null) ...[const SizedBox(height: 8), compare],
      ],
    );
  }
}

class _EmptyHeadline extends ConsumerWidget {
  const _EmptyHeadline({required this.summary});

  final ReportSummary summary;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final monthName = DateFormat.MMMM().format(summary.month);
    final title = summary.isCurrentMonth
        ? 'No spending in $monthName yet'
        : 'No spending in $monthName';
    final body = summary.income > 0
        ? '${_moneyWhole(ref, summary.income)} came in this month. Add your expenses and this page fills in by itself.'
        : 'Add a few expenses and this page fills in by itself. Patterns start to show after a few entries.';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          title,
          style: const TextStyle(
            color: Colors.white,
            fontSize: 24,
            fontWeight: FontWeight.w700,
            height: 1.2,
          ),
        ),
        const SizedBox(height: 6),
        Text(
          body,
          style: const TextStyle(
            color: Color(0xD9FFFFFF),
            fontSize: 14,
            height: 1.45,
          ),
        ),
      ],
    );
  }
}

class _StatTile extends StatelessWidget {
  const _StatTile({required this.label, required this.value, this.semantics});

  final String label;
  final String value;
  final String? semantics;

  @override
  Widget build(BuildContext context) {
    return Semantics(
      label: semantics,
      child: Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(
          color: _onNavyTile,
          borderRadius: BorderRadius.circular(14),
        ),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(
              label,
              style: const TextStyle(color: _onNavyMuted, fontSize: 12),
            ),
            const SizedBox(height: 2),
            FittedBox(
              fit: BoxFit.scaleDown,
              alignment: Alignment.centerLeft,
              child: Text(
                value,
                style: const TextStyle(
                  color: Colors.white,
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Where it went: donut + top categories with change against last month
// ---------------------------------------------------------------------------

class _WhereItWentCard extends ConsumerWidget {
  const _WhereItWentCard({required this.summary});

  final ReportSummary summary;

  static const _shown = 5;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final cats = summary.categories;
    final top = cats.length <= _shown + 1 ? cats : cats.take(_shown).toList();
    final rest = cats.length <= _shown + 1
        ? <CategoryShare>[]
        : cats.skip(_shown).toList();
    final restAmount = rest.fold(0.0, (a, c) => a + c.amount);
    final maxShare = cats.isEmpty ? 1.0 : cats.first.share;
    final prevMonth = DateTime(summary.month.year, summary.month.month - 1);
    final compareNote = summary.previousMonthHasData
        ? (summary.isCurrentMonth
              ? 'Arrows compare with 1 to ${summary.daysCounted} ${DateFormat.MMM().format(prevMonth)}.'
              : 'Arrows compare with ${DateFormat.MMMM().format(prevMonth)}.')
        : null;

    return _SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _CardHeader(
            title: 'Where it went',
            linkLabel: 'All categories',
            linkSemantics: 'See all categories',
            onLink: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => CategoryReportScreen(
                  transactions: _monthExpenses(ref, summary),
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          Row(
            children: [
              _Donut(summary: summary),
              const SizedBox(width: 16),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final c in cats.take(3))
                      Padding(
                        padding: const EdgeInsets.only(bottom: 8),
                        child: Row(
                          children: [
                            Container(
                              width: 10,
                              height: 10,
                              decoration: BoxDecoration(
                                color: c.category.color,
                                borderRadius: BorderRadius.circular(3),
                              ),
                            ),
                            const SizedBox(width: 8),
                            Expanded(
                              child: Text(
                                c.category.name,
                                maxLines: 1,
                                overflow: TextOverflow.ellipsis,
                                style: const TextStyle(fontSize: 13),
                              ),
                            ),
                            Text(
                              _percent(c.share),
                              style: TextStyle(
                                fontSize: 13,
                                color: _muted(context),
                              ),
                            ),
                          ],
                        ),
                      ),
                    if (compareNote != null)
                      Text(
                        compareNote,
                        style: TextStyle(fontSize: 12, color: _muted(context)),
                      ),
                  ],
                ),
              ),
            ],
          ),
          const SizedBox(height: 12),
          const Divider(height: 1),
          const SizedBox(height: 6),
          for (final c in top)
            _CategoryRow(
              name: c.category.name,
              icon: c.category.icon,
              color: c.category.color,
              amount: c.amount,
              share: c.share,
              barFraction: maxShare > 0 ? c.share / maxShare : 0,
              change: c.change,
              isNew: summary.previousMonthHasData && c.previousAmount == 0,
            ),
          if (rest.isNotEmpty)
            _CategoryRow(
              name: '${rest.length} others',
              icon: Icons.more_horiz_rounded,
              color: const Color(0xFF94A3B8),
              amount: restAmount,
              share: summary.expense > 0 ? restAmount / summary.expense : 0,
              barFraction: maxShare > 0 && summary.expense > 0
                  ? (restAmount / summary.expense) / maxShare
                  : 0,
              change: null,
              isNew: false,
            ),
        ],
      ),
    );
  }
}

/// The month's expense transactions without transfer legs, for the detailed
/// category and account reports (which take a list).
List<domain.Transaction> _monthExpenses(WidgetRef ref, ReportSummary s) {
  final all =
      ref.read(reportMonthTransactionsProvider(s.month)).valueOrNull ?? [];
  return all
      .where(
        (t) => t.type == domain.TransactionType.expense && !isTransferLeg(t),
      )
      .toList();
}

class _Donut extends StatelessWidget {
  const _Donut({required this.summary});

  final ReportSummary summary;

  @override
  Widget build(BuildContext context) {
    final cats = summary.categories;
    final description = cats
        .take(5)
        .map((c) => '${c.category.name} ${_percent(c.share)}')
        .join(', ');
    final compact = NumberFormat.compact().format(summary.expense);
    return Semantics(
      label: 'Spending by category: $description',
      excludeSemantics: true,
      child: SizedBox.square(
        dimension: 120,
        child: Stack(
          alignment: Alignment.center,
          children: [
            PieChart(
              PieChartData(
                startDegreeOffset: -90,
                sectionsSpace: 2,
                centerSpaceRadius: 38,
                pieTouchData: PieTouchData(enabled: false),
                sections: [
                  for (final c in cats)
                    PieChartSectionData(
                      value: c.amount,
                      color: c.category.color,
                      radius: 16,
                      showTitle: false,
                    ),
                ],
              ),
            ),
            SizedBox(
              width: 72,
              child: FittedBox(
                fit: BoxFit.scaleDown,
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text(
                      compact,
                      style: const TextStyle(
                        fontSize: 16,
                        fontWeight: FontWeight.w700,
                      ),
                    ),
                    Text(
                      cats.length == 1 ? '1 category' : '${cats.length} cats',
                      style: TextStyle(fontSize: 11, color: _muted(context)),
                    ),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _CategoryRow extends ConsumerWidget {
  const _CategoryRow({
    required this.name,
    required this.icon,
    required this.color,
    required this.amount,
    required this.share,
    required this.barFraction,
    required this.change,
    required this.isNew,
  });

  final String name;
  final IconData icon;
  final Color color;
  final double amount;
  final double share;
  final double barFraction;
  final double? change;
  final bool isNew;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final muted = _muted(context);
    Widget changeText;
    String changeSemantics = '';
    if (isNew) {
      changeText = Text('new', style: TextStyle(fontSize: 12, color: muted));
      changeSemantics = ', new this month';
    } else if (change == null) {
      changeText = const SizedBox.shrink();
    } else if (change!.abs() < 0.005) {
      changeText = Text('same', style: TextStyle(fontSize: 12, color: muted));
      changeSemantics = ', same as last month';
    } else {
      final up = change! > 0;
      final pct = _percent(change!.abs());
      changeText = Text(
        '${up ? '↑' : '↓'} $pct',
        style: TextStyle(
          fontSize: 12,
          fontWeight: FontWeight.w600,
          color: up ? _expenseText : _incomeText,
        ),
      );
      changeSemantics = ', ${up ? 'up' : 'down'} $pct on last month';
    }

    return Semantics(
      label:
          '$name, ${_money(ref, amount)}, ${_percent(share)} of spending$changeSemantics',
      excludeSemantics: true,
      child: Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(
          children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(
                color: color.withValues(alpha: 0.16),
                borderRadius: BorderRadius.circular(14),
              ),
              child: Icon(icon, size: 20, color: _deep(color)),
            ),
            const SizedBox(width: 12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Row(
                    children: [
                      Expanded(
                        child: Text(
                          name,
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          style: const TextStyle(
                            fontSize: 15,
                            fontWeight: FontWeight.w600,
                          ),
                        ),
                      ),
                      const SizedBox(width: 8),
                      Text(
                        _moneyWhole(ref, amount),
                        style: const TextStyle(
                          fontSize: 15,
                          fontWeight: FontWeight.w600,
                        ),
                      ),
                    ],
                  ),
                  const SizedBox(height: 6),
                  Row(
                    children: [
                      Expanded(
                        child: ClipRRect(
                          borderRadius: BorderRadius.circular(3),
                          child: LinearProgressIndicator(
                            value: barFraction.clamp(0.0, 1.0),
                            minHeight: 6,
                            color: color,
                            backgroundColor:
                                Theme.of(context).brightness == Brightness.light
                                ? const Color(0xFFF1F5F9)
                                : Colors.white10,
                          ),
                        ),
                      ),
                      SizedBox(
                        width: 88,
                        child: Row(
                          mainAxisAlignment: MainAxisAlignment.end,
                          children: [
                            Text(
                              _percent(share),
                              style: TextStyle(fontSize: 12, color: muted),
                            ),
                            const SizedBox(width: 6),
                            changeText,
                          ],
                        ),
                      ),
                    ],
                  ),
                ],
              ),
            ),
          ],
        ),
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Worth knowing: up to three plain-language findings
// ---------------------------------------------------------------------------

class _InsightsCard extends ConsumerWidget {
  const _InsightsCard({required this.summary});

  final ReportSummary summary;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final prevMonth = DateTime(summary.month.year, summary.month.month - 1);
    final prevName = DateFormat.MMMM().format(prevMonth);
    final sameDays = summary.isCurrentMonth
        ? 'Compared with the same days in $prevName.'
        : 'Compared with $prevName.';

    final rows = <Widget>[];
    for (final i in summary.insights.take(3)) {
      switch (i.kind) {
        case InsightKind.categoryUp:
          rows.add(
            _InsightRow(
              icon: i.category!.icon,
              color: i.category!.color,
              title: '${i.category!.name} is up ${_moneyWhole(ref, i.amount)}',
              body: i.topPayee == null
                  ? sameDays
                  : '$sameDays ${i.topPayee} is most of it.',
            ),
          );
        case InsightKind.categoryDown:
          rows.add(
            _InsightRow(
              icon: i.category!.icon,
              color: i.category!.color,
              title:
                  '${i.category!.name} is down ${_moneyWhole(ref, i.amount)}',
              body: sameDays,
            ),
          );
        case InsightKind.biggestExpense:
          final tx = i.transaction!;
          final share = summary.expense > 0 ? tx.amount / summary.expense : 0;
          rows.add(
            _InsightRow(
              icon: tx.category.icon,
              color: tx.category.color,
              title:
                  'Biggest expense: ${tx.category.name}, ${_moneyWhole(ref, tx.amount)}',
              body:
                  'On ${DateFormat('EEE d MMM').format(tx.date)}, from ${tx.account.name}. '
                  'That is ${_percent(share.toDouble())} of the month.',
            ),
          );
        case InsightKind.noSpendDays:
          final n = i.count;
          final prev = i.previousCount;
          final by = summary.isCurrentMonth ? 'by this day in ' : 'in ';
          final String body;
          if (prev == null) {
            body = 'Days in the month so far with nothing spent.';
          } else if (prev == n) {
            body = 'The same as $by$prevName.';
          } else {
            body = '${n > prev ? 'Up' : 'Down'} from $prev $by$prevName.';
          }
          rows.add(
            _InsightRow(
              icon: Icons.event_available_rounded,
              color: _incomeText,
              title: n == 1
                  ? '1 day with no spending'
                  : '$n days with no spending',
              body: body,
            ),
          );
      }
    }

    return _SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const _CardHeader(title: 'Worth knowing'),
          for (final r in rows) ...[const SizedBox(height: 14), r],
        ],
      ),
    );
  }
}

class _InsightRow extends StatelessWidget {
  const _InsightRow({
    required this.icon,
    required this.color,
    required this.title,
    required this.body,
  });

  final IconData icon;
  final Color color;
  final String title;
  final String body;

  @override
  Widget build(BuildContext context) {
    return Row(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Container(
          width: 36,
          height: 36,
          decoration: BoxDecoration(
            color: color.withValues(alpha: 0.16),
            borderRadius: BorderRadius.circular(12),
          ),
          child: Icon(icon, size: 18, color: _deep(color)),
        ),
        const SizedBox(width: 12),
        Expanded(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              Text(
                title,
                style: const TextStyle(
                  fontSize: 15,
                  fontWeight: FontWeight.w600,
                ),
              ),
              const SizedBox(height: 2),
              Text(
                body,
                style: TextStyle(fontSize: 13, color: _muted(context)),
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Month by month: six bars and the average of the earlier months
// ---------------------------------------------------------------------------

class _TrendCard extends ConsumerWidget {
  const _TrendCard();

  static const _barArea = 128.0;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final trendAsync = ref.watch(reportTrendProvider);
    final theme = Theme.of(context);
    final ink = theme.brightness == Brightness.dark
        ? Colors.white
        : VittixColors.primaryNavy;

    return _SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _CardHeader(
            title: 'Month by month',
            linkLabel: 'Trend',
            linkSemantics: 'Open spending trend',
            onLink: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const TrendReportScreen(),
              ),
            ),
          ),
          const SizedBox(height: 12),
          trendAsync.when(
            loading: () => const SizedBox(
              height: 172,
              child: Center(child: CircularProgressIndicator()),
            ),
            error: (_, _) => Text(
              'Monthly totals are unavailable right now.',
              style: TextStyle(color: _muted(context)),
            ),
            data: (t) {
              final months = t.months;
              final avg = t.average;
              final top = [
                ...months.map((m) => m.amount),
                avg ?? 0,
              ].fold(0.0, (a, b) => a > b ? a : b);
              final scale = top > 0 ? _barArea / (top * 1.1) : 0.0;
              final compact = NumberFormat.compact();
              final selected = months.last;
              final earlierCount = months
                  .take(5)
                  .where((m) => m.amount > 0)
                  .length;

              String caption;
              if (avg == null) {
                caption =
                    'Earlier months show here once they have entries. The dark bar is this month.';
              } else {
                final name = DateFormat.MMMM().format(selected.month);
                final soFar = selected.month == monthStart(DateTime.now())
                    ? ' so far'
                    : '';
                final side = selected.amount <= avg ? 'under' : 'over';
                caption =
                    '$name$soFar is $side your $earlierCount-month average of ${_moneyWhole(ref, avg)}. The dark bar is $name.';
              }

              return Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Semantics(
                    label: months
                        .map(
                          (m) =>
                              '${DateFormat.MMMM().format(m.month)} ${_moneyWhole(ref, m.amount)}',
                        )
                        .join(', '),
                    excludeSemantics: true,
                    child: SizedBox(
                      height: 172,
                      child: Stack(
                        children: [
                          Row(
                            crossAxisAlignment: CrossAxisAlignment.end,
                            children: [
                              for (final m in months)
                                Expanded(
                                  child: _Bar(
                                    label: DateFormat.MMM().format(m.month),
                                    value: m.amount > 0
                                        ? compact.format(m.amount)
                                        : '',
                                    height: m.amount * scale,
                                    current: identical(m, selected),
                                    ink: ink,
                                  ),
                                ),
                            ],
                          ),
                          if (avg != null)
                            Positioned(
                              left: 0,
                              right: 0,
                              // 20 = month label + gap under the bars
                              bottom: 20 + avg * scale,
                              child: const _DashedLine(
                                color: Color(0xFFF59E0B),
                              ),
                            ),
                        ],
                      ),
                    ),
                  ),
                  const SizedBox(height: 12),
                  Text(
                    caption,
                    style: TextStyle(fontSize: 13, color: _muted(context)),
                  ),
                ],
              );
            },
          ),
        ],
      ),
    );
  }
}

class _Bar extends StatelessWidget {
  const _Bar({
    required this.label,
    required this.value,
    required this.height,
    required this.current,
    required this.ink,
  });

  final String label;
  final String value;
  final double height;
  final bool current;
  final Color ink;

  @override
  Widget build(BuildContext context) {
    final muted = _muted(context);
    final weight = current ? FontWeight.w700 : FontWeight.w500;
    final barColor = current
        ? ink
        : (Theme.of(context).brightness == Brightness.light
              ? const Color(0xFFCBD5E1)
              : Colors.white24);
    return Column(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        Text(
          value,
          style: TextStyle(
            fontSize: 11,
            fontWeight: weight,
            color: current ? ink : muted,
          ),
        ),
        const SizedBox(height: 4),
        Container(
          width: 28,
          height: height.clamp(2.0, double.infinity),
          decoration: BoxDecoration(
            color: barColor,
            borderRadius: const BorderRadius.vertical(
              top: Radius.circular(8),
              bottom: Radius.circular(4),
            ),
          ),
        ),
        const SizedBox(height: 4),
        SizedBox(
          height: 16,
          child: Text(
            label,
            style: TextStyle(
              fontSize: 12,
              fontWeight: weight,
              color: current ? ink : muted,
            ),
          ),
        ),
      ],
    );
  }
}

class _DashedLine extends StatelessWidget {
  const _DashedLine({required this.color});

  final Color color;

  @override
  Widget build(BuildContext context) {
    return SizedBox(
      height: 2,
      child: CustomPaint(painter: _DashPainter(color)),
    );
  }
}

class _DashPainter extends CustomPainter {
  _DashPainter(this.color);

  final Color color;

  @override
  void paint(Canvas canvas, Size size) {
    final paint = Paint()
      ..color = color
      ..strokeWidth = 2;
    const dash = 6.0;
    const gap = 4.0;
    var x = 0.0;
    while (x < size.width) {
      canvas.drawLine(Offset(x, 1), Offset(x + dash, 1), paint);
      x += dash + gap;
    }
  }

  @override
  bool shouldRepaint(_DashPainter old) => old.color != color;
}

// ---------------------------------------------------------------------------
// Day by day: a small calendar heatmap of the month
// ---------------------------------------------------------------------------

class _DayByDayCard extends ConsumerWidget {
  const _DayByDayCard({required this.summary});

  final ReportSummary summary;

  static const _light = [
    Color(0xFFF1F5F9),
    Color(0xFFDBEAFE),
    Color(0xFF93C5FD),
    Color(0xFF3B82F6),
    Color(0xFF1E3A8A),
  ];

  int _level(double amount, double max) {
    if (amount <= 0 || max <= 0) return 0;
    return 1 + ((amount / max) * 3.999).floor();
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final month = summary.month;
    final total = daysInMonth(month);
    final leading = DateTime(month.year, month.month, 1).weekday - 1;
    final max = summary.busiestDayAmount;
    final today = DateTime.now();
    final muted = _muted(context);
    final dark = Theme.of(context).brightness == Brightness.dark;
    final empty = dark ? Colors.white10 : _light[0];

    final cells = <Widget>[
      for (var i = 0; i < leading; i++) const SizedBox.shrink(),
      for (var d = 1; d <= total; d++)
        () {
          final future = summary.isCurrentMonth && d > today.day;
          final isToday = summary.isCurrentMonth && d == today.day;
          final amount = summary.daily[d] ?? 0;
          final level = future ? 0 : _level(amount, max);
          final bg = future
              ? Colors.transparent
              : (level == 0 ? empty : _light[level]);
          final fg = level >= 3
              ? Colors.white
              : (future
                    ? muted
                    : (dark && level == 0
                          ? Colors.white
                          : const Color(0xFF1E293B)));
          return Container(
            alignment: Alignment.center,
            decoration: BoxDecoration(
              color: bg,
              borderRadius: BorderRadius.circular(8),
              border: future
                  ? Border.all(
                      color: dark ? Colors.white24 : VittixColors.border,
                    )
                  : isToday
                  ? Border.all(
                      color: dark ? Colors.white : VittixColors.primaryNavy,
                      width: 2,
                    )
                  : null,
            ),
            child: Text(
              '$d',
              style: TextStyle(
                fontSize: 11,
                fontWeight: future ? FontWeight.w400 : FontWeight.w600,
                color: fg,
              ),
            ),
          );
        }(),
    ];
    while (cells.length % 7 != 0) {
      cells.add(const SizedBox.shrink());
    }

    final busiest = summary.busiestDay;
    const weekdays = ['M', 'T', 'W', 'T', 'F', 'S', 'S'];

    return _SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _CardHeader(
            title: 'Day by day',
            linkLabel: 'Heatmap',
            linkSemantics: 'Open spending heatmap',
            onLink: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => const SpendingHeatmapScreen(),
              ),
            ),
          ),
          const SizedBox(height: 12),
          ExcludeSemantics(
            child: Column(
              children: [
                Row(
                  children: [
                    for (final w in weekdays)
                      Expanded(
                        child: Center(
                          child: Text(
                            w,
                            style: TextStyle(fontSize: 11, color: muted),
                          ),
                        ),
                      ),
                  ],
                ),
                const SizedBox(height: 6),
                GridView.count(
                  crossAxisCount: 7,
                  shrinkWrap: true,
                  physics: const NeverScrollableScrollPhysics(),
                  padding: EdgeInsets.zero,
                  mainAxisSpacing: 6,
                  crossAxisSpacing: 6,
                  children: cells,
                ),
              ],
            ),
          ),
          const SizedBox(height: 12),
          Wrap(
            alignment: WrapAlignment.spaceBetween,
            crossAxisAlignment: WrapCrossAlignment.center,
            spacing: 8,
            runSpacing: 8,
            children: [
              if (busiest != null)
                Text.rich(
                  TextSpan(
                    text: 'Busiest: ',
                    children: [
                      TextSpan(
                        text:
                            '${DateFormat('EEE d MMM').format(DateTime(month.year, month.month, busiest))}, ${_moneyWhole(ref, max)}',
                        style: TextStyle(
                          fontWeight: FontWeight.w700,
                          color: Theme.of(context).colorScheme.onSurface,
                        ),
                      ),
                    ],
                  ),
                  style: TextStyle(fontSize: 13, color: muted),
                ),
              ExcludeSemantics(
                child: Row(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Text('Less', style: TextStyle(fontSize: 11, color: muted)),
                    const SizedBox(width: 4),
                    for (var l = 0; l < 5; l++)
                      Container(
                        width: 12,
                        height: 12,
                        margin: const EdgeInsets.symmetric(horizontal: 1),
                        decoration: BoxDecoration(
                          color: l == 0 ? empty : _light[l],
                          borderRadius: BorderRadius.circular(3),
                        ),
                      ),
                    const SizedBox(width: 4),
                    Text('More', style: TextStyle(fontSize: 11, color: muted)),
                  ],
                ),
              ),
            ],
          ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// By account: one stacked bar and a row per account
// ---------------------------------------------------------------------------

class _AccountsCard extends ConsumerWidget {
  const _AccountsCard({required this.summary});

  final ReportSummary summary;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final accounts = summary.accounts;
    final muted = _muted(context);

    return _SectionCard(
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          _CardHeader(
            title: 'By account',
            linkLabel: 'Details',
            linkSemantics: 'Open account report',
            onLink: () => Navigator.of(context).push(
              MaterialPageRoute<void>(
                builder: (_) => AccountReportScreen(
                  transactions: _monthExpenses(ref, summary),
                ),
              ),
            ),
          ),
          const SizedBox(height: 12),
          ExcludeSemantics(
            child: LayoutBuilder(
              builder: (context, box) {
                final gaps = 2.0 * (accounts.length - 1);
                final usable = math.max(0.0, box.maxWidth - gaps);
                return Row(
                  children: [
                    for (var i = 0; i < accounts.length; i++) ...[
                      if (i > 0) const SizedBox(width: 2),
                      Container(
                        width: math.max(4.0, usable * accounts[i].share),
                        height: 12,
                        decoration: BoxDecoration(
                          color: accounts[i].account.color,
                          borderRadius: BorderRadius.circular(6),
                        ),
                      ),
                    ],
                  ],
                );
              },
            ),
          ),
          const SizedBox(height: 12),
          for (final a in accounts)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 5),
              child: Row(
                children: [
                  Container(
                    width: 10,
                    height: 10,
                    decoration: BoxDecoration(
                      color: a.account.color,
                      borderRadius: BorderRadius.circular(3),
                    ),
                  ),
                  const SizedBox(width: 10),
                  Expanded(
                    child: Text(
                      a.account.name,
                      maxLines: 1,
                      overflow: TextOverflow.ellipsis,
                      style: const TextStyle(fontSize: 15),
                    ),
                  ),
                  Text(
                    _percent(a.share),
                    style: TextStyle(fontSize: 13, color: muted),
                  ),
                  SizedBox(
                    width: 96,
                    child: Text(
                      _moneyWhole(ref, a.amount),
                      textAlign: TextAlign.right,
                      style: const TextStyle(
                        fontSize: 15,
                        fontWeight: FontWeight.w600,
                      ),
                    ),
                  ),
                ],
              ),
            ),
        ],
      ),
    );
  }
}

// ---------------------------------------------------------------------------
// Empty state: first entries, and what the page will show
// ---------------------------------------------------------------------------

class _EmptyState extends ConsumerWidget {
  const _EmptyState({required this.summary});

  final ReportSummary summary;

  void _add(BuildContext context, domain.TransactionType type) {
    Navigator.of(context).push(
      MaterialPageRoute<void>(
        builder: (_) => AddTransactionScreen(initialType: type),
      ),
    );
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final muted = _muted(context);
    final prevMonth = DateTime(summary.month.year, summary.month.month - 1);
    final navy = Theme.of(context).brightness == Brightness.dark
        ? Theme.of(context).colorScheme.primary
        : VittixColors.primaryNavy;

    return Column(
      children: [
        if (summary.isCurrentMonth)
          _SectionCard(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                const _CardHeader(title: 'Start with today'),
                const SizedBox(height: 8),
                Text(
                  'Anything you paid for counts: a coffee, a recharge, a bill.',
                  style: TextStyle(fontSize: 14, color: muted, height: 1.45),
                ),
                const SizedBox(height: 14),
                Row(
                  children: [
                    Expanded(
                      child: FilledButton.icon(
                        style: FilledButton.styleFrom(
                          backgroundColor: navy,
                          foregroundColor: Colors.white,
                          minimumSize: const Size(0, 48),
                          shape: const StadiumBorder(),
                        ),
                        onPressed: () =>
                            _add(context, domain.TransactionType.expense),
                        icon: const Icon(Icons.remove_rounded),
                        label: const Text('Add expense'),
                      ),
                    ),
                    const SizedBox(width: 10),
                    Expanded(
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(
                          foregroundColor: navy,
                          minimumSize: const Size(0, 48),
                          shape: const StadiumBorder(),
                        ),
                        onPressed: () =>
                            _add(context, domain.TransactionType.income),
                        icon: const Icon(Icons.add_rounded),
                        label: const Text('Add income'),
                      ),
                    ),
                  ],
                ),
              ],
            ),
          ),
        if (summary.previousMonthHasData)
          Padding(
            padding: const EdgeInsets.only(bottom: 16),
            child: TextButton.icon(
              onPressed: () =>
                  ref.read(reportMonthProvider.notifier).state = prevMonth,
              icon: const Icon(Icons.chevron_left_rounded),
              label: Text('See ${DateFormat.MMMM().format(prevMonth)}'),
            ),
          ),
        const _SectionCard(
          child: Column(
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              _CardHeader(title: "What you'll see here"),
              SizedBox(height: 14),
              _InsightRow(
                icon: Icons.pie_chart_outline_rounded,
                color: Color(0xFFF97316),
                title: 'Where it went',
                body: 'Your top categories, and which grew since last month.',
              ),
              SizedBox(height: 14),
              _InsightRow(
                icon: Icons.lightbulb_outline_rounded,
                color: _incomeText,
                title: 'Worth knowing',
                body:
                    'Plain notes like your biggest expense and no-spend days.',
              ),
              SizedBox(height: 14),
              _InsightRow(
                icon: Icons.bar_chart_rounded,
                color: Color(0xFF1D4ED8),
                title: 'Month by month',
                body: 'Each month against your own average.',
              ),
              SizedBox(height: 14),
              _InsightRow(
                icon: Icons.calendar_month_rounded,
                color: Color(0xFFBE185D),
                title: 'Day by day',
                body: 'A calendar that shows your busy days at a glance.',
              ),
            ],
          ),
        ),
      ],
    );
  }
}

// ---------------------------------------------------------------------------
// Shared pieces
// ---------------------------------------------------------------------------

class _CardHeader extends StatelessWidget {
  const _CardHeader({
    required this.title,
    this.linkLabel,
    this.linkSemantics,
    this.onLink,
  });

  final String title;
  final String? linkLabel;
  final String? linkSemantics;
  final VoidCallback? onLink;

  @override
  Widget build(BuildContext context) {
    return Row(
      children: [
        Expanded(
          child: Semantics(
            header: true,
            child: Text(
              title,
              style: Theme.of(context).textTheme.titleLarge?.copyWith(
                fontWeight: FontWeight.w700,
                fontSize: 18,
              ),
            ),
          ),
        ),
        if (linkLabel != null && onLink != null)
          Semantics(
            button: true,
            label: linkSemantics ?? linkLabel,
            excludeSemantics: true,
            child: TextButton(
              onPressed: onLink,
              style: TextButton.styleFrom(
                minimumSize: const Size(44, 44),
                padding: const EdgeInsets.symmetric(horizontal: 8),
              ),
              child: Row(
                mainAxisSize: MainAxisSize.min,
                children: [
                  Text(linkLabel!),
                  const Icon(Icons.chevron_right_rounded, size: 18),
                ],
              ),
            ),
          ),
      ],
    );
  }
}

class _SectionCard extends StatelessWidget {
  const _SectionCard({required this.child});

  final Widget child;

  @override
  Widget build(BuildContext context) {
    return Padding(
      padding: const EdgeInsets.fromLTRB(16, 0, 16, 16),
      child: Card(
        elevation: 0,
        margin: EdgeInsets.zero,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(22)),
        child: Padding(padding: const EdgeInsets.all(18), child: child),
      ),
    );
  }
}
