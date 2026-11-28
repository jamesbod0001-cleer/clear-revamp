import 'package:cleer/ui/common/dictation.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('spoken searches split like the backend rule', () {
    expect(splitSpokenSearch('I dey find iPhone 13 for Ikeja'), (product: 'iPhone 13', city: 'Ikeja'));
    expect(splitSpokenSearch('Looking for a Samsung A15 around Port Harcourt.'), (product: 'Samsung A15', city: 'Port Harcourt'));
    expect(splitSpokenSearch('PS5 controller'), (product: 'PS5 controller', city: null));
    expect(splitSpokenSearch('laptop for 300k'), (product: 'laptop for 300k', city: null));
  });
}
