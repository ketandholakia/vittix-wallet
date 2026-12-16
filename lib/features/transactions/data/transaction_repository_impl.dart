import 'package:drift/drift.dart';
import 'package:vittix_wallet/data/local/app_database.dart' as db;
import 'package:vittix_wallet/data/local/mappers/transaction_mapper.dart';
import 'package:vittix_wallet/domain/entities/category.dart';
import 'package:vittix_wallet/domain/entities/transaction.dart';
import 'package:vittix_wallet/domain/entities/trend_data_point.dart';
import 'package:vittix_wallet/domain/repositories/transaction_repository.dart';
import 'package:uuid/uuid.dart';

class TransactionRepositoryImpl implements TransactionRepository {
  final db.TransactionDao _transactionDao;
  final db.WalletDao? _walletDao;
  final int walletId;

  /// Actor identity injected from application context (not per-call).
  /// Null when no authenticated user context exists (e.g. background operations).
  final int? actorAccountId;

  TransactionRepositoryImpl(
    this._transactionDao,
    this.walletId, [
    this._walletDao,
    this.actorAccountId,
  ]);

  db.WalletDao get _auditDao =>
      _walletDao ?? db.WalletDao(_transactionDao.attachedDatabase);

  Future<void> _insertAuditEvent({
    required String action,
    required int entityId,
    String? entityUuid,
    String source = 'user',
  }) async {
    // Background sources must not be attributed to the current user.
    final effectiveActor = actorAccountId;
    await _auditDao.insertActivity(
      db.WalletActivitiesCompanion.insert(
        walletId: walletId,
        action: action,
        entityType: 'transaction',
        entityId: entityId,
        entityUuid: db.Value(entityUuid),
        source: source,
      ),
      walletId,
      actorAccountId: effectiveActor,
    );
  }

  @override
  Future<void> addTransaction(
    Transaction transaction, {
    String source = 'user',
  }) async {
    await _auditDao.checkPermission(
      walletId: walletId,
      permissionCheck: (s, r) => s.canAddTransactions(r),
      actorAccountId: actorAccountId,
      actionName: 'add transactions',
    );
    final companion = transaction.toCompanion().copyWith(
      id: const Value.absent(),
    );
    final database = _transactionDao.attachedDatabase;
    await database.transaction(() async {
      final id = await _transactionDao.insertTransaction(
        companion.copyWith(walletId: Value(walletId)),
        walletId,
      );
      // Read back the stored row to capture the generated uuid (inside the same transaction).
      final row = await _transactionDao.getTransactionById(id, walletId);
      await _insertAuditEvent(
        action: source == 'recurring'
            ? 'RECURRING_GENERATED'
            : 'TRANSACTION_CREATED',
        entityId: id,
        entityUuid: row?.uuid,
        source: source,
      );
    });
  }

  @override
  Future<void> deleteTransaction(int id) async {
    await _auditDao.checkPermission(
      walletId: walletId,
      permissionCheck: (s, r) => s.canAddTransactions(r),
      actorAccountId: actorAccountId,
      actionName: 'delete transactions',
    );
    // Capture uuid before deletion (the row will be gone after delete).
    final existing = await _transactionDao.getTransactionById(id, walletId);
    if (existing == null) return;
    final database = _transactionDao.attachedDatabase;
    await database.transaction(() async {
      final deleted = await _transactionDao.deleteTransaction(id, walletId);
      if (deleted > 0) {
        await _insertAuditEvent(
          action: 'TRANSACTION_DELETED',
          entityId: id,
          entityUuid: existing.uuid,
          source: 'user',
        );
      }
    });
  }

  @override
  Future<void> addTransfer(
    Transaction outgoing,
    Transaction incoming, {
    String source = 'user',
  }) async {
    await _auditDao.checkPermission(
      walletId: walletId,
      permissionCheck: (s, r) => s.canAddTransactions(r),
      actorAccountId: actorAccountId,
      actionName: 'add transfers',
    );

    final database = _transactionDao.attachedDatabase;
    final groupId = const Uuid().v4();
    final now = DateTime.now();

    // Both legs are written in one transaction, so a crash can no longer leave
    // money debited from one account without being credited to the other.
    await database.transaction(() async {
      for (final leg in [outgoing, incoming]) {
        final companion = leg.toCompanion().copyWith(
          id: const Value.absent(),
          walletId: Value(walletId),
          transferGroupId: Value(groupId),
          createdAt: Value(now),
          updatedAt: Value(now),
        );
        final id = await _transactionDao.insertTransaction(companion, walletId);
        await _insertAuditEvent(
          action: 'TRANSFER_CREATED',
          entityId: id,
          source: source,
        );
      }
    });
  }

  @override
  Future<void> addBalanceAdjustment(
    Transaction adjustment, {
    String source = 'user',
  }) async {
    await _auditDao.checkPermission(
      walletId: walletId,
      permissionCheck: (s, r) => s.canAddTransactions(r),
      actorAccountId: actorAccountId,
      actionName: 'adjust balances',
    );

    final database = _transactionDao.attachedDatabase;
    final now = DateTime.now();
    await database.transaction(() async {
      final companion = adjustment.toCompanion().copyWith(
        id: const Value.absent(),
        walletId: Value(walletId),
        transferGroupId: Value('adjustment:${const Uuid().v4()}'),
        createdAt: Value(now),
        updatedAt: Value(now),
      );
      final id = await _transactionDao.insertTransaction(companion, walletId);
      await _insertAuditEvent(
        action: 'BALANCE_ADJUSTED',
        entityId: id,
        source: source,
      );
    });
  }

  @override
  Future<int> deleteTransactions(List<int> ids) async {
    await _auditDao.checkPermission(
      walletId: walletId,
      permissionCheck: (s, r) => s.canAddTransactions(r),
      actorAccountId: actorAccountId,
      actionName: 'delete transactions',
    );
    if (ids.isEmpty) return 0;
    final database = _transactionDao.attachedDatabase;
    var removed = 0;
    await database.transaction(() async {
      // Capture ids and uuids first: the audit trail needs them after the
      // rows are gone, and only rows in this wallet may be touched.
      final existing = <int, String?>{};
      for (final id in ids) {
        final row = await _transactionDao.getTransactionById(id, walletId);
        if (row != null) existing[row.id] = row.uuid;
      }
      removed = await _transactionDao.deleteTransactions(
        existing.keys,
        walletId,
      );
      for (final entry in existing.entries) {
        await _insertAuditEvent(
          action: 'TRANSACTION_DELETED',
          entityId: entry.key,
          entityUuid: entry.value,
        );
      }
    });
    return removed;
  }

  @override
  Future<int> recategorizeTransactions(List<int> ids, Category category) async {
    await _auditDao.checkPermission(
      walletId: walletId,
      permissionCheck: (s, r) => s.canAddTransactions(r),
      actorAccountId: actorAccountId,
      actionName: 'update transactions',
    );
    if (ids.isEmpty) return 0;
    final database = _transactionDao.attachedDatabase;
    var changed = 0;
    await database.transaction(() async {
      final existing = <int, String?>{};
      for (final id in ids) {
        final row = await _transactionDao.getTransactionById(id, walletId);
        if (row != null) existing[row.id] = row.uuid;
      }
      changed = await _transactionDao.recategorizeTransactions(
        existing.keys,
        category.id,
        walletId,
      );
      for (final entry in existing.entries) {
        await _insertAuditEvent(
          action: 'TRANSACTION_UPDATED',
          entityId: entry.key,
          entityUuid: entry.value,
        );
      }
    });
    return changed;
  }

  @override
  Future<double> getRefundedAmount(int originalId) =>
      _transactionDao.getRefundedAmount(originalId, walletId);

  @override
  Future<void> addRefund(
    Transaction original, {
    required double amount,
    DateTime? date,
    String? note,
  }) async {
    await _auditDao.checkPermission(
      walletId: walletId,
      permissionCheck: (s, r) => s.canAddTransactions(r),
      actorAccountId: actorAccountId,
      actionName: 'add transactions',
    );
    final database = _transactionDao.attachedDatabase;
    await database.transaction(() async {
      final stored = await _transactionDao.getTransactionById(
        original.id,
        walletId,
      );
      if (stored == null) {
        throw StateError('Transaction ${original.id} is not in this wallet.');
      }
      if (stored.refundOfId != null) {
        throw ArgumentError('A refund cannot itself be refunded.');
      }
      final remaining =
          stored.amount -
          await _transactionDao.getRefundedAmount(stored.id, walletId);
      final rounded = (amount * 100).roundToDouble() / 100;
      if (rounded <= 0 || rounded > remaining + 0.005) {
        throw ArgumentError.value(
          amount,
          'amount',
          'must be between 0 and the refundable amount ($remaining)',
        );
      }
      final now = DateTime.now();
      final trimmed = note?.trim() ?? '';
      final companion = original.toCompanion().copyWith(
        id: const Value.absent(),
        walletId: Value(walletId),
        amount: Value(rounded),
        date: Value(date ?? now),
        note: Value(trimmed.isEmpty ? '[Refund]' : '[Refund] $trimmed'),
        type: Value(
          stored.type == db.TransactionType.expense
              ? db.TransactionType.income
              : db.TransactionType.expense,
        ),
        refundOfId: Value(stored.id),
        createdAt: Value(now),
        updatedAt: Value(now),
      );
      final id = await _transactionDao.insertTransaction(companion, walletId);
      final row = await _transactionDao.getTransactionById(id, walletId);
      await _insertAuditEvent(
        action: 'TRANSACTION_REFUNDED',
        entityId: id,
        entityUuid: row?.uuid,
      );
    });
  }

  @override
  Future<void> updateTransaction(Transaction transaction) async {
    await _auditDao.checkPermission(
      walletId: walletId,
      permissionCheck: (s, r) => s.canAddTransactions(r),
      actorAccountId: actorAccountId,
      actionName: 'update transactions',
    );
    final companion = transaction.toCompanion();
    final database = _transactionDao.attachedDatabase;
    await database.transaction(() async {
      final updated = await _transactionDao.updateTransaction(
        companion.copyWith(walletId: Value(walletId)),
        walletId,
      );
      if (updated) {
        final row = await _transactionDao.getTransactionById(
          transaction.id,
          walletId,
        );
        await _insertAuditEvent(
          action: 'TRANSACTION_UPDATED',
          entityId: transaction.id,
          entityUuid: row?.uuid,
          source: 'user',
        );
      }
    });
  }

  @override
  Future<Transaction?> getTransactionById(int id) async {
    final details = await _transactionDao.getTransactionWithDetailsById(
      id,
      walletId,
    );
    return details?.toDomain();
  }

  @override
  Stream<List<Transaction>> watchTransactionsInMonth(DateTime month) {
    return _transactionDao.watchTransactionsInMonth(month, walletId).map((
      dbTransactions,
    ) {
      return dbTransactions.map((dbTx) => dbTx.toDomain()).toList();
    });
  }

  @override
  Stream<List<Transaction>> watchRecentTransactions({int limit = 10}) {
    return _transactionDao
        .watchRecentTransactions(limit: limit, walletId: walletId)
        .map((dbTransactions) {
          return dbTransactions.map((dbTx) => dbTx.toDomain()).toList();
        });
  }

  @override
  Stream<List<Transaction>> watchAllTransactions() {
    return _transactionDao.watchAllTransactions(walletId).map((dbTransactions) {
      return dbTransactions.map((dbTx) => dbTx.toDomain()).toList();
    });
  }

  @override
  Future<List<TrendDataPoint>> getMonthlyTrend(int months) async {
    final result = await _transactionDao.getMonthlyExpensesForLastNMonths(
      months,
      walletId,
    );
    return result.map((monthlyTotal) {
      return TrendDataPoint(
        date: DateTime(monthlyTotal.year, monthlyTotal.month),
        amount: monthlyTotal.total,
      );
    }).toList();
  }

  @override
  Future<(double totalIncome, double totalExpense)> getMonthlySummaryTotals(
    DateTime month,
  ) async {
    final summary = await _transactionDao.getMonthlySummaryTotals(
      month,
      walletId,
    );
    return (summary.totalIncome, summary.totalExpense);
  }
}
