// Pure Dart numbers behind the redesigned Reports screen.
//
// Everything here works on the domain Transaction list for one month (and the
// month before, for comparisons), so it can be unit tested without the
// database. See test/report_summary_test.dart.

import 'dart:math' as math;

import 'package:collection/collection.dart';
import 'package:vittix_wallet/domain/entities/transaction.dart' as domain;
import 'package:vittix_wallet/features/accounts/domain/account.dart';
import 'package:vittix_wallet/features/categories/domain/category.dart';

/// Transfers are stored as one expense and one income leg. The domain model
/// does not carry transferGroupId, so they are recognised the same way
/// TransactionListItem does: by the "[Transfer]" note prefix written by
/// TransferFormScreen.
bool isTransferLeg(domain.Transaction tx) =>
    tx.note != null && tx.note!.startsWith('[Transfer]');

/// First day of [d]'s month.
DateTime monthStart(DateTime d) => DateTime(d.year, d.month);

int daysInMonth(DateTime month) => DateTime(month.year, month.month + 1, 0).day;

class CategoryShare {
  const CategoryShare({
    required this.category,
    required this.amount,
    required this.share,
    required this.previousAmount,
  });

  final Category category;
  final double amount;

  /// 0..1 of the month's spending.
  final double share;

  /// Spent in the same days of the previous month (0 when none).
  final double previousAmount;

  /// Change against the previous month's same days, as a fraction
  /// (0.34 = 34% more). Null when there is nothing to compare with.
  double? get change =>
      previousAmount > 0 ? (amount - previousAmount) / previousAmount : null;
}

class AccountShare {
  const AccountShare({
    required this.account,
    required this.amount,
    required this.share,
  });

  final Account account;
  final double amount;
  final double share;
}

enum InsightKind { categoryUp, categoryDown, biggestExpense, noSpendDays }

/// One plain-language line in "Worth knowing". The screen turns these into
/// text so currency formatting and wording stay in one place.
class ReportInsight {
  const ReportInsight({
    required this.kind,
    this.category,
    this.amount = 0,
    this.transaction,
    this.count = 0,
    this.previousCount,
    this.topPayee,
  });

  final InsightKind kind;
  final Category? category;
  final double amount;
  final domain.Transaction? transaction;
  final int count;
  final int? previousCount;
  final String? topPayee;
}

class ReportSummary {
  ReportSummary._({
    required this.month,
    required this.isCurrentMonth,
    required this.daysCounted,
    required this.income,
    required this.expense,
    required this.previousExpenseSameDays,
    required this.previousMonthHasData,
    required this.categories,
    required this.accounts,
    required this.daily,
    required this.biggestExpense,
    required this.noSpendDays,
    required this.previousNoSpendDays,
    required this.insights,
  });

  /// First day of the month shown.
  final DateTime month;
  final bool isCurrentMonth;

  /// Days of [month] that are over or under way: today's day number for the
  /// current month, the whole month otherwise. Comparisons use the same
  /// number of days from the previous month.
  final int daysCounted;

  final double income;
  final double expense;

  /// Spending on days 1..[daysCounted] of the previous month. Null when the
  /// previous month has no entries at all, so "₹0 last month" never shows
  /// for a brand-new wallet.
  final double? previousExpenseSameDays;
  final bool previousMonthHasData;

  final List<CategoryShare> categories;
  final List<AccountShare> accounts;

  /// Day of month → spending that day.
  final Map<int, double> daily;
  final domain.Transaction? biggestExpense;
  final int noSpendDays;
  final int? previousNoSpendDays;
  final List<ReportInsight> insights;

  bool get hasSpending => expense > 0;

  /// Share of income not spent, 0..1 (negative when spending is over income).
  /// Null with no income.
  double? get keptRate => income > 0 ? (income - expense) / income : null;

  double get perDay => daysCounted > 0 ? expense / daysCounted : 0;

  double get busiestDayAmount =>
      daily.values.fold(0.0, (a, b) => a > b ? a : b);

  int? get busiestDay {
    if (daily.isEmpty) return null;
    return daily.entries.reduce((a, b) => b.value > a.value ? b : a).key;
  }

  /// [current] are the month's transactions, [previous] the month before's.
  /// Transfer legs are removed here.
  factory ReportSummary.compute({
    required DateTime month,
    required List<domain.Transaction> current,
    required List<domain.Transaction> previous,
    DateTime? now,
  }) {
    final today = now ?? DateTime.now();
    final start = monthStart(month);
    final isCurrent = start == monthStart(today);
    final daysCounted = isCurrent ? today.day : daysInMonth(start);
    final prevStart = DateTime(start.year, start.month - 1);
    final prevDays = math.min(daysCounted, daysInMonth(prevStart));

    final cur = current.where((t) => !isTransferLeg(t)).toList();
    final prev = previous.where((t) => !isTransferLeg(t)).toList();

    bool isExpense(domain.Transaction t) =>
        t.type == domain.TransactionType.expense;

    final expenses = cur.where(isExpense).toList();
    final prevExpensesSameDays = prev
        .where((t) => isExpense(t) && t.date.day <= prevDays)
        .toList();

    final income = cur
        .where((t) => t.type == domain.TransactionType.income)
        .fold(0.0, (s, t) => s + t.amount);
    final expense = expenses.fold(0.0, (s, t) => s + t.amount);

    final prevByCategory = <int, double>{};
    for (final t in prevExpensesSameDays) {
      prevByCategory[t.category.id] =
          (prevByCategory[t.category.id] ?? 0) + t.amount;
    }

    final categories = groupBy(expenses, (domain.Transaction t) => t.category)
        .entries
        .map((e) {
          final amount = e.value.fold(0.0, (s, t) => s + t.amount);
          return CategoryShare(
            category: e.key,
            amount: amount,
            share: expense > 0 ? amount / expense : 0,
            previousAmount: prevByCategory[e.key.id] ?? 0,
          );
        })
        .sortedBy<num>((c) => -c.amount)
        .toList();

    final accounts = groupBy(expenses, (domain.Transaction t) => t.account.id)
        .entries
        .map((e) {
          final amount = e.value.fold(0.0, (s, t) => s + t.amount);
          return AccountShare(
            account: e.value.first.account,
            amount: amount,
            share: expense > 0 ? amount / expense : 0,
          );
        })
        .sortedBy<num>((a) => -a.amount)
        .toList();

    final daily = <int, double>{};
    for (final t in expenses) {
      daily[t.date.day] = (daily[t.date.day] ?? 0) + t.amount;
    }

    int noSpend(Map<int, double> byDay, int days) => List.generate(
      days,
      (i) => i + 1,
    ).where((d) => (byDay[d] ?? 0) == 0).length;

    final prevDaily = <int, double>{};
    for (final t in prevExpensesSameDays) {
      prevDaily[t.date.day] = (prevDaily[t.date.day] ?? 0) + t.amount;
    }

    final previousMonthHasData = prev.isNotEmpty;
    final noSpendDays = expenses.isEmpty ? 0 : noSpend(daily, daysCounted);
    final previousNoSpendDays = previousMonthHasData
        ? noSpend(prevDaily, prevDays)
        : null;

    final biggest = expenses.isEmpty
        ? null
        : expenses.reduce((a, b) => b.amount > a.amount ? b : a);

    final insights = <ReportInsight>[];
    if (previousMonthHasData && categories.isNotEmpty) {
      final diffs = categories
          .map((c) => (c, c.amount - c.previousAmount))
          .toList();
      final up = diffs.where((d) => d.$2 > 0).sortedBy<num>((d) => -d.$2);
      final down = diffs.where((d) => d.$2 < 0).sortedBy<num>((d) => d.$2);
      final worth = expense * 0.02; // ignore changes under 2% of the month
      if (up.isNotEmpty && up.first.$2 >= worth) {
        final cat = up.first.$1.category;
        insights.add(
          ReportInsight(
            kind: InsightKind.categoryUp,
            category: cat,
            amount: up.first.$2,
            topPayee: _dominantPayee(
              expenses.where((t) => t.category.id == cat.id).toList(),
            ),
          ),
        );
      } else if (down.isNotEmpty && -down.first.$2 >= worth) {
        insights.add(
          ReportInsight(
            kind: InsightKind.categoryDown,
            category: down.first.$1.category,
            amount: -down.first.$2,
          ),
        );
      }
    }
    if (biggest != null) {
      insights.add(
        ReportInsight(
          kind: InsightKind.biggestExpense,
          transaction: biggest,
          amount: biggest.amount,
        ),
      );
    }
    if (noSpendDays > 0) {
      insights.add(
        ReportInsight(
          kind: InsightKind.noSpendDays,
          count: noSpendDays,
          previousCount: previousNoSpendDays,
        ),
      );
    }

    return ReportSummary._(
      month: start,
      isCurrentMonth: isCurrent,
      daysCounted: daysCounted,
      income: income,
      expense: expense,
      previousExpenseSameDays: previousMonthHasData
          ? prevExpensesSameDays.fold<double>(0.0, (s, t) => s + t.amount)
          : null,
      previousMonthHasData: previousMonthHasData,
      categories: categories,
      accounts: accounts,
      daily: daily,
      biggestExpense: biggest,
      noSpendDays: noSpendDays,
      previousNoSpendDays: previousNoSpendDays,
      insights: insights,
    );
  }
}

/// The payee behind at least half of [txs]' amount, if there is one.
String? _dominantPayee(List<domain.Transaction> txs) {
  final total = txs.fold(0.0, (s, t) => s + t.amount);
  if (total <= 0) return null;
  final byPayee = <String, double>{};
  for (final t in txs) {
    final name = t.payee?.name;
    if (name == null || name.isEmpty) continue;
    byPayee[name] = (byPayee[name] ?? 0) + t.amount;
  }
  final top = byPayee.entries.sortedBy<num>((e) => -e.value).firstOrNull;
  if (top == null || top.value < total * 0.5) return null;
  return top.key;
}

/// One bar of the "Month by month" card.
class MonthTotal {
  const MonthTotal(this.month, this.amount);
  final DateTime month;
  final double amount;
}

/// Six months ending at [selected], gaps filled with zero, plus the average
/// of the earlier months that have any spending (null when none do).
({List<MonthTotal> months, double? average}) sixMonthWindow(
  DateTime selected,
  Map<DateTime, double> totalsByMonth,
) {
  final end = monthStart(selected);
  final months = [
    for (var i = 5; i >= 0; i--)
      () {
        final m = DateTime(end.year, end.month - i);
        return MonthTotal(m, totalsByMonth[m] ?? 0);
      }(),
  ];
  final earlier = months
      .take(5)
      .map((m) => m.amount)
      .where((a) => a > 0)
      .toList();
  final average = earlier.isEmpty ? null : earlier.average;
  return (months: months, average: average);
}
