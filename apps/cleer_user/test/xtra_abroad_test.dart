import 'package:cleer/domain/policies/abroad_address.dart';
import 'package:cleer/domain/policies/abroad_tracking.dart';
import 'dart:async';

import 'package:cleer/domain/providers/agreement/agreement_provider.dart';
import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/payment_orchestrator/view_model/payment_orchestrator_view_model.dart' show foreignCardExtra;
import 'package:cleer/domain/providers/guest/sample_xtra.dart';
import 'package:cleer/domain/providers/guest/sample_buy.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/ui/abroad/abroad_screens.dart';
import 'package:cleer/ui/abroad/seller_check_screen.dart';
import 'package:cleer/ui/core/format/naira.dart';
import 'package:cleer/ui/delivery/widgets/delivery_address_form.dart';
import 'package:cleer/ui/delivery/widgets/seller_delivery_choice.dart' show setBuyerDeliveryAddress, AbroadPaidSteps;
import 'package:hooks_riverpod/hooks_riverpod.dart' show Consumer;
import 'package:cleer_core/cleer_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'screenshots/harness.dart';

class _GuestOn extends GuestMode {
  @override
  bool build() => true;
}

final _guest = [guestModeProvider.overrideWith(_GuestOn.new)];

class _Details extends AgreementDetails {
  _Details(this.value);
  final Agreement value;
  @override
  FutureOr<Agreement> build(String agreementId) => value;
}

/// Where the abroad screens send people, drawn as plain markers.
final _routes = [
  GoRoute(path: '/agreements/create_agreement/:type', builder: (_, s) => Text('create ${s.pathParameters['type']} abroad=${s.uri.queryParameters['abroad']}')),
  GoRoute(path: '/agreements/details/:id/report_issue', builder: (_, s) => Text('report ${s.pathParameters['id']}')),
  GoRoute(path: '/verify_link', builder: (_, _) => const Text('verify link')),
];

AbroadDeal _deal({List<DeliveryEvent>? events, Shipment? shipment}) => AbroadDeal(
      agreementId: 'a9',
      shortCode: 'Q1W2E3',
      amount: 250000,
      sellerName: 'Bola',
      isBuyer: true,
      paid: true,
      shipment: shipment ?? XtraSample.abroadShipment(),
      events: events ?? XtraSample.abroadEvents,
    );

void main() {
  group('address formats', () {
    final us = abroadFormatFor('US')!;
    Map<AddrField, String> usAddress({String zip = '30309', String state = 'Georgia'}) => {
          AddrField.name: 'Tunde Adeyemi',
          AddrField.street: '1250 Peachtree St NE',
          AddrField.unit: 'Apt 4B',
          AddrField.city: 'Atlanta',
          AddrField.region: state,
          AddrField.postcode: zip,
          AddrField.phone: '+1 404 555 0142',
        };

    test('a US address needs a state and a ZIP from that state', () {
      final place = composeAbroadPlace(us, usAddress())!;
      expect(place['address'], '1250 Peachtree St NE, Apt 4B');
      expect(place['state'], 'Georgia');
      expect(place['postcode'], '30309');
      expect(place['phone'], '+14045550142');
      expect(composeAbroadPlace(us, usAddress(zip: '10001')), isNull);
      expect(postcodeProblem('US', '10001', region: 'Georgia'), PostcodeProblem.wrongRegion);
      expect(postcodeProblem('US', '3030', region: 'Georgia'), PostcodeProblem.format);
    });

    test('Canada adds the space; the UAE has no postcode; Ghana uses the digital address; Germany puts the number after the street', () {
      expect(normalisePostcode('CA', 'm5j0b8'), 'M5J 0B8');
      expect(postcodeProblem('CA', 'M5J 0B8', region: 'Quebec'), PostcodeProblem.wrongRegion);
      final ae = abroadFormatFor('AE')!;
      expect(ae.usesPostcode, isFalse);
      final dubai = composeAbroadPlace(ae, {
        AddrField.name: 'Tunde Adeyemi', AddrField.region: 'Dubai', AddrField.area: 'Al Barsha 1', AddrField.building: 'Al Noor Tower',
        AddrField.flat: '1502', AddrField.phone: '+971501234567',
      })!;
      expect(dubai['city'], 'Dubai');
      expect(dubai['address'], '1502, Al Noor Tower, Al Barsha 1');
      expect(dubai.containsKey('postcode'), isFalse);
      final gh = composeAbroadPlace(abroadFormatFor('GH')!, {
        AddrField.name: 'Tunde Adeyemi', AddrField.region: 'Greater Accra', AddrField.city: 'Accra', AddrField.digitalAddress: 'ga1838164',
        AddrField.landmark: 'Opposite the A&C Mall', AddrField.phone: '+233241234567',
      })!;
      expect(gh['address'], 'GA-183-8164');
      expect(gh['landmark'], 'Opposite the A&C Mall');
      final de = composeAbroadPlace(abroadFormatFor('DE')!, {
        AddrField.name: 'Tunde Adeyemi', AddrField.street: 'Kastanienallee', AddrField.houseNumber: '12', AddrField.postcode: '10435',
        AddrField.city: 'Berlin', AddrField.phone: '+49 30 5550 0142',
      })!;
      expect(de['address'], 'Kastanienallee 12');
      expect(composeAbroadPlace(abroadFormatFor('DE')!, {AddrField.name: 'T A', AddrField.street: 'K', AddrField.houseNumber: '1', AddrField.postcode: '104', AddrField.city: 'Berlin', AddrField.phone: '+49305550014'}), isNull);
    });

    test('the country list matches the server’s and searches by name', () {
      expect(abroadFormats.length, 24);
      expect(searchAbroadCountries('ghan').single.code, 'GH');
      expect(searchAbroadCountries('').length, 24);
    });

    testWidgets('the form changes with the country picked on its own search screen', (tester) async {
      final key = GlobalKey<AbroadAddressFormState>();
      await pumpScreen(tester, Scaffold(body: SingleChildScrollView(child: AbroadAddressForm(key: key))), size: const Size(390, 1400));
      await tester.tap(find.byKey(const ValueKey('abroad-country')));
      await tester.pumpAndSettle();
      expect(find.text('Which country is it going to?'), findsOneWidget);
      expect(find.text('Emirate, area and building · no postcode'), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('abroad-country-search')), 'united st');
      await tester.pumpAndSettle();
      expect(find.text('Ghana'), findsNothing);
      await tester.tap(find.text('United States'));
      await tester.pumpAndSettle();
      expect(find.text('ZIP code'), findsOneWidget);
      expect(find.text('Apartment, suite or unit (optional)'), findsOneWidget);
      expect(find.byKey(const ValueKey('abroad-format-note')), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('abroad-name')), 'Tunde Adeyemi');
      await tester.enterText(find.byKey(const ValueKey('abroad-street')), '1250 Peachtree St NE');
      await tester.enterText(find.byKey(const ValueKey('abroad-city')), 'Atlanta');
      await tester.tap(find.byKey(const ValueKey('abroad-region-US')));
      await tester.pumpAndSettle();
      await tester.tap(find.text('Georgia').last);
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const ValueKey('abroad-postcode')), '10001');
      await tester.enterText(find.byKey(const ValueKey('abroad-phone')), '+14045550142');
      await tester.pumpAndSettle();
      expect(find.text('That ZIP code is not in the state you chose.'), findsOneWidget);
      expect(key.currentState!.place, isNull);
      await tester.enterText(find.byKey(const ValueKey('abroad-postcode')), '30309');
      await tester.pumpAndSettle();
      expect(key.currentState!.place, containsPair('state', 'Georgia'));
    });
  });

  group('tracking steps', () {
    test('steps come from the delivery records; later ones have no time yet', () {
      final steps = abroadSteps(events: XtraSample.abroadEvents, paid: true);
      expect(steps.first.kind, AbroadStepKind.paid);
      expect(steps.first.done, isTrue);
      expect(steps.firstWhere((s) => s.kind == AbroadStepKind.packed).done, isTrue);
      expect(steps.firstWhere((s) => s.kind == AbroadStepKind.handedOver).done, isTrue);
      expect(steps.where((s) => s.kind == AbroadStepKind.carrierScan).map((s) => s.note), ['Cleared export customs, Lagos', 'In the air to London']);
      expect(steps.firstWhere((s) => s.kind == AbroadStepKind.delivered).done, isFalse);
      expect(steps.last.kind, AbroadStepKind.check);
      final delivered = abroadSteps(events: [...XtraSample.abroadEvents, DeliveryEvent(id: 'd', type: 'DELIVERED', source: 'COURIER_API', occurredAt: DateTime.utc(2026, 12, 8, 10))], paid: true);
      expect(delivered.any((s) => s.kind == AbroadStepKind.customs), isFalse);
      expect(delivered.last.until, DateTime.utc(2026, 12, 8, 10).add(CleerRules.internationalInspection));
    });

    test('packing proof keeps the time, place and fingerprint', () {
      final proof = PackingProof.from(XtraSample.abroadEvents);
      expect(proof.any, isTrue);
      expect(proof.hasPlace, isTrue);
      expect(proof.fingerprint, 'A91F3C77');
      expect(PackingProof.from(const []).any, isFalse);
    });
  });

  group('screens', () {
    testWidgets('Buying from abroad explains the steps and its buttons start the deal', (tester) async {
      await pumpScreen(tester, const AbroadBuyingScreen(), extraRoutes: _routes, size: const Size(390, 1300));
      expect(find.text('Not in Nigeria right now?'), findsOneWidget);
      expect(find.text('The seller delivers to your person'), findsOneWidget);
      expect(find.text('To buy over ${naira(CleerRules.limitPhone)} you need to verify your NIN or BVN.'), findsOneWidget);
      expect(find.byKey(const Key('abroad-sample-deal')), findsNothing, reason: 'the sample deal is for preview only');
      await tester.tap(find.byKey(const Key('abroad-start')));
      await tester.pumpAndSettle();
      expect(find.text('create send abroad=null'), findsOneWidget);
    });

    testWidgets('Add a trusted person opens Send funds set for someone in Nigeria', (tester) async {
      await pumpScreen(tester, const AbroadBuyingScreen(), extraRoutes: _routes, size: const Size(390, 1300));
      await tester.tap(find.text('Add a trusted person'));
      await tester.pumpAndSettle();
      expect(find.text('create send abroad=true'), findsOneWidget);
    });

    testWidgets('How this stays honest uses the rules’ hours', (tester) async {
      await pumpScreen(tester, const AbroadBuyingScreen(), extraRoutes: _routes, size: const Size(390, 1300));
      await tester.tap(find.byKey(const Key('abroad-protect-link')));
      await tester.pumpAndSettle();
      expect(find.text('A seller can’t'), findsOneWidget);
      expect(find.textContaining('${CleerRules.internationalInspection.inHours} hours'), findsWidgets);
      expect(find.textContaining('${CleerRules.releaseCoolOff.inHours} hours that follow a release'), findsOneWidget);
      await tester.tap(find.byKey(const Key('protect-start')));
      await tester.pumpAndSettle();
      expect(find.text('create send abroad=true'), findsOneWidget);
    });

    testWidgets('in preview the sample deal shows tracking in both time zones, the carrier page and customs', (tester) async {
      await pumpScreen(tester, const AbroadBuyingScreen(), overrides: _guest, extraRoutes: _routes, size: const Size(390, 1300));
      await tester.tap(find.text('Open the sample'));
      await tester.pumpAndSettle();
      expect(find.text('DHL · waybill 4829173350'), findsOneWidget);
      expect(find.text('In the air to London'), findsWidgets);
      expect(find.text('Yours · Lagos'), findsOneWidget);
      expect(find.text('Customs in United Kingdom · duty, if any, is paid here'), findsOneWidget);
      expect(find.text('${naira(XtraSample.abroadAmount)} stays held until it arrives and you’ve checked it.'), findsOneWidget);
      await tester.tap(find.byKey(const Key('track-on-carrier')));
      await tester.pumpAndSettle();
      expect(find.text('DHL’s own tracking page'), findsOneWidget);
      expect(find.text('Open DHL’s page'), findsOneWidget);
      await tester.tap(find.text('Back to Cleer'));
      await tester.pumpAndSettle();
      await tester.ensureVisible(find.byKey(const Key('track-customs')));
      await tester.tap(find.byKey(const Key('track-customs')));
      await tester.pumpAndSettle();
      expect(find.text('Is your parcel at customs in United Kingdom?'), findsOneWidget);
      expect(find.textContaining('Cleer never collects customs duty'), findsOneWidget);
      await tester.tap(find.text('I got a message asking me to pay'));
      await tester.pumpAndSettle();
      expect(find.text('verify link'), findsOneWidget);
    });

    testWidgets('packing proof: Looks right goes to tracking; not what we agreed opens a report', (tester) async {
      final override = abroadDealProvider('a9').overrideWith((ref) async => _deal());
      await pumpScreen(tester, const AbroadPackingProofScreen(agreementId: 'a9'), overrides: [override], extraRoutes: _routes, size: const Size(390, 1200));
      expect(find.text('Bola has packed your item'), findsOneWidget);
      expect(find.text('A91F3C77'), findsOneWidget);
      expect(find.text('${naira(250000)} is held safely. Bola can see it but can’t touch it.'), findsOneWidget);
      await tester.tap(find.text('This isn’t what we agreed'));
      await tester.pumpAndSettle();
      expect(find.text('report a9'), findsOneWidget);
    });

    testWidgets('packing proof with no photos yet says so and offers no buttons', (tester) async {
      final override = abroadDealProvider('a9').overrideWith((ref) async => _deal(events: const []));
      await pumpScreen(tester, const AbroadPackingProofScreen(agreementId: 'a9'), overrides: [override], extraRoutes: _routes);
      expect(find.text('Bola hasn’t added packing photos yet. You’ll see them here before the parcel leaves.'), findsOneWidget);
      expect(find.byKey(const Key('proof-looks-right')), findsNothing);
    });

    testWidgets('Looks right opens tracking', (tester) async {
      final override = abroadDealProvider('a9').overrideWith((ref) async => _deal());
      await pumpScreen(tester, const AbroadPackingProofScreen(agreementId: 'a9'), overrides: [override], extraRoutes: _routes, size: const Size(390, 1200));
      await tester.tap(find.byKey(const Key('proof-looks-right')));
      await tester.pumpAndSettle();
      expect(find.text('Every step, and who recorded it'), findsOneWidget);
    });

    testWidgets('the seller check shows the record and continues', (tester) async {
      await pumpScreen(tester, const SellerCheckScreen(record: XtraSample.sellerCheck));
      expect(find.text('Adaeze O.'), findsOneWidget);
      expect(find.text('Trust 91 · Excellent'), findsOneWidget);
      expect(find.text('Registered business'), findsOneWidget);
      expect(find.text('31 completed deals · ★ 4.8'), findsOneWidget);
      expect(find.text('0 disputes lost'), findsOneWidget);
      expect(find.byKey(const Key('seller-proof-photo')), findsNothing, reason: 'live proof photos need the backend; preview only');
    });

    testWidgets('an unverified seller is flagged', (tester) async {
      await pumpScreen(tester, const SellerCheckScreen(record: {'found': true, 'name': 'Kunle A.', 'trustScore': 35, 'completedCount': 2, 'lostDisputes': 1, 'verified': false}));
      expect(find.text('Identity not verified yet'), findsOneWidget);
      expect(find.text('Trust 35 · At risk'), findsOneWidget);
      expect(find.text('Payouts go only to their own name'), findsNothing);
    });
  });

  testWidgets('Abroad-4-Total: the full price from the deal itself, with a foreign card, duty and dates', (tester) async {
    const a = Agreement(
      id: 'ab1', shortCode: 'ABRD-0001', amount: 518000, deliveryFee: 68000, currency: 'NGN', disbursementType: DisbursementType.oneTime,
      category: AgreementCategory.physicalGoods, description: 'iPhone 13, 128 GB, Midnight', initiatorRole: InitiatorRole.sender,
      status: AgreementStatus.awaitingFunding, goodsDestination: 'shippedAbroad', deliveryArea: 'London', recipientName: 'Adaeze Okafor',
      deliveryChoiceSummary: {'kind': 'COURIER', 'courier': 'DHL Express', 'etaHours': 96, 'enteredBySeller': true, 'fee': 68000},
      participants: ['buyer', 'seller'], senderId: 'buyer', recipientId: 'seller');
    await pumpScreen(tester, const AbroadTotalScreen(agreementId: 'ab1'), size: const Size(390, 1400), overrides: [agreementDetailsProvider('ab1').overrideWith(() => _Details(a))]);
    await settle(tester);
    final b = a.breakdown;
    final total = ((b.buyerTotal + foreignCardExtra(b.buyerTotal)) * 100).round() / 100;
    expect(find.text(tr.abroadTotalIntroSeller('Adaeze', 'DHL Express', 'London')), findsOneWidget);
    expect(find.text(naira(450000)), findsOneWidget, reason: 'the item, without shipping');
    expect(find.text(naira(68000)), findsOneWidget);
    expect(find.byKey(const Key('abroad-total-foreign')), findsOneWidget);
    expect(find.descendant(of: find.byKey(const Key('abroad-total-pay-row')), matching: find.text(naira(total))), findsOneWidget);
    expect(find.text(tr.abroadTotalNigerianCard(naira(b.buyerTotal))), findsOneWidget);
    expect(find.text(tr.abroadTotalDuty), findsOneWidget);
    expect(find.text(tr.abroadTotalCheckValue(CleerRules.internationalInspection.inHours)), findsOneWidget);
    expect(find.text(tr.abroadTotalPay(naira(total))), findsOneWidget);
    await snap(tester, 'abroad-total');
  });

  testWidgets('Abroad-8-Check: the buyer sees the time left in both time zones, what to check, and that the money stays held', (tester) async {
    final now = DateTime.utc(2026, 12, 16, 11, 40);
    final until = DateTime.utc(2026, 12, 19, 11, 20); // 71h 40m left
    final deal = SampleBuy.underpaidDeal.copyWith(status: AgreementStatus.readyForRelease, releaseEligibleAt: until, goodsDestination: 'shippedAbroad', amount: 540500);
    await pumpScreen(tester, Scaffold(body: SingleChildScrollView(child: AbroadCheckCard(agreement: deal, deliveredAt: DateTime.utc(2026, 12, 16, 11, 20), now: now))), size: const Size(390, 1200));
    expect(find.text(tr.abroadCheckTitle), findsOneWidget);
    expect(find.text('71h 40m'), findsOneWidget);
    expect(find.textContaining('· 12:20 PM Lagos'), findsOneWidget);
    for (final t in [tr.abroadCheck1Title, tr.abroadCheck2Title, tr.abroadCheck3Title]) {
      expect(find.text(t), findsOneWidget);
    }
    expect(find.text(tr.abroadCheckHeld(naira(540500), 72)), findsOneWidget);
    // Comparing with the packing photos opens them; the other steps are just things to do.
    expect(tester.widget<InkWell>(find.byKey(const Key('abroad-check-step-2'))).onTap, isNotNull);
    expect(tester.widget<InkWell>(find.byKey(const Key('abroad-check-step-1'))).onTap, isNull);
  });

  testWidgets('Abroad-8-Check is not shown for a deal in Nigeria, before delivery, or once the time is up', (tester) async {
    final now = DateTime.utc(2026, 12, 16, 11, 40), until = DateTime.utc(2026, 12, 19, 11, 20);
    for (final deal in [
      SampleBuy.underpaidDeal.copyWith(status: AgreementStatus.readyForRelease, releaseEligibleAt: until),
      SampleBuy.underpaidDeal.copyWith(status: AgreementStatus.inProgress, releaseEligibleAt: until, goodsDestination: 'shippedAbroad'),
      SampleBuy.underpaidDeal.copyWith(status: AgreementStatus.readyForRelease, releaseEligibleAt: now.subtract(const Duration(minutes: 1)), goodsDestination: 'shippedAbroad'),
    ]) {
      await tester.pumpWidget(const SizedBox.shrink());
      await pumpScreen(tester, Scaffold(body: AbroadCheckCard(agreement: deal, now: now)));
      expect(find.byKey(const Key('abroad-check')), findsNothing);
    }
  });

  testWidgets('Addr-*: the address sheet for abroad says the seller sees it only after payment, and asks for the shipping price', (tester) async {
    for (final abroad in [true, false]) {
      final deal = SampleBuy.underpaidDeal.copyWith(status: AgreementStatus.awaitingFunding, goodsDestination: abroad ? 'shippedAbroad' : null);
      await tester.pumpWidget(const SizedBox.shrink());
      await pumpScreen(tester, Scaffold(body: Consumer(builder: (context, ref, _) => TextButton(onPressed: () => setBuyerDeliveryAddress(context, ref, deal), child: const Text('open')))),
          size: const Size(390, 1400), overrides: [userProfileProvider.overrideWith(_Buyer.new)]);
      await tester.tap(find.text('open'));
      await settle(tester);
      expect(find.text(tr.abroadAddrOnlyAfterPay), abroad ? findsOneWidget : findsNothing);
      expect(find.text(tr.abroadAddrAskPrice), abroad ? findsOneWidget : findsNothing);
      expect(find.text(tr.addressOnlyForPricing), abroad ? findsNothing : findsOneWidget);
    }
  });

  testWidgets('Abroad-9-Seller: after pricing shipping, the seller sees when they are paid', (tester) async {
    await pumpScreen(tester, const Scaffold(body: AbroadPaidSteps()));
    expect(find.text(tr.sdcWhenPaid), findsOneWidget);
    expect(find.text(tr.sdcPaid1Body), findsOneWidget);
    expect(find.text('The buyer follows it on the carrier’s own tracking page.'), findsOneWidget, reason: 'Cleer only checks the number’s format, so it never claims to check it with the carrier');
    expect(find.text(tr.sdcPaid4Title(72)), findsOneWidget);
  });
}

/// A signed-in buyer for screens that read the profile.
class _Buyer extends UserProfile {
  @override
  Future<User?> build() async => const User(id: 'guest', identityId: 'guest', phoneNumber: '+447700900123', firstName: 'Tunde', lastName: 'Adeyemi', flutterwaveCustomerId: '');
}
