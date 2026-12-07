import 'package:cleer/ui/core/format/naira.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('kobo are always shown, never rounded away; whole naira have no decimals', () {
    expect(naira(3762.5), '₦3,762.50'); // deal ZF9L-EL65-7FTV showed ₦3,762.5 in the header and ₦3,763 on Pay
    expect(naira(3763), '₦3,763');
    expect(naira(0.1 + 0.2), '₦0.30');
    expect(naira(1500000), '₦1,500,000');
  });
}
