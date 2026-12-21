import 'package:drift/drift.dart';
import 'package:vittix_wallet/core/money/money.dart';
import 'package:vittix_wallet/features/accounts/data/tables/accounts_table.dart';
import 'package:vittix_wallet/features/family/data/tables/wallets_table.dart';
import 'package:vittix_wallet/features/goals/data/tables/goals_table.dart';

@DataClassName('WalletGoalContribution')
class WalletGoalContributions extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get walletId =>
      integer().references(Wallets, #id, onDelete: KeyAction.cascade)();
  IntColumn get goalId =>
      integer().references(WalletGoals, #id, onDelete: KeyAction.cascade)();
  IntColumn get contributedByAccountId => integer().nullable().references(
    Accounts,
    #id,
    onDelete: KeyAction.setNull,
  )();
  IntColumn get amount => integer().map(const MoneyConverter())();
  DateTimeColumn get contributedAt =>
      dateTime().clientDefault(() => DateTime.now())();

  /// Sync watermark: rows carry their last modification time so the payload
  /// only includes changes since the last cutoff (payload compaction, v25).
  /// Nullable so the v25 ALTER TABLE ADD COLUMN is legal on populated tables;
  /// drift fills real timestamps on every insert via clientDefault, and the
  /// v25 migration backfills the NULL rows.
  DateTimeColumn get updatedAt =>
      dateTime().nullable().clientDefault(() => DateTime.now())();
}
