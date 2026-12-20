/// How a transaction was paid. Stored by [name] in `transactions.payment_method`.
enum PaymentMethod { cash, upi, card, bankTransfer, other }

extension PaymentMethodX on PaymentMethod {
  String get label => switch (this) {
    PaymentMethod.cash => 'Cash',
    PaymentMethod.upi => 'UPI',
    PaymentMethod.card => 'Card',
    PaymentMethod.bankTransfer => 'Bank transfer',
    PaymentMethod.other => 'Other',
  };

  /// Reads a stored value, tolerating unknown names written by newer versions.
  static PaymentMethod? tryParse(String? value) {
    if (value == null) return null;
    for (final method in PaymentMethod.values) {
      if (method.name == value) return method;
    }
    return null;
  }
}
