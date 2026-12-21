import 'package:vittix_wallet/features/accounts/domain/account.dart';
import 'package:vittix_wallet/features/categories/domain/category.dart';
import 'package:vittix_wallet/features/transactions/domain/transaction.dart';

enum RecurringInterval { daily, weekly, monthly, yearly }

extension RecurringIntervalX on RecurringInterval {
  String get label => switch (this) {
    RecurringInterval.daily => 'Daily',
    RecurringInterval.weekly => 'Weekly',
    RecurringInterval.monthly => 'Monthly',
    RecurringInterval.yearly => 'Yearly',
  };
}

/// The due date that follows [date] for [interval].
///
/// Monthly and yearly steps keep the day of month and clamp to the last valid
/// day (Jan 31 -> Feb 28), so this is the single canonical stepping rule shared
/// by the recurring generator and template creation.
DateTime nextRecurringDue(DateTime date, RecurringInterval interval) {
  switch (interval) {
    case RecurringInterval.daily:
      return date.add(const Duration(days: 1));
    case RecurringInterval.weekly:
      return date.add(const Duration(days: 7));
    case RecurringInterval.monthly:
    case RecurringInterval.yearly:
      final month = interval == RecurringInterval.monthly
          ? date.month + 1
          : date.month;
      final year = date.year + (interval == RecurringInterval.yearly ? 1 : 0);
      final target = DateTime(year, month, 1);
      final maxDays = DateTime(target.year, target.month + 1, 0).day;
      return DateTime(
        target.year,
        target.month,
        date.day > maxDays ? maxDays : date.day,
        date.hour,
        date.minute,
      );
  }
}

/// The first occurrence derived from [start] that is strictly after [now].
///
/// A template created from a past-dated event (for example an e-mandate SMS
/// received months ago) must not generate catch-up transactions for periods
/// that never happened, so the due date is rolled forward instead of staying
/// in the past.
DateTime firstUpcomingOccurrence(
  DateTime start,
  RecurringInterval interval,
  DateTime now,
) {
  var due = start;
  var steps = 0;
  while (!due.isAfter(now)) {
    due = nextRecurringDue(due, interval);
    steps++;
    assert(steps < 5000, 'firstUpcomingOccurrence did not converge');
    if (steps >= 5000) return now.add(const Duration(days: 1));
  }
  return due;
}

class RecurringTransaction {
  final int id;
  final int walletId;
  final String name;
  final double amount;
  final TransactionType type;
  final Category category;
  final Account account;
  final RecurringInterval interval;
  final DateTime startDate;
  final DateTime nextDueDate;
  final DateTime? lastGeneratedDate;
  final bool isActive;

  RecurringTransaction({
    required this.id,
    this.walletId = 0,
    required this.name,
    required this.amount,
    required this.type,
    required this.category,
    required this.account,
    required this.interval,
    required this.startDate,
    required this.nextDueDate,
    this.lastGeneratedDate,
    this.isActive = true,
  });
}
