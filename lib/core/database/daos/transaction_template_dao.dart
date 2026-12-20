part of '../app_database.dart';

@DriftAccessor(tables: [TransactionTemplates])
class TransactionTemplateDao extends DatabaseAccessor<AppDatabase>
    with _$TransactionTemplateDaoMixin {
  TransactionTemplateDao(super.db);

  Stream<List<TransactionTemplateRow>> watchForWallet(int walletId) {
    return (select(transactionTemplates)
          ..where((t) => t.walletId.equals(walletId))
          ..orderBy([(t) => OrderingTerm.asc(t.name)]))
        .watch();
  }

  Future<List<TransactionTemplateRow>> getForWallet(int walletId) {
    return (select(
      transactionTemplates,
    )..where((t) => t.walletId.equals(walletId))).get();
  }

  Future<int> insertTemplate(Insertable<TransactionTemplateRow> template) =>
      into(transactionTemplates).insert(template);

  Future<int> deleteTemplate(int id, int walletId) {
    return (delete(
      transactionTemplates,
    )..where((t) => t.id.equals(id) & t.walletId.equals(walletId))).go();
  }
}
