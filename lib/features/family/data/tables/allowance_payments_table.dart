import 'package:drift/drift.dart';
import 'package:vittix_wallet/core/money/money.dart';
import 'package:vittix_wallet/features/family/data/tables/allowances_table.dart';
import 'package:vittix_wallet/features/family/data/tables/wallet_members_table.dart';

@DataClassName('WalletAllowancePayment')
class WalletAllowancePayments extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get allowanceId => integer().references(
    WalletAllowances,
    #id,
    onDelete: KeyAction.cascade,
  )();
  IntColumn get memberId =>
      integer().references(WalletMembers, #id, onDelete: KeyAction.cascade)();
  IntColumn get amount => integer().map(const MoneyConverter())();
  DateTimeColumn get paidDate =>
      dateTime().clientDefault(() => DateTime.now())();
  TextColumn get notes => text().nullable()();

  /// Sync watermark: rows carry their last modification time so the payload
  /// only includes changes since the last cutoff (payload compaction, v25).
  /// Nullable so the v25 ALTER TABLE ADD COLUMN is legal on populated tables;
  /// drift fills real timestamps on every insert via clientDefault, and the
  /// v25 migration backfills the NULL rows.
  DateTimeColumn get updatedAt =>
      dateTime().nullable().clientDefault(() => DateTime.now())();
}
