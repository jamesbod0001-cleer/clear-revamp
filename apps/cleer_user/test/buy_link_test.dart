import 'package:cleer/routing/routes.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('a Buy link starts checkout by itself only just after it was tapped', () {
    final now = DateTime(2026, 12, 14, 9);
    final ms = now.millisecondsSinceEpoch;
    expect(buyLinkFresh('${ms - 3000}', now), isTrue);
    // Coming back to the page later (browser Back from the deal) must not start a second order.
    expect(buyLinkFresh('${ms - 60000}', now), isFalse);
    expect(buyLinkFresh('${ms + 5000}', now), isFalse);
    expect(buyLinkFresh('1', now), isFalse);
    expect(buyLinkFresh(null, now), isFalse);
  });
}
