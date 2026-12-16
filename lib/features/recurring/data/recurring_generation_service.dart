import 'package:vittix_wallet/core/database/app_database.dart';
import 'package:vittix_wallet/features/recurring/domain/recurring_transaction.dart';

class RecurringGenerationSummary {
  const RecurringGenerationSummary(this.name, this.amount, this.count);
  final String name;
  final double amount;
  final int count;
}

/// Narrow trusted startup operation: only executes canonical, due templates.
/// It accepts no caller-supplied ledger data and grants no user edit permission.
class RecurringGenerationService {
  RecurringGenerationService(
    this.db,
    this.walletId, {
    DateTime Function()? clock,
  }) : _clock = clock ?? DateTime.now;
  final AppDatabase db;
  final int walletId;
  final DateTime Function() _clock;

  Future<List<RecurringGenerationSummary>> generateDue() async {
    final now = _clock();
    final ids =
        await (db.select(db.recurringTransactions)..where(
              (r) =>
                  r.walletId.equals(walletId) &
                  r.isActive.equals(true) &
                  r.nextDueDate.isSmallerOrEqualValue(now),
            ))
            .get();
    final summaries = <RecurringGenerationSummary>[];
    for (final candidate in ids) {
      final summary = await db.transaction(() async {
        final allowed = await db.walletDao.hasActiveMemberWithPermission(
          walletId: walletId,
          permissionCheck: (s, r) => s.canManageRecurringTransactions(r),
        );
        if (!allowed) {
          throw const WalletPermissionDeniedException(
            'The wallet cannot execute recurring templates.',
          );
        }
        final row =
            await (db.select(db.recurringTransactions)..where(
                  (r) =>
                      r.id.equals(candidate.id) &
                      r.walletId.equals(walletId) &
                      r.isActive.equals(true),
                ))
                .getSingleOrNull();
        if (row == null || row.nextDueDate.isAfter(now)) return null;
        final account =
            await (db.select(db.accounts)..where(
                  (a) =>
                      a.id.equals(row.accountId) & a.walletId.equals(walletId),
                ))
                .getSingleOrNull();
        if (account == null) {
          throw const WalletPermissionDeniedException(
            'Recurring account is outside the template wallet.',
          );
        }
        final interval = RecurringInterval.values.byName(row.interval);
        var due = row.nextDueDate;
        var count = 0;
        while (!due.isAfter(now) && count < 101) {
          final id = await db
              .into(db.transactions)
              .insert(
                TransactionsCompanion.insert(
                  walletId: Value(walletId),
                  amount: row.amount,
                  date: due,
                  note: Value('[Recurring] ${row.name}'),
                  type: row.type,
                  categoryId: row.categoryId,
                  accountId: row.accountId,
                  updatedAt: Value(now),
                ),
              );
          final transaction = await (db.select(
            db.transactions,
          )..where((t) => t.id.equals(id))).getSingle();
          await _audit(
            'RECURRING_GENERATED',
            'transaction',
            id,
            transaction.uuid,
          );
          final last = due;
          due = _nextDue(due, interval);
          await (db.update(db.recurringTransactions)..where(
                (r) => r.id.equals(row.id) & r.walletId.equals(walletId),
              ))
              .write(
                RecurringTransactionsCompanion(
                  nextDueDate: Value(due),
                  lastGeneratedDate: Value(last),
                  updatedAt: Value(now),
                ),
              );
          await _audit(
            'RECURRING_TRANSACTION_UPDATED',
            'recurring_transaction',
            row.id,
            row.uuid,
          );
          count++;
        }
        return RecurringGenerationSummary(row.name, row.amount, count);
      });
      if (summary != null) summaries.add(summary);
    }
    return summaries;
  }

  // Fixed system events only, inside the validated generation transaction.
  Future<void> _audit(String action, String type, int id, String uuid) async {
    await db
        .into(db.walletActivities)
        .insert(
          WalletActivitiesCompanion.insert(
            walletId: walletId,
            action: action,
            entityType: type,
            entityId: id,
            entityUuid: Value(uuid),
            source: 'recurring',
          ),
        );
  }

  DateTime _nextDue(DateTime date, RecurringInterval interval) {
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
}
