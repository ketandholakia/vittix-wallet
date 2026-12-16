import 'package:vittix_wallet/core/database/app_database.dart';

/// One wallet context for a complete debt operation, including linked rows.
/// Production authorization uses the explicitly selected actor's bound DAO.
class DebtsRepository {
  DebtsRepository(
    this.db,
    this.walletId, {
    this.actorAccountId,
    WalletDao? walletDao,
  }) : _walletDao = walletDao ?? db.walletDao;

  final WalletDao _walletDao;

  final AppDatabase db;
  final int walletId;
  final int? actorAccountId;

  Future<void> _authorize() => _walletDao.checkPermission(
    walletId: walletId,
    actorAccountId: actorAccountId,
    permissionCheck: (service, role) => service.canManageDebts(role),
    actionName: 'manage debts',
  );

  Stream<List<LoanDb>> watchLoans() => db.debtsDao.watchAllLoans(walletId);
  Stream<List<PeerDebtDb>> watchPeerDebts() =>
      db.debtsDao.watchPeerDebts(walletId);

  Future<List<Account>> getAccounts() =>
      (db.select(db.accounts)..where((a) => a.walletId.equals(walletId))).get();

  Future<Account> _account(int id) async {
    final row =
        await (db.select(db.accounts)
              ..where((a) => a.id.equals(id) & a.walletId.equals(walletId)))
            .getSingleOrNull();
    if (row == null) {
      throw const WalletPermissionDeniedException(
        'Account is outside the target wallet.',
      );
    }
    return row;
  }

  Future<LoanDb> _loan(int id) async {
    final row =
        await (db.select(db.loans)
              ..where((l) => l.id.equals(id) & l.walletId.equals(walletId)))
            .getSingleOrNull();
    if (row == null) {
      throw const WalletPermissionDeniedException(
        'Loan is outside the target wallet.',
      );
    }
    return row;
  }

  Future<PeerDebtDb> _debt(int id) async {
    final row = await db.walletDao.getPeerDebtById(id, walletId);
    if (row == null) {
      throw const WalletPermissionDeniedException(
        'Debt is outside the target wallet.',
      );
    }
    return row;
  }

  Future<double> getAccountBalance(int id) async =>
      db.accountDao.getBalanceForAccount(await _account(id));

  Future<int> _transferCategory() async {
    final categories = await db.select(db.categories).get();
    return categories
        .firstWhere(
          (c) => c.name.toLowerCase() == 'transfer',
          orElse: () => categories.first,
        )
        .id;
  }

  Future<int> createLoan({
    required String name,
    required double principal,
    required double rate,
    required int tenure,
    required DateTime startDate,
    required double emi,
    required int accountIcon,
  }) => db.transaction(() async {
    await _authorize();
    final now = DateTime.now();
    final accountId = await db
        .into(db.accounts)
        .insert(
          AccountsCompanion.insert(
            walletId: Value(walletId),
            name: '$name (Loan)',
            type: AccountType.loan,
            icon: accountIcon,
            color: 'FFFF5722',
            openingBalance: Value(principal),
            isDefault: const Value(false),
            updatedAt: Value(now),
          ),
        );
    return db.debtsDao.insertLoan(
      LoansCompanion.insert(
        name: name,
        accountId: accountId,
        principalAmount: principal,
        interestRate: rate,
        tenureMonths: tenure,
        startDate: startDate,
        nextEmiDate: Value(
          DateTime(startDate.year, startDate.month + 1, startDate.day),
        ),
        emiAmount: emi,
        isActive: const Value(true),
        updatedAt: Value(now),
      ),
      walletId,
    );
  });

  Future<bool> closeLoan(int id) => db.transaction(() async {
    await _authorize();
    await _loan(id);
    return db.debtsDao.updateLoan(
      LoansCompanion(
        id: Value(id),
        isActive: const Value(false),
        updatedAt: Value(DateTime.now()),
      ),
      walletId,
    );
  });

  Future<void> repayLoan({
    required int loanId,
    required int sourceAccountId,
    required double amount,
  }) => db.transaction(() async {
    await _authorize();
    final loan = await _loan(loanId);
    await _account(sourceAccountId);
    await _account(loan.accountId);
    final categoryId = await _transferCategory();
    final now = DateTime.now();
    for (final entry in [
      (sourceAccountId, TransactionType.expense),
      (loan.accountId, TransactionType.income),
    ]) {
      await db
          .into(db.transactions)
          .insert(
            TransactionsCompanion.insert(
              walletId: Value(walletId),
              amount: amount,
              date: now,
              note: Value('EMI repayment for: ${loan.name}'),
              type: entry.$2,
              categoryId: categoryId,
              accountId: entry.$1,
              updatedAt: Value(now),
            ),
          );
    }
    final next = loan.nextEmiDate ?? now;
    await db.debtsDao.updateLoan(
      LoansCompanion(
        id: Value(loan.id),
        nextEmiDate: Value(DateTime(next.year, next.month + 1, next.day)),
        updatedAt: Value(now),
      ),
      walletId,
    );
  });

  Future<int> createPeerDebt({
    required String name,
    required PeerDebtType type,
    required double amount,
    required DateTime date,
    required String note,
    int? accountId,
  }) => db.transaction(() async {
    await _authorize();
    int? transactionId;
    if (accountId != null) {
      await _account(accountId);
      transactionId = await db
          .into(db.transactions)
          .insert(
            TransactionsCompanion.insert(
              walletId: Value(walletId),
              amount: amount,
              date: date,
              note: Value(
                '${type == PeerDebtType.lent ? 'Lent to' : 'Borrowed from'} $name ${note.isNotEmpty ? '($note)' : ''}',
              ),
              type: type == PeerDebtType.lent
                  ? TransactionType.expense
                  : TransactionType.income,
              categoryId: await _transferCategory(),
              accountId: accountId,
              updatedAt: Value(DateTime.now()),
            ),
          );
    }
    return _walletDao.insertPeerDebt(
      PeerDebtsCompanion.insert(
        walletId: walletId,
        personName: name,
        type: type,
        amount: amount,
        date: date,
        note: Value(note.isNotEmpty ? note : null),
        transactionId: Value(transactionId),
        isSettled: const Value(false),
        updatedAt: Value(DateTime.now()),
      ),
      walletId,
      actorAccountId: actorAccountId,
    );
  });

  Future<void> settlePeerDebt(int id, {int? accountId}) =>
      db.transaction(() async {
        await _authorize();
        final debt = await _debt(id);
        final now = DateTime.now();
        if (accountId != null) {
          await _account(accountId);
          await db
              .into(db.transactions)
              .insert(
                TransactionsCompanion.insert(
                  walletId: Value(walletId),
                  amount: debt.amount,
                  date: now,
                  note: Value('Settlement for peer debt: ${debt.personName}'),
                  type: debt.type == PeerDebtType.lent
                      ? TransactionType.income
                      : TransactionType.expense,
                  categoryId: await _transferCategory(),
                  accountId: accountId,
                  updatedAt: Value(now),
                ),
              );
        }
        await _walletDao.updatePeerDebt(
          PeerDebtsCompanion(
            id: Value(id),
            isSettled: const Value(true),
            updatedAt: Value(now),
          ),
          walletId,
          actorAccountId: actorAccountId,
        );
      });
}
