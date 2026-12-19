import 'package:cleer/ui/agreements/create_agreement/widgets/fee_breakdown_card.dart';
import 'package:cleer/ui/storefront/widgets/buy_delivery_sheet.dart';
import 'package:cleer/ui/storefront/widgets/courier_tiles.dart';
import 'package:cleer_api/cleer_api.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_core/models/v5/v5_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:result_dart/result_dart.dart';

import 'screenshots/harness.dart';
import 'screenshots/signup_test.dart' show signedOutOverrides;

class _Couriers implements DeliveryRepository {
  final calls = <(String, String, Map<String, dynamic>)>[];
  @override
  Future<ResultDart<Map<String, dynamic>, DataFailure>> action(String agreementId, String action, [Map<String, dynamic> payload = const {}]) async {
    calls.add((agreementId, action, payload));
    if (action == 'myPickup') return const Success({'saved': true, 'address': '12 Allen Avenue, Ikeja, Lagos', 'name': 'Ada Stores'});
    return const Success({'quotes': [{'provider': 'Fez Delivery', 'serviceName': 'Next day', 'price': 2500, 'etaHours': 24, 'quoteToken': 'tok'}]});
  }

  @override
  Stream<DeliveryEvent> observeEvents(String agreementId) => const Stream.empty();
  @override
  Stream<Shipment> observeShipment(String agreementId) => const Stream.empty();
}

Future<void> _address(WidgetTester tester) async {
  await tester.enterText(find.widgetWithText(TextField, 'Street and area'), '5 Bode Thomas Street, Surulere');
  await tester.tap(find.byKey(const ValueKey('delivery-state')));
  await tester.pumpAndSettle();
  await tester.tap(find.text('Lagos').last);
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('Send funds: the buyer picks a parcel size and is priced from the number they are paying', (tester) async {
    final repo = _Couriers();
    await pumpScreen(
      tester,
      const Scaffold(body: Padding(padding: EdgeInsets.all(16), child: BuyDeliverySheet(recipientPhone: '+2348030000000', itemTotal: 8000, buyerName: 'Ada Buyer', buyerPhone: '08098765432'))),
      overrides: [deliveryRepositoryProvider.overrideWithValue(repo)],
      size: const Size(390, 1500),
    );
    expect(find.text('How big is the parcel?'), findsOneWidget);
    await tester.tap(find.text('Medium · up to 3.5 kg'));
    await tester.pumpAndSettle();
    await _address(tester);
    await tester.tap(find.text('See delivery prices'));
    await tester.pumpAndSettle();
    final (id, action, payload) = repo.calls.where((c) => c.$2 != 'myDropoff').single;
    expect([id, action, payload['recipientPhone'], payload['itemNgn'], payload['weightKg']], ['-', 'prequote', '+2348030000000', 8000.0, 3.5]);
    expect(payload['dimensions'], {'length': 35.0, 'width': 25.0, 'height': 20.0});
    expect(tester.widget<Text>(find.byKey(const ValueKey('payment-breakdown-total'))).data, '₦10,912.50');
    await snap(tester, 'send-funds-courier');
    // Another size is another parcel: the price is asked for again.
    await tester.tap(find.text('Large · up to 8 kg'));
    await tester.pumpAndSettle();
    expect(find.text('Fez Delivery'), findsNothing);
  });

  testWidgets('a payment link is priced by the link, before any deal exists', (tester) async {
    final repo = _Couriers();
    await pumpScreen(
      tester,
      const Scaffold(body: Padding(padding: EdgeInsets.all(16), child: BuyDeliverySheet(linkId: 'link1', itemTotal: 5000, buyerPhone: '08098765432'))),
      overrides: [deliveryRepositoryProvider.overrideWithValue(repo)],
      size: const Size(390, 1500),
    );
    expect(find.text('How big is the parcel?'), findsNothing); // the seller set the weight on the link
    await _address(tester);
    await tester.tap(find.text('See delivery prices'));
    await tester.pumpAndSettle();
    final (id, action, payload) = repo.calls.where((c) => c.$2 != 'myDropoff').single;
    expect([id, action, payload['linkId']], ['-', 'prequote', 'link1']);
  });

  testWidgets('the create breakdown counts delivery in the total and in the payment fee', (tester) async {
    await pumpScreen(tester, const Scaffold(body: Padding(padding: EdgeInsets.all(16), child: FeeBreakdownCard(amount: 8000, counterpartyName: 'Tunde', delivery: 2500))));
    expect(find.text('Delivery'), findsOneWidget);
    expect(find.text('₦2,500'), findsOneWidget);
    expect(find.text('₦10,912.50'), findsOneWidget); // 8,000 + 2,500 + the fee on both (2.5% + ₦150)
    expect(find.textContaining('₦8,000'), findsWidgets); // the seller still receives the item price
  });

  testWidgets('accepting: the seller confirms the parcel the buyer paid for, or says it is different', (tester) async {
    late WidgetRef ref;
    await pumpScreen(
      tester,
      Scaffold(body: Consumer(builder: (context, r, _) { ref = r; return const Padding(padding: EdgeInsets.all(16), child: AcceptCourierTile(shortCode: 'GOOD-0001', deliveryFee: 2500, parcelKg: 3.5)); })),
      overrides: [...signedOutOverrides, deliveryRepositoryProvider.overrideWithValue(_Couriers())],
    );
    expect(find.text('The buyer chose courier delivery'), findsOneWidget);
    expect(find.textContaining('about 3.5 kg'), findsOneWidget);
    await snap(tester, 'accept-parcel');
    await tester.tap(find.text('Yes, that’s right'));
    await tester.pumpAndSettle();
    expect(ref.read(acceptCourierProvider('GOOD-0001'))?.confirmed, isTrue);
    await tester.tap(find.text('No, change the weight'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, '6');
    await tester.tap(find.text('Save'));
    await tester.pumpAndSettle();
    expect(ref.read(acceptCourierProvider('GOOD-0001'))?.newWeightKg, 6);
    expect(find.textContaining('You said 6 kg'), findsOneWidget);
  });

  testWidgets('a seller with a saved pickup address offers courier with one tap and a weight', (tester) async {
    await pumpScreen(
      tester,
      const Scaffold(body: Padding(padding: EdgeInsets.all(16), child: OfferCourierSheet(sellerName: 'Ada Stores'))),
      overrides: [deliveryRepositoryProvider.overrideWithValue(_Couriers())],
      size: const Size(390, 1400),
    );
    await tester.pumpAndSettle();
    expect(find.text('Use my saved pickup address'), findsOneWidget);
    expect(find.text('12 Allen Avenue, Ikeja, Lagos'), findsOneWidget);
    bool canSave() => tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Save and offer courier')).onPressed != null;
    expect(canSave(), isFalse);
    await tester.enterText(find.widgetWithText(TextField, 'Packed weight (kg)'), '2');
    await tester.pumpAndSettle();
    expect(canSave(), isTrue); // no address typed: the saved one is used
  });
}
