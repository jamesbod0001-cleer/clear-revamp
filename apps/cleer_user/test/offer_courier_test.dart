import 'package:cleer/ui/storefront/widgets/buy_delivery_sheet.dart';
import 'package:cleer_api/cleer_api.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_core/models/v5/v5_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:result_dart/result_dart.dart';

import 'screenshots/harness.dart';

class _Couriers implements DeliveryRepository {
  final calls = <(String, String, Map<String, dynamic>)>[];
  @override
  Future<ResultDart<Map<String, dynamic>, DataFailure>> action(String agreementId, String action, [Map<String, dynamic> payload = const {}]) async {
    calls.add((agreementId, action, payload));
    return const Success({'quotes': [{'provider': 'Fez Delivery', 'serviceName': 'Next day', 'price': 2500, 'etaHours': 24, 'quoteToken': 'tok'}]});
  }

  @override
  Stream<DeliveryEvent> observeEvents(String agreementId) => const Stream.empty();
  @override
  Stream<Shipment> observeShipment(String agreementId) => const Stream.empty();
}

Future<void> _address(WidgetTester tester) async {
  await tester.enterText(find.widgetWithText(TextField, 'Street and area'), '12 Allen Avenue, Ikeja');
  await tester.tap(find.byKey(const ValueKey('delivery-state')));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Lagos').last);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a seller offers courier delivery by giving a pickup address and the packed weight', (tester) async {
    await pumpScreen(
      tester,
      const Scaffold(body: Padding(padding: EdgeInsets.all(16), child: OfferCourierSheet(sellerName: 'Ada Stores', sellerPhone: '08012345678'))),
      size: const Size(390, 1400), // tall enough for the state list to reach Lagos
    );
    bool canSave() => tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Save and offer courier')).onPressed != null;
    expect(canSave(), isFalse); // nothing to save yet
    await _address(tester);
    expect(canSave(), isFalse); // an address but no weight
    await tester.enterText(find.widgetWithText(TextField, 'Packed weight (kg)'), '80');
    await tester.pumpAndSettle();
    expect(canSave(), isFalse); // too heavy for a courier
    await tester.enterText(find.widgetWithText(TextField, 'Packed weight (kg)'), '2.5');
    await tester.pumpAndSettle();
    expect(canSave(), isTrue);
    expect(find.textContaining('never the address itself'), findsOneWidget);
    await snap(tester, 'offer-courier');
  });

  testWidgets('a buyer on a seller’s invite prices delivery by the link code, before any deal is theirs', (tester) async {
    final repo = _Couriers();
    await pumpScreen(
      tester,
      const Scaffold(body: Padding(padding: EdgeInsets.all(16), child: BuyDeliverySheet(shortCode: 'GOOD-0001', itemTotal: 8000, buyerName: 'Ada Buyer', buyerPhone: '08098765432'))),
      overrides: [deliveryRepositoryProvider.overrideWithValue(repo)],
      size: const Size(390, 1400),
    );
    await _address(tester);
    await tester.tap(find.text('See delivery prices'));
    await tester.pumpAndSettle();
    final (id, action, payload) = repo.calls.where((c) => c.$2 != 'myDropoff').single;
    expect([id, action, payload['shortCode']], ['-', 'prequote', 'GOOD-0001']);
    expect(payload.containsKey('listingId'), isFalse);
    // Item 8,000 + delivery 2,500, with the Cleer fee (2.5% + ₦150) on both.
    expect(tester.widget<Text>(find.byKey(const ValueKey('payment-breakdown-total'))).data, '₦10,912.50');
  });
  testWidgets('making a deal: the buyer picks a courier to the address already given and sees the whole total', (tester) async {
    final repo = _Couriers();
    const home = {'name': 'Ada Buyer', 'address': '5 Bode Thomas Street, Surulere', 'state': 'Lagos', 'phone': '08098765432'};
    await pumpScreen(
      tester,
      const Scaffold(body: Padding(padding: EdgeInsets.all(16), child: BuyDeliverySheet(recipientPhone: '+2348030000000', itemTotal: 8000, dropoff: home))),
      overrides: [deliveryRepositoryProvider.overrideWithValue(repo)],
      size: const Size(390, 1400),
    );
    expect(find.text('Delivering to 5 Bode Thomas Street, Surulere, Lagos'), findsOneWidget);
    expect(find.byType(TextField), findsNothing, reason: 'the address is not asked for twice');
    expect(find.text('Let the seller choose'), findsOneWidget);
    await tester.tap(find.text('See delivery prices'));
    await tester.pumpAndSettle();
    final (_, action, payload) = repo.calls.where((c) => c.$2 != 'myDropoff').single;
    expect([action, payload['recipientPhone'], payload['dropoff']], ['prequote', '+2348030000000', home]);
    expect(tester.widget<Text>(find.byKey(const ValueKey('payment-breakdown-total'))).data, '₦10,912.50');
    await snap(tester, 'create-courier-buyer');
  });
}
