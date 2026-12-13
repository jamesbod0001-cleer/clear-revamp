import 'package:cleer/domain/providers/v7/cancel_providers.dart';
import 'package:cleer/ui/cancel/cancel_widgets.dart' show AgreementCancelSection;
import 'package:cleer/ui/storefront/widgets/buy_delivery_sheet.dart';
import 'package:cleer_api/cleer_api.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_core/models/v5/v5_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:result_dart/result_dart.dart';

import 'screenshots/harness.dart';
import 'screenshots/signup_test.dart' show signedOutOverrides;

// From testing, on a deal a seller made by request: "Offer courier does nothing. When clicked again, it asked to input
// address again. Add delivery address throws an error: add country where it's going to."
//  - The deal was going abroad, but the deal page never learned that, so the buyer got the Nigerian address form and
//    the server (rightly) asked for a country.
//  - The seller's offer was saved by the page behind the sheet. When that page was rebuilt while the sheet was open,
//    the save never ran and nothing was said.

class _Repo implements DeliveryRepository {
  _Repo({this.savedPickup, this.refuseFirst = false});
  final String? savedPickup;
  bool refuseFirst;
  final calls = <(String, String, Map<String, dynamic>)>[];
  @override
  Future<ResultDart<Map<String, dynamic>, DataFailure>> action(String agreementId, String action, [Map<String, dynamic> payload = const {}]) async {
    calls.add((agreementId, action, payload));
    if (action == 'myPickup') return Success({'saved': savedPickup != null, 'address': savedPickup, 'name': 'Ada Stores'});
    if (action == 'setPickup' && refuseFirst) {
      refuseFirst = false;
      return const Failure(DataFailure.unknown(code: 'INVALID_PICKUP', message: 'Choose the pickup state.'));
    }
    return const Success({'courierOffered': true});
  }

  @override
  Stream<DeliveryEvent> observeEvents(String agreementId) => const Stream.empty();
  @override
  Stream<Shipment> observeShipment(String agreementId) => const Stream.empty();
}

Agreement _deal({String? destination}) => Agreement(
      id: 'a', shortCode: 'HRE9-DC9P-UDGE', amount: 1700, currency: 'NGN', disbursementType: DisbursementType.oneTime,
      category: AgreementCategory.physicalGoods, description: 'Shoes', initiatorRole: InitiatorRole.recipient,
      goodsDestination: destination).copyWith(status: AgreementStatus.awaitingFunding);

Future<void> _page(WidgetTester tester, Agreement deal, {required bool buyer, _Repo? repo, ValueNotifier<bool>? shown}) async {
  final section = AgreementCancelSection(agreement: deal);
  await pumpScreen(
    tester,
    Scaffold(body: ListView(padding: const EdgeInsets.all(16), children: [
      if (shown == null) section else ValueListenableBuilder<bool>(valueListenable: shown, builder: (_, on, __) => on ? section : const SizedBox.shrink()),
    ])),
    overrides: [
      ...signedOutOverrides,
      deliveryRepositoryProvider.overrideWithValue(repo ?? _Repo()),
      cancelOptionsProvider('a').overrideWith((ref) async => CancelOptions({'status': 'AWAITING_FUNDING', 'isBuyer': buyer, 'acceptedAt': '2026-12-07T10:00:00Z'})),
    ],
    size: const Size(390, 1400),
  );
  await tester.pumpAndSettle();
}

void main() {
  testWidgets('a buyer on a deal going abroad is told so and gets the address form for abroad, with a country', (tester) async {
    await _page(tester, _deal(destination: 'shippedAbroad').copyWith(needsDeliveryAddress: true), buyer: true);
    expect(find.text('Add your address abroad'), findsOneWidget);
    expect(find.textContaining('DHL, UPS or FedEx'), findsOneWidget);
    await tester.tap(find.text('Add address'));
    await tester.pumpAndSettle();
    expect(find.text('Where abroad is it going?'), findsOneWidget);
    expect(find.byKey(const ValueKey('delivery-state')), findsNothing); // not the Nigerian form
    await snap(tester, 'abroad_buyer_address_sheet');
  });

  testWidgets('a buyer on a deal inside Nigeria still gets the Nigerian address form', (tester) async {
    await _page(tester, _deal(destination: 'deliveredInNigeria').copyWith(needsDeliveryAddress: true), buyer: true);
    expect(find.text('Add your delivery address'), findsOneWidget);
    await tester.tap(find.text('Add address'));
    await tester.pumpAndSettle();
    expect(find.text('Where abroad is it going?'), findsNothing);
    expect(find.byKey(const ValueKey('delivery-state')), findsOneWidget);
  });

  testWidgets('a seller on a deal going abroad is told what happens next, with no Nigerian courier offer', (tester) async {
    // The server no longer allows the offer on such a deal (canOfferCourier is false).
    await _page(tester, _deal(destination: 'shippedAbroad'), buyer: false);
    expect(find.text('Going abroad: waiting for the buyer\'s address'), findsOneWidget);
    expect(find.text('Offer courier delivery'), findsNothing);
    await snap(tester, 'abroad_seller_waiting');
  });

  testWidgets('once the buyer’s address abroad is in, the seller is asked to price it instead', (tester) async {
    await _page(tester, _deal(destination: 'shippedAbroad').copyWith(hasDeliveryAddress: true, sellerMustChooseDelivery: true, deliveryArea: 'London, United Kingdom'), buyer: false);
    expect(find.text('Going abroad: waiting for the buyer\'s address'), findsNothing);
  });

  testWidgets('offering courier: a refusal is shown in the sheet, which stays open with what was typed', (tester) async {
    final repo = _Repo(savedPickup: '12 Allen Avenue, Ikeja, Lagos', refuseFirst: true);
    await _page(tester, _deal(destination: 'deliveredInNigeria').copyWith(canOfferCourier: true), buyer: false, repo: repo);
    await tester.tap(find.text('Offer courier delivery'));
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Packed weight (kg)'), '2');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save and offer courier'));
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('offer-courier-error')), findsOneWidget);
    expect(find.text('Save and offer courier'), findsOneWidget); // still open
    expect(find.text('Courier delivery is now offered on this deal.'), findsNothing);
    // Trying again goes through, closes the sheet and says so.
    await tester.tap(find.text('Save and offer courier'));
    await tester.pumpAndSettle();
    expect(find.text('Save and offer courier'), findsNothing);
    expect(find.text('Courier delivery is now offered on this deal.'), findsOneWidget);
    final saves = repo.calls.where((c) => c.$2 == 'setPickup').toList();
    expect(saves.length, 2);
    expect(saves.last.$1, 'a');
    expect(saves.last.$3, {'useSaved': true, 'weightKg': 2.0}); // the label is for the screen only
  });

  testWidgets('offering courier still saves and says so when the page behind the sheet was rebuilt meanwhile', (tester) async {
    final repo = _Repo(savedPickup: '12 Allen Avenue, Ikeja, Lagos');
    final shown = ValueNotifier(true);
    addTearDown(shown.dispose);
    await _page(tester, _deal(destination: 'deliveredInNigeria').copyWith(canOfferCourier: true), buyer: false, repo: repo, shown: shown);
    await tester.tap(find.text('Offer courier delivery'));
    await tester.pumpAndSettle();
    // The deal is re-read while the seller is typing: the card that opened the sheet is gone.
    shown.value = false;
    await tester.pumpAndSettle();
    await tester.enterText(find.widgetWithText(TextField, 'Packed weight (kg)'), '1.5');
    await tester.pumpAndSettle();
    await tester.tap(find.text('Save and offer courier'));
    await tester.pumpAndSettle();
    expect(repo.calls.where((c) => c.$2 == 'setPickup').single.$3, {'useSaved': true, 'weightKg': 1.5});
    expect(find.text('Courier delivery is now offered on this deal.'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a saved pickup that loads after the seller began typing does not hide what they typed', (tester) async {
    await pumpScreen(
      tester,
      const Scaffold(body: Padding(padding: EdgeInsets.all(16), child: OfferCourierSheet(sellerName: 'Ada Stores', sellerPhone: '08012345678'))),
      overrides: [
        ...signedOutOverrides,
        deliveryRepositoryProvider.overrideWithValue(_Repo()),
        savedPickupProvider.overrideWith((ref) async {
          await Future<void>.delayed(const Duration(seconds: 2));
          return '12 Allen Avenue, Ikeja, Lagos';
        }),
      ],
      size: const Size(390, 1400),
    );
    await tester.pump();
    await tester.enterText(find.widgetWithText(TextField, 'Street and area'), '4 Marina Road, Lagos Island');
    await tester.pump(const Duration(seconds: 3));
    await tester.pumpAndSettle();
    expect(find.text('4 Marina Road, Lagos Island'), findsOneWidget); // still on screen
    expect(find.text('Use my saved pickup address'), findsOneWidget); // and the saved one is offered
  });
}
