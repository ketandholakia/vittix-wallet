import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';
import 'package:vittix_wallet/features/users/data/tables/users_table.dart';
import 'package:vittix_wallet/core/database/database_enums.dart';
import 'package:vittix_wallet/features/accounts/data/tables/accounts_table.dart';
import 'package:vittix_wallet/features/family/data/tables/wallets_table.dart';

@DataClassName('WalletMember')
class WalletMembers extends Table {
  IntColumn get id => integer().autoIncrement()();

  /// Device-independent identity used by sync: wallets and members are matched
  /// by uuid across devices, never by the device-local autoincrement id.
  TextColumn get uuid => text().clientDefault(() => const Uuid().v4())();
  IntColumn get walletId =>
      integer().references(Wallets, #id, onDelete: KeyAction.cascade)();
  IntColumn get accountId =>
      integer().references(Accounts, #id, onDelete: KeyAction.cascade)();

  /// A7 bridge: the real identity of this member.
  ///
  /// `accountId` above is a money container, not a person - that conflation is
  /// why collaboration could not be built. This column is the successor and is
  /// nullable so membership rows can carry a user identity while every existing
  /// `actorAccountId` call site is migrated across. Once step 3 is complete,
  /// `accountId` can be dropped.
  IntColumn get userId => integer().nullable().references(
    Users,
    #id,
    onDelete: KeyAction.setNull,
  )();
  TextColumn get role =>
      text().map(const EnumNameConverter(WalletRole.values))();
  DateTimeColumn get joinedAt =>
      dateTime().clientDefault(() => DateTime.now())();
  BoolColumn get isActive => boolean().withDefault(const Constant(true))();

  /// Sync watermark: rows carry their last modification time so the payload
  /// only includes changes since the last cutoff (payload compaction, v25).
  /// Nullable so the v25 ALTER TABLE ADD COLUMN is legal on populated tables;
  /// drift fills real timestamps on every insert via clientDefault, and the
  /// v25 migration backfills the NULL rows.
  DateTimeColumn get updatedAt =>
      dateTime().nullable().clientDefault(() => DateTime.now())();
}
