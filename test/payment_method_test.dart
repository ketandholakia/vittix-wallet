import 'package:drift/native.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:vittix_wallet/core/database/app_database.dart'
    hide
        Transaction,
        Category,
        Account,
        TransactionType,
        AccountType,
        isNull,
        isNotNull;
import 'package:vittix_wallet/features/accounts/domain/account.dart'
    show AccountType, AccountTypeX;
import 'package:vittix_wallet/features/transactions/domain/payment_method.dart';

void main() {
  test('tryParse reads known names and ignores unknown ones', () {
    expect(PaymentMethodX.tryParse('upi'), PaymentMethod.upi);
    expect(PaymentMethodX.tryParse('bankTransfer'), PaymentMethod.bankTransfer);
    expect(PaymentMethodX.tryParse('crypto'), isNull);
    expect(PaymentMethodX.tryParse(null), isNull);
  });

  test('every payment method has a label', () {
    for (final m in PaymentMethod.values) {
      expect(m.label, isNotEmpty);
    }
  });

  test('new account types have labels and are assets', () {
    for (final t in [
      AccountType.savings,
      AccountType.upi,
      AccountType.digitalWallet,
    ]) {
      expect(t.label, isNotEmpty);
      expect(t.isLiability, isFalse);
    }
  });

  test('schema creates the new columns', () async {
    final db = AppDatabase.forTesting(NativeDatabase.memory());
    addTearDown(db.close);
    for (final column in [
      ('transactions', 'payment_method'),
      ('accounts', 'is_archived'),
      ('accounts', 'group_name'),
      ('categories', 'is_archived'),
    ]) {
      final info = await db
          .customSelect("PRAGMA table_info('${column.$1}')")
          .get();
      expect(
        info.map((r) => r.read<String>('name')),
        contains(column.$2),
        reason: '${column.$1}.${column.$2}',
      );
    }
  });
}
