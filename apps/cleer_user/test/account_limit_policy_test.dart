import 'package:cleer_core/models/v5/v5_models.dart';
import 'package:flutter_test/flutter_test.dart';
void main() {
  test('unverified cumulative allowance is strictly below fifty thousand', () {
    const limit = AccountLimit(tier: KycTier.phone, limit: 50000, used: 46000, remaining: 4000);
    expect(limit.allows(3999.99), isTrue);
    expect(limit.allows(4000), isFalse);
    expect(limit.allows(4000.01), isFalse);
    expect(limit.allows(double.nan), isFalse);
    expect(limit.allows(-1), isFalse);
  });
  test('verified tier allows its exact stated cap', () {
    const limit = AccountLimit(tier: KycTier.nin, limit: 1000000, used: 996000, remaining: 4000);
    expect(limit.allows(4000), isTrue);
    expect(limit.allows(4000.01), isFalse);
  });
}
