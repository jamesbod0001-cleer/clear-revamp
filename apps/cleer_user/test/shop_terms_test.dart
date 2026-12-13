import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/storefront/widgets/storefront_shared.dart';
import 'package:cleer_core/models/v5/v5_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'screenshots/harness.dart';

/// A shop's own rider fee and day, and a service's call-out and quoted price, as the shop page shows them.
void main() {
  const rice = StoreListing(id: 'rice', title: '50kg bag of rice, long grain', price: 82000, category: 'physical_goods', deliveryMethods: ['RIDER', 'COURIER'], ownDeliveryFee: 2500, ownDeliveryDays: 0);
  const shoes = StoreListing(id: 'shoes', title: 'Sneakers, size 43', price: 30000, category: 'physical_goods', deliveryMethods: ['COURIER']);
  const tap = StoreListing(id: 'tap', title: 'Tap replacement', price: 9000, category: 'service_work', callOutFee: 1500);
  const plumbing = StoreListing(id: 'plumbing', title: 'General plumbing', price: 15000, category: 'service_work', priceKind: 'QUOTE');

  testWidgets('the shop page says what its rider costs and when, and what a call-out costs', (tester) async {
    await pumpScreen(tester, const SizedBox.shrink());
    expect(shopRider(rice), (fee: 2500.0, days: 0));
    expect(shopRider(shoes), isNull, reason: 'no rider on this item');
    expect(shopRider(rice.copyWithDeliveryMethods(const ['COURIER'])), isNull);
    expect(deliveryLine(rice), '${tr.rider} · ${tr.courier}\nShop’s rider · today · ₦2,500');
    expect(deliveryLine(shoes), tr.courier);
    expect(deliveryLine(tap), '${tr.service} · Call-out ₦1,500');
    expect(deliveryLine(plumbing), tr.service);
    expect(plumbing.quoteOnly, isTrue);
    expect(tap.quoteOnly, isFalse);
    expect([shopRiderWhen(0), shopRiderWhen(1), shopRiderWhen(3)], ['today', 'tomorrow', 'in 3 days']);
  });
}

extension on StoreListing {
  StoreListing copyWithDeliveryMethods(List<String> m) =>
      StoreListing(id: id, title: title, price: price, category: category, deliveryMethods: m, ownDeliveryFee: ownDeliveryFee, ownDeliveryDays: ownDeliveryDays);
}
