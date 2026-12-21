import 'package:drift/drift.dart';
import 'package:vittix_wallet/core/database/database_enums.dart';
import 'package:vittix_wallet/features/accounts/data/tables/accounts_table.dart';
import 'package:vittix_wallet/features/family/data/tables/wallets_table.dart';
import 'package:uuid/uuid.dart';

@DataClassName('WalletInvitation')
class WalletInvitations extends Table {
  IntColumn get id => integer().autoIncrement()();
  TextColumn get token =>
      text().clientDefault(() => const Uuid().v4()).unique()();
  IntColumn get walletId =>
      integer().references(Wallets, #id, onDelete: KeyAction.cascade)();
  IntColumn get invitedByAccountId => integer().nullable().references(
    Accounts,
    #id,
    onDelete: KeyAction.setNull,
  )();
  IntColumn get accountId =>
      integer().references(Accounts, #id, onDelete: KeyAction.cascade)();
  TextColumn get status =>
      text().map(const EnumNameConverter(WalletInvitationStatus.values))();
  TextColumn get role =>
      text().map(const EnumNameConverter(WalletRole.values))();
  DateTimeColumn get createdAt =>
      dateTime().clientDefault(() => DateTime.now())();
  DateTimeColumn get expiresAt => dateTime().nullable()();
  DateTimeColumn get respondedAt => dateTime().nullable()();

  /// Sync watermark: rows carry their last modification time so the payload
  /// only includes changes since the last cutoff (payload compaction, v25).
  /// Nullable so the v25 ALTER TABLE ADD COLUMN is legal on populated tables;
  /// drift fills real timestamps on every insert via clientDefault, and the
  /// v25 migration backfills the NULL rows.
  DateTimeColumn get updatedAt =>
      dateTime().nullable().clientDefault(() => DateTime.now())();
}
