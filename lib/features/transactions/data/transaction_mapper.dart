import 'package:drift/drift.dart';
import 'package:vittix_wallet/features/accounts/data/account_mapper.dart';
import 'package:vittix_wallet/core/database/app_database.dart' as db;
import 'package:vittix_wallet/features/categories/data/category_mapper.dart';
import 'package:vittix_wallet/domain/entities/transaction.dart' as domain;
import 'package:vittix_wallet/features/transactions/domain/payment_method.dart';

extension TransactionWithDetailsMapper on db.TransactionWithDetails {
  domain.Transaction toDomain() {
    return domain.Transaction(
      id: transaction.id,
      amount: transaction.amount,
      date: transaction.date,
      note: transaction.note,
      type: domain.TransactionType.values.byName(transaction.type.name),
      category: category.toDomain(),
      account: account.toDomain(),
      paymentMethod: PaymentMethodX.tryParse(transaction.paymentMethod),
      refundOfId: transaction.refundOfId,
      transferGroupId: transaction.transferGroupId,
      // payee: payee != null ? domain.Payee(id: payee!.id, name: payee!.name) : null,
      tags:
          [], // tags.map((t) => domain.Tag(id: t.id, name: t.name, color: t.color)).toList(),
      attachments:
          [], // attachments.map((a) => domain.Attachment(id: a.id, filePath: a.filePath, fileType: a.fileType)).toList(),
      createdAt: transaction.createdAt,
      updatedAt: transaction.updatedAt,
    );
  }
}

extension TransactionDomainMapper on domain.Transaction {
  db.TransactionsCompanion toCompanion() {
    return db.TransactionsCompanion(
      id: Value(id),
      amount: Value(amount),
      date: Value(date),
      note: Value(note),
      type: Value(db.TransactionType.values.byName(type.name)),
      categoryId: Value(category.id),
      accountId: Value(account.id),
      paymentMethod: Value(paymentMethod?.name),
      refundOfId: Value(refundOfId),
      transferGroupId: Value(transferGroupId),
      // payeeId: Value(payee?.id),
    );
  }
}
