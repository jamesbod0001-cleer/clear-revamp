import 'package:cleer/ui/core/localization/user_error.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('customer messages pass through', () {
    expect(isCustomerSafe('You can send one reminder every 12 hours.'), isTrue);
  });
  test('technical errors are not customer safe', () {
    for (final raw in ['[GraphQLResponseError{"message": "Unauthorized on [id]"}]', 'TypeError: null', 'arn:aws:lambda:eu', 'Lambda timed out']) {
      expect(isCustomerSafe(raw), isFalse, reason: raw);
    }
  });
  test('a bare server code is never shown to a customer', () {
    for (final raw in ['SELLER_NO_PAYOUT', 'NOT_FOUND', 'FORBIDDEN', 'LOOKUP_FAILED']) {
      expect(isCustomerSafe(raw), isFalse, reason: raw);
    }
    expect(isCustomerSafe('Add a payout bank account in your own name first.'), isTrue);
    expect(userErrorText(Exception('x'), message: 'SELLER_NO_PAYOUT'), contains('payout bank'));
  });
  test('a server refusal carried inside a failure is shown as its own sentence', () {
    const refusal = DataFailure.unknown(code: 'SELLER_LIMIT_REACHED', message: 'The seller cannot take this payment yet. Ask them to raise their Cleer account limit, then try again. No payment was taken.');
    expect(userErrorText(refusal), startsWith('The seller cannot take this payment yet.'));
    expect(refusedBeforePayment(refusal), isTrue);
    expect(refusedBeforePayment(const DataFailure.unknown(code: 'CHARGE_FAILED', message: 'x')), isFalse);
    expect(userErrorText(const DataFailure.unknown(code: 'SELLER_NO_PAYOUT', message: 'SELLER_NO_PAYOUT')), contains('payout bank'));
  });
}
