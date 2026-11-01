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
}
