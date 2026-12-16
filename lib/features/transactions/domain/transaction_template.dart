import 'package:vittix_wallet/features/transactions/domain/payment_method.dart';
import 'package:vittix_wallet/features/transactions/domain/transaction.dart';

/// A saved transaction preset. [amount] 0 means "ask each time".
class TransactionTemplate {
  final int id;
  final String name;
  final TransactionType type;
  final double amount;
  final int categoryId;
  final int accountId;
  final String? note;
  final PaymentMethod? paymentMethod;

  const TransactionTemplate({
    required this.id,
    required this.name,
    required this.type,
    required this.amount,
    required this.categoryId,
    required this.accountId,
    this.note,
    this.paymentMethod,
  });
}
