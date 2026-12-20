import 'package:vittix_wallet/features/accounts/domain/account.dart';

abstract class AccountRepository {
  /// Active accounts only unless [includeArchived] is true.
  Stream<List<Account>> watchAllAccounts({bool includeArchived = false});
  Stream<List<AccountWithBalance>> watchAccountsWithBalance({
    bool includeArchived = false,
  });

  /// Hides ([archived] true) or restores an account. Its transactions and
  /// balance history are kept.
  Future<void> setAccountArchived(int id, bool archived);
  Future<Account?> getAccountById(int id);
  Future<int> countTransactionsForAccount(int accountId);
  Future<void> addAccount(Account account);
  Future<void> updateAccount(Account account);
  Future<void> deleteAccount(int id);

  /// Moves every transaction off [fromAccountId] onto [toAccountId] and then
  /// deletes [fromAccountId], atomically.
  ///
  /// Returns the number of transactions moved. Throws [StateError] when the
  /// target account is not visible in the active wallet, and [ArgumentError]
  /// when source and target are the same account.
  Future<int> reassignAndDeleteAccount(int fromAccountId, int toAccountId);
}
