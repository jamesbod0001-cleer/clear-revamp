import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/ui/delivery/widgets/delivery_screen.dart';
import 'package:cleer/ui/delivery/widgets/mark_as_shipped_view.dart';
import 'package:cleer_api/cleer_api.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:result_dart/result_dart.dart';

import 'screenshots/details_test.dart' show guestOverrides;
import 'screenshots/harness.dart';

class _Delivery extends AgreementDelivery {
  _Delivery(this.value);
  final DeliveryState value;
  @override
  Future<DeliveryState> build(String agreementId) async => value;
}

/// Answers the paid-courier price check the way the server does, and records every action asked of it.
class _Repo implements DeliveryRepository {
  final actions = <String>[];
  @override
  Future<ResultDart<Map<String, dynamic>, DataFailure>> action(String agreementId, String action, [Map<String, dynamic> payload = const {}]) async {
    actions.add(action);
    return Success({
      'paid': 2500, 'provider': 'GIG', 'service': 'Standard',
      'quotes': [
        {'provider': 'GIG', 'serviceName': 'Standard', 'price': 2500, 'totalNgn': 2500, 'quoteId': 'q1', 'quoteToken': 't1', 'withinPaid': true, 'paidService': true},
        {'provider': 'Fez', 'serviceName': 'Express', 'price': 3200, 'totalNgn': 3200, 'quoteId': 'q2', 'quoteToken': 't2', 'withinPaid': false, 'paidService': false},
      ],
    });
  }

  @override
  Stream<Shipment> observeShipment(String agreementId) => const Stream.empty();
  @override
  Stream<DeliveryEvent> observeEvents(String agreementId) => const Stream.empty();
}

void main() {
  testWidgets('shop staff ship a courier order the buyer already paid for, without the deal and without the owner-only choices', (tester) async {
    final repo = _Repo();
    await pumpScreen(
      tester,
      const Scaffold(body: SafeArea(child: MarkAsShippedView(agreementId: 'staff-order', amount: 0, asStaff: true))),
      size: const Size(390, 1800),
      overrides: [
        ...guestOverrides,
        deliveryRepositoryProvider.overrideWithValue(repo),
        agreementDeliveryProvider('staff-order').overrideWith(() => _Delivery(const DeliveryState(paidDeliveryFee: 2500))),
      ],
    );
    await settle(tester);
    expect(repo.actions, ['paidCourierOptions']);
    expect(find.text('The buyer’s payment is held by Cleer.'), findsOneWidget);
    expect(find.textContaining('₦0'), findsNothing);
    expect(find.text('The buyer already paid ₦2,500 for delivery with GIG · Standard.'), findsOneWidget);
    // Nothing is taken from a payout any more: the shop owner pays a difference before booking.
    expect(find.text('₦700 more · the shop owner pays it'), findsOneWidget);
    await tester.tap(find.text('₦700 more · the shop owner pays it'));
    await settle(tester);
    expect(find.text('Ask the buyer to pay ₦700 more'), findsNothing, reason: 'only the seller can ask the buyer for more');
    expect(tester.takeException(), isNull);
  });

  testWidgets('the seller is not offered a buyer top-up on the same order', (tester) async {
    await pumpScreen(
      tester,
      const Scaffold(body: SafeArea(child: MarkAsShippedView(agreementId: 'staff-order', amount: 20000))),
      size: const Size(390, 1800),
      overrides: [
        ...guestOverrides,
        deliveryRepositoryProvider.overrideWithValue(_Repo()),
        agreementDeliveryProvider('staff-order').overrideWith(() => _Delivery(const DeliveryState(paidDeliveryFee: 2500))),
      ],
    );
    await settle(tester);
    await tester.tap(find.text('₦700 more · you pay it before booking'));
    await settle(tester);
    expect(find.text('Ask the buyer to pay ₦700 more'), findsNothing, reason: 'the delivery price is fixed for the buyer: the seller pays the difference or picks another courier');
    expect(find.text('₦700 more · you pay it before booking'), findsOneWidget, reason: 'paying the difference is still offered');
  });

  testWidgets('a bus parcel in transit: staff get no cancel or dispute entry', (tester) async {
    const shipment = Shipment(id: 's', agreementId: 'staff-order', method: DeliveryMethod.bus, status: ShipmentStatus.inTransit, busCompany: 'GUO', originPark: 'Jibowu Park', destinationPark: 'Utako Park', waybillNumber: 'W-123');
    await pumpScreen(tester, const DeliveryScreen(agreementId: 'staff-order', asStaff: true), size: const Size(390, 1800), overrides: [
      ...guestOverrides,
      agreementDeliveryProvider('staff-order').overrideWith(() => _Delivery(const DeliveryState(shipment: shipment))),
    ]);
    await settle(tester);
    expect(find.text('No code for bus parcels. The buyer confirms collection at the park in their own app.'), findsOneWidget);
    expect(find.text('Cancel this delivery'), findsNothing);
    expect(find.text('Buyer has the parcel but has not confirmed? Report it to Cleer'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
