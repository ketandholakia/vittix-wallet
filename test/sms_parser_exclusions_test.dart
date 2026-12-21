import 'package:flutter_test/flutter_test.dart';
import 'package:vittix_wallet/domain/entities/transaction.dart' as domain;
import 'package:vittix_wallet/sms/sms_transaction_parser.dart';

void main() {
  final parser = SmsTransactionParser();
  final fixedDate = DateTime(2026, 12, 20, 10, 30);

  SmsTransactionCandidate? parse(String sender, String body) => parser.parse(
    smsId: '1',
    body: body,
    sender: sender,
    date: fixedDate,
    knownHashes: {},
  );

  group('SMS exclusion gates', () {
    test('OTP messages never become candidates', () {
      // Both would previously pass the keyword + amount gate.
      expect(
        parse(
          'KOTAKB',
          'OTP 2468 for payment of Rs.1,200 at Amazon. Do not share.',
        ),
        isNull,
      );
      expect(
        parse(
          'AXISBK',
          'Your one time password is 9911 for the transaction of Rs 500',
        ),
        isNull,
      );
    });

    test('promotional messages are not imported by the generic fallback', () {
      // 'credited' + an amount previously produced a pre-selected income.
      expect(
        parse(
          'PROMOTE',
          'Congratulations! You are eligible for Rs 500 cashback. '
              'The amount will be credited after your next transaction.',
        ),
        isNull,
      );
    });

    test('failed or declined messages are not imported', () {
      expect(
        parse('PAYTMB', 'Your payment of Rs 899 has failed. Ref NO 991.'),
        isNull,
      );
      expect(
        parse('PAYTMB', 'Rs 2,500 payment declined by your bank.'),
        isNull,
      );
    });

    test('future-tense debit notifications from unknown senders are dropped', () {
      // Generic senders have no mandate handling, so "will be debited" must
      // not become a plain expense dated in the past.
      expect(
        parse(
          'PAYTMB',
          'Rs 499 will be debited towards Netflix on 28-12-26. Mandate UMRN XYZ.',
        ),
        isNull,
      );
    });

    test('a completed debit from an unknown sender is still imported', () {
      final candidate = parse(
        'KOTAKB',
        'Rs 1,234.50 debited to Amazon on 20-12-26. UPI Ref 12345',
      );
      expect(candidate, isNotNull);
      expect(candidate!.amount, 1234.50);
      expect(candidate.type, domain.TransactionType.expense);
      expect(candidate.isRecurringSetup, isFalse);
    });
  });

  group('SMS bank parser mandate path', () {
    test('HDFC e-mandate notifications still parse as recurring setups', () {
      final candidate = parse(
        'HDFCBK',
        'Rs 499.00 will be debited towards Netflix from HDFC Bank A/c '
            'ending 1234 on 28-01-27. UMRN XYZ123.',
      );
      expect(candidate, isNotNull);
      expect(candidate!.isRecurringSetup, isTrue);
      expect(candidate.recurringIntervalHint, 'Monthly');
      expect(candidate.merchant, contains('Netflix'));
    });

    test('HDFC completed debits are not flagged as mandates', () {
      final candidate = parse(
        'HDFCBK',
        'Rs 750.00 debited to Swiggy on 20-12-26. Ref 55102.',
      );
      expect(candidate, isNotNull);
      expect(candidate!.isRecurringSetup, isFalse);
    });
  });
}
