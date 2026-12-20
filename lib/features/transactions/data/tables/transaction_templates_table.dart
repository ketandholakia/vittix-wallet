import 'package:drift/drift.dart';
import 'package:uuid/uuid.dart';
import 'package:vittix_wallet/core/database/database_enums.dart';
import 'package:vittix_wallet/core/money/money.dart';
import 'package:vittix_wallet/features/accounts/data/tables/accounts_table.dart';
import 'package:vittix_wallet/features/categories/data/tables/categories_table.dart';
import 'package:vittix_wallet/features/family/data/tables/wallets_table.dart';

/// A reusable transaction preset (for example "Morning coffee").
///
/// Local to this device: templates are not synced. An [amount] of 0 means
/// "ask me each time".
@DataClassName('TransactionTemplateRow')
class TransactionTemplates extends Table {
  IntColumn get id => integer().autoIncrement()();
  IntColumn get walletId => integer()
      .withDefault(const Constant(1))
      .references(Wallets, #id, onDelete: KeyAction.cascade)();
  TextColumn get uuid => text().clientDefault(() => const Uuid().v4())();
  TextColumn get name => text().withLength(min: 1, max: 50)();
  TextColumn get type =>
      text().map(const EnumNameConverter(TransactionType.values))();
  IntColumn get amount =>
      integer().map(const MoneyConverter()).withDefault(const Constant(0))();
  IntColumn get categoryId =>
      integer().references(Categories, #id, onDelete: KeyAction.cascade)();
  IntColumn get accountId =>
      integer().references(Accounts, #id, onDelete: KeyAction.cascade)();
  TextColumn get note => text().nullable()();
  TextColumn get paymentMethod => text().nullable()();
  DateTimeColumn get updatedAt =>
      dateTime().clientDefault(() => DateTime.now())();
}
