import 'package:vittix_wallet/core/database/database_enums.dart' as db_enums;
import 'package:vittix_wallet/core/database/app_database.dart' as db;
import 'package:vittix_wallet/features/transactions/domain/payment_method.dart';
import 'package:vittix_wallet/features/transactions/domain/transaction.dart';
import 'package:vittix_wallet/features/transactions/domain/transaction_template.dart';

/// Wallet-scoped access to transaction templates.
class TransactionTemplateRepository {
  final db.TransactionTemplateDao _dao;
  final int walletId;

  TransactionTemplateRepository(this._dao, this.walletId);

  Stream<List<TransactionTemplate>> watchTemplates() =>
      _dao.watchForWallet(walletId).map((rows) => rows.map(_toDomain).toList());

  Future<void> addTemplate(TransactionTemplate template) async {
    await _dao.insertTemplate(
      db.TransactionTemplatesCompanion.insert(
        walletId: db.Value(walletId),
        name: template.name.trim(),
        type: db_enums.TransactionType.values.byName(template.type.name),
        amount: db.Value(template.amount),
        categoryId: template.categoryId,
        accountId: template.accountId,
        note: db.Value(template.note),
        paymentMethod: db.Value(template.paymentMethod?.name),
      ),
    );
  }

  Future<void> deleteTemplate(int id) => _dao.deleteTemplate(id, walletId);

  TransactionTemplate _toDomain(db.TransactionTemplateRow row) =>
      TransactionTemplate(
        id: row.id,
        name: row.name,
        type: TransactionType.values.byName(row.type.name),
        amount: row.amount,
        categoryId: row.categoryId,
        accountId: row.accountId,
        note: row.note,
        paymentMethod: PaymentMethodX.tryParse(row.paymentMethod),
      );
}
