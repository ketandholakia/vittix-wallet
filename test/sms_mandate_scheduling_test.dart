import 'package:flutter_test/flutter_test.dart';
import 'package:vittix_wallet/features/recurring/domain/recurring_transaction.dart';

void main() {
  group('nextRecurringDue', () {
    test('daily and weekly steps are simple additions', () {
      expect(
        nextRecurringDue(DateTime(2026, 12, 20), RecurringInterval.daily),
        DateTime(2026, 12, 21),
      );
      expect(
        nextRecurringDue(DateTime(2026, 12, 20), RecurringInterval.weekly),
        DateTime(2026, 12, 27),
      );
    });

    test('monthly step clamps to the last valid day of the next month', () {
      expect(
        nextRecurringDue(DateTime(2026, 1, 31), RecurringInterval.monthly),
        DateTime(2026, 2, 28),
      );
    });

    test('yearly step clamps a leap-day start to Feb 28', () {
      expect(
        nextRecurringDue(DateTime(2024, 2, 29), RecurringInterval.yearly),
        DateTime(2025, 2, 28),
      );
    });
  });

  group('firstUpcomingOccurrence', () {
    final now = DateTime(2026, 12, 20, 9, 0);

    test('rolls a past-dated mandate start strictly past today', () {
      final due = firstUpcomingOccurrence(
        DateTime(2026, 6, 15),
        RecurringInterval.monthly,
        now,
      );
      expect(due.isAfter(now), isTrue);
      expect(due, DateTime(2027, 1, 15));
    });

    test('clamps a month-end mandate to the last valid day', () {
      final due = firstUpcomingOccurrence(
        DateTime(2026, 1, 31),
        RecurringInterval.monthly,
        DateTime(2026, 2, 20),
      );
      expect(due.isAfter(DateTime(2026, 2, 20)), isTrue);
      expect(due, DateTime(2026, 2, 28));
    });

    test('keeps a future start unchanged', () {
      final start = DateTime(2027, 1, 28);
      expect(
        firstUpcomingOccurrence(start, RecurringInterval.monthly, now),
        start,
      );
    });

    test('treats a due-today occurrence as past', () {
      // The generator creates transactions for due dates that are not after
      // now, so "today" must roll to the next occurrence as well.
      final due = firstUpcomingOccurrence(
        DateTime(2026, 11, 20),
        RecurringInterval.monthly,
        now,
      );
      expect(due.isAfter(now), isTrue);
      expect(due, DateTime(2027, 1, 20));
    });
  });
}
