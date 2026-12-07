import 'package:cleer/ui/cancel/cancel_widgets.dart' show deliverySummaryLine;
import 'package:cleer/ui/delivery/widgets/delivery_address_form.dart';
import 'package:cleer/ui/delivery/widgets/seller_delivery_choice.dart';
import 'package:cleer_api/cleer_api.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_core/models/v5/v5_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:result_dart/result_dart.dart';

import 'screenshots/harness.dart';
import 'screenshots/signup_test.dart' show signedOutOverrides;

// The seller chooses delivery to the buyer's address (which they never see) before accepting, and the buyer reviews
// what was chosen before paying.

class _Repo implements DeliveryRepository {
  final calls = <(String, String, Map<String, dynamic>)>[];
  @override
  Future<ResultDart<Map<String, dynamic>, DataFailure>> action(String agreementId, String action, [Map<String, dynamic> payload = const {}]) async {
    calls.add((agreementId, action, payload));
    if (action == 'myPickup') return const Success({'saved': true, 'address': '12 Allen Avenue, Ikeja, Lagos', 'name': 'Ada Stores'});
    if (action == 'sellerQuotes') {
      return const Success({'area': 'Lagos', 'quotes': [{'provider': 'Fez Delivery', 'serviceName': 'Next day', 'price': 2500, 'etaHours': 24, 'quoteToken': 'tok'}]});
    }
    return const Success({'deliveryChoice': 'COURIER'});
  }

  @override
  Stream<DeliveryEvent> observeEvents(String agreementId) => const Stream.empty();
  @override
  Stream<Shipment> observeShipment(String agreementId) => const Stream.empty();
}

Agreement _deal(Map<String, dynamic>? summary, {String? destination, double? fee}) => Agreement(
      id: 'a', shortCode: 'X', amount: 40000 + (fee ?? 0), currency: 'NGN', disbursementType: DisbursementType.oneTime,
      category: AgreementCategory.physicalGoods, description: 'Phone', initiatorRole: InitiatorRole.sender,
      deliveryFee: fee, deliveryChoiceSummary: summary, goodsDestination: destination);

void main() {
  testWidgets('the seller sees the area only, prices from the saved pickup, and picks a courier', (tester) async {
    final repo = _Repo();
    await pumpScreen(
      tester,
      // Opened over a page, as in the app, so saving closes the sheet and not the page.
      Scaffold(body: Builder(builder: (context) => TextButton(
        onPressed: () => showModalBottomSheet<bool>(context: context, isScrollControlled: true,
            builder: (_) => const Padding(padding: EdgeInsets.all(16), child: SellerDeliveryChoiceSheet(agreementId: 'a', area: 'Lagos'))),
        child: const Text('open'),
      ))),
      overrides: [...signedOutOverrides, deliveryRepositoryProvider.overrideWithValue(repo)],
      size: const Size(390, 1600),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('Delivering to Lagos'), findsOneWidget);
    expect(find.text('Use a courier'), findsOneWidget);
    expect(find.text('Deliver it myself'), findsOneWidget, reason: 'the two ways to send it sit side by side at the top');
    await tester.tap(find.text('See courier prices'));
    await tester.pumpAndSettle();
    final quote = repo.calls.lastWhere((c) => c.$2 == 'sellerQuotes');
    expect(quote.$3['useSaved'], true);
    expect(quote.$3.containsKey('dropoff'), isFalse, reason: 'the server holds the buyer’s address');
    await tester.tap(find.textContaining('Use this courier'));
    await tester.pumpAndSettle();
    final chosen = repo.calls.lastWhere((c) => c.$2 == 'sellerChooseDelivery');
    expect(chosen.$3['quoteToken'], 'tok');
    expect(find.text('Delivering to Lagos'), findsNothing, reason: 'the sheet closes once saved');
  });

  testWidgets('an address abroad is only complete with country, city, postcode and an international phone', (tester) async {
    final key = GlobalKey<AbroadAddressFormState>();
    await pumpScreen(tester, Scaffold(body: SingleChildScrollView(child: AbroadAddressForm(key: key))), overrides: signedOutOverrides, size: const Size(390, 1200));
    await tester.enterText(find.widgetWithText(TextField, 'Who receives it (full name)'), 'Tolu Ade');
    await tester.tap(find.byKey(const ValueKey('abroad-country')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('United Kingdom').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Street address'), '10 Downing Street');
    await tester.enterText(find.widgetWithText(TextField, 'Town or city'), 'London');
    await tester.enterText(find.widgetWithText(TextField, 'Phone with country code'), '+447700900123');
    await tester.pumpAndSettle();
    expect(key.currentState!.place, isNull, reason: 'the UK uses postcodes');
    await tester.enterText(find.widgetWithText(TextField, 'Postcode'), 'SW1A 2AA');
    await tester.pumpAndSettle();
    expect(key.currentState!.place, containsPair('country', 'GB'));
    await tester.enterText(find.widgetWithText(TextField, 'Phone with country code'), '+2348012345678');
    await tester.pumpAndSettle();
    expect(key.currentState!.place, isNull, reason: 'a Nigerian number can’t be the receiver abroad');
  });

  test('the buyer’s review says what delivery is and who pays what', () {
    expect(deliverySummaryLine(_deal(null)), isNull);
    expect(deliverySummaryLine(_deal({'kind': 'SELF'})), contains('brings it themselves'));
    final courier = deliverySummaryLine(_deal({'kind': 'COURIER', 'courier': 'Fez Delivery', 'etaHours': 48, 'fee': 2500}, fee: 2500))!;
    expect(courier, contains('Delivery by Fez Delivery: ₦2,500'));
    expect(courier, contains('fixed for you'));
    final abroad = deliverySummaryLine(_deal({'kind': 'COURIER', 'courier': 'DHL Express', 'etaHours': 144, 'fee': 85000, 'enteredBySeller': true}, destination: 'shippedAbroad', fee: 85000))!;
    expect(abroad, contains('entered by the seller'));
    expect(abroad, contains('Import duty'));
  });
}
