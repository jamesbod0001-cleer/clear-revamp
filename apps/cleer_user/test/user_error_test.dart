import 'package:cleer/ui/core/localization/user_error.dart';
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
}
