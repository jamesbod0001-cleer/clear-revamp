import 'dart:async';

import 'package:cleer/domain/providers/agreement/agreement_provider.dart';
import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/providers/guest/sample_data.dart';
import 'package:cleer/domain/providers/network/network_provider.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/domain/services/biometric_service.dart';
import 'package:cleer/ui/agreements/agreement_details/widgets/paid_locked_card.dart';
import 'package:cleer/ui/delivery/widgets/delivery_screen.dart';
import 'package:cleer/ui/delivery/widgets/door_widgets.dart';
import 'package:cleer_api/cleer_api.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:local_auth/local_auth.dart';
import 'package:result_dart/result_dart.dart';

import 'screenshots/harness.dart';

// "Rider at your door": the code card's words, the rider line, "What arrived?" (accept only some items) and refusing
// the parcel with a reason. The money itself is decided and tested on the server (amplify/tests/door-outcome.test.ts).

class _Delivery extends AgreementDelivery {
  _Delivery(this.value);
  final DeliveryState value;
  @override
  Future<DeliveryState> build(String agreementId) async => value;
}

class _Repo implements DeliveryRepository {
  _Repo([this.reply = _ok]);
  final Map<String, dynamic> Function(String action, Map<String, dynamic> payload) reply;
  final calls = <(String, Map<String, dynamic>)>[];
  static Map<String, dynamic> _ok(String a, Map<String, dynamic> p) => {'ok': true};
  @override
  Future<ResultDart<Map<String, dynamic>, DataFailure>> action(String agreementId, String action, [Map<String, dynamic> payload = const {}]) async {
    calls.add((action, payload));
    return Success(reply(action, payload));
  }

  @override
  Stream<Shipment> observeShipment(String agreementId) => const Stream.empty();
  @override
  Stream<DeliveryEvent> observeEvents(String agreementId) => const Stream.empty();
}

class _GuestOff extends GuestMode {
  @override
  bool build() => false;
}

class _Me extends UserProfile {
  @override
  User build() => SampleData.guestUser;
}

class _Deal extends AgreementDetails {
  @override
  FutureOr<Agreement> build(String agreementId) => SampleData.ongoingAgreements.firstWhere((a) => a.id == agreementId);
}

/// The phone's face/fingerprint check. [passes] is whether the owner unlocked it.
class _Fingerprint extends BiometricService {
  _Fingerprint({this.passes = true}) : super(LocalAuthentication(), const FlutterSecureStorage());
  final bool passes;
  var asked = 0;
  @override
  Future<bool> isAvailable() async => true;
  @override
  Future<bool> unlock({String reason = 'Unlock Cleer'}) async { asked++; return passes; }
}

final _signedIn = [
  biometricServiceProvider.overrideWith((ref) => _Fingerprint()),
  guestModeProvider.overrideWith(_GuestOff.new),
  userProfileProvider.overrideWith(_Me.new),
  agreementDetailsProvider('a1').overrideWith(_Deal.new),
  connectionStatusProvider.overrideWith((ref) => Stream.value(AppConnectionStatus.connected)),
];

DeliveryEvent _ev(String type, int minutesAgo) => DeliveryEvent(id: '$type$minutesAgo', type: type, source: 'RIDER_WEB', occurredAt: DateTime.now().subtract(Duration(minutes: minutesAgo)));
final _onWay = Shipment(id: 's', agreementId: 'a1', method: DeliveryMethod.rider, kind: DeliveryKind.rider, status: ShipmentStatus.outForDelivery, riderName: 'Musa Bello', riderPhone: '+2348035551234');
final _atDoor = [_ev('PICKED_UP', 30), _ev('AT_DOOR', 1)];
const _offer = PartOffer(units: 2, itemTotal: 20000, deliveryFee: 2000);

Future<void> _show(WidgetTester tester, DeliveryState st, {_Repo? repo}) async {
  await tester.pumpWidget(const SizedBox());
  await pumpScreen(tester, const DeliveryScreen(agreementId: 'a1'), size: const Size(390, 2800), overrides: [
    ..._signedIn,
    agreementDeliveryProvider('a1').overrideWith(() => _Delivery(st)),
    if (repo != null) deliveryRepositoryProvider.overrideWithValue(repo),
  ]);
  await settle(tester);
}

void main() {
  group('the code card at the door', () {
    testWidgets('check first, no code no handover, and the rider line', (tester) async {
      await _show(tester, DeliveryState(shipment: _onWay, events: _atDoor, courierName: 'Kwik', riderVerified: true, actions: const {'resendCode', 'reportIssue'}));
      expect(find.text("Open and check the parcel first. Only give the code when you're happy."), findsOneWidget);
      expect(find.text("No code, no handover. Fake riders can't finish the delivery."), findsOneWidget);
      expect(find.text('Rider: Musa Bello · Kwik · verified'), findsOneWidget);
      expect(find.byKey(const ValueKey('door-verified')), findsOneWidget);
      expect(find.text('•'), findsNWidgets(6), reason: 'the code stays 6 digits');
    });

    testWidgets('"verified" only when Cleer checked the rider', (tester) async {
      await _show(tester, DeliveryState(shipment: _onWay, events: _atDoor, actions: const {'resendCode'}));
      expect(tester.widget<Text>(find.byKey(const ValueKey('door-rider-line'))).data, 'Rider: Musa Bello');
      expect(find.textContaining('verified'), findsNothing);
    });

    testWidgets('before the rider is at the gate: the usual words, no door extras', (tester) async {
      await _show(tester, DeliveryState(shipment: _onWay, events: [_ev('PICKED_UP', 30)], partOffer: _offer, actions: const {'resendCode', 'acceptPart', 'refuseParcel'}));
      expect(find.byKey(const ValueKey('door-header')), findsNothing);
      expect(find.byKey(const ValueKey('door-no-code')), findsNothing);
      expect(find.byKey(const ValueKey('door-what-arrived')), findsNothing);
      expect(find.byKey(const ValueKey('act:refuseParcel')), findsNothing);
    });
  });

  group('What arrived?', () {
    testWidgets('only for a deal with an item list, and only when the server allows it', (tester) async {
      await _show(tester, DeliveryState(shipment: _onWay, events: _atDoor, actions: const {'resendCode', 'acceptPart'}));
      expect(find.byKey(const ValueKey('door-what-arrived')), findsNothing, reason: 'no partOffer: one item or no list');
      await _show(tester, DeliveryState(shipment: _onWay, events: _atDoor, partOffer: _offer, actions: const {'resendCode'}));
      expect(find.byKey(const ValueKey('door-what-arrived')), findsNothing, reason: 'acceptPart not allowed (disputed, released)');
      await _show(tester, DeliveryState(shipment: _onWay, events: _atDoor, partOffer: _offer, actions: const {'resendCode', 'acceptPart'}));
      expect(find.text('What arrived?'), findsOneWidget);
    });

    testWidgets('untick one: "Accept 1 of 2 items", the split, the PIN, then the server call', (tester) async {
      final sent = <(String, int, String)>[];
      var wrong = 0;
      await pumpScreen(tester, Scaffold(body: ListView(children: [
        WhatArrivedCard(agreementId: 'a1', offer: _offer, sellerName: 'Tunde', itemName: 'Lace gown', onWrong: () => wrong++),
      ])), overrides: [
        ..._signedIn,
        acceptPartSubmitProvider.overrideWithValue((id, k, secret) async => sent.add((id, k, secret))),
      ]);
      expect(find.text('Lace gown (1 of 2)'), findsOneWidget);
      expect(find.text('Lace gown (2 of 2)'), findsOneWidget);
      expect(find.byKey(const ValueKey('act:acceptPart')), findsNothing, reason: 'all ticked is a full release, done the usual way');
      await tester.tap(find.byKey(const ValueKey('door-item-1')));
      await settle(tester);
      expect(find.text('Accept 1 of 2 items'), findsOneWidget);
      expect(find.text('Tunde gets ₦10,000 + delivery · ₦10,000 for the missing Lace gown comes back to your bank'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('door-item-0')));
      await settle(tester);
      expect(find.byKey(const ValueKey('act:acceptPart')), findsNothing, reason: 'nothing ticked: refuse or report instead');
      await tester.tap(find.byKey(const ValueKey('door-item-0')));
      await settle(tester);
      await tester.tap(find.byKey(const ValueKey('act:acceptPart')));
      await settle(tester);
      expect(find.text('Enter your Cleer PIN or password to accept 1 of 2 items. This moves money.'), findsOneWidget);
      await tester.enterText(find.byKey(const ValueKey('door-pin')), '4826');
      await tester.tap(find.byKey(const ValueKey('door-pin-submit')));
      await settle(tester);
      expect(sent, [('a1', 1, '4826')]);
      expect(find.text('Done. ₦10,000 is coming back to your bank.'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('door-wrong-item')));
      expect(wrong, 1, reason: '"Wrong or damaged item" goes to the existing report flow');
    });

    testWidgets('a refused PIN keeps the dialog open with the reason, and nothing else is sent', (tester) async {
      var tries = 0;
      await pumpScreen(tester, Scaffold(body: ListView(children: [
        WhatArrivedCard(agreementId: 'a1', offer: const PartOffer(units: 3, itemTotal: 100), sellerName: 'Tunde', itemName: 'Mug', onWrong: () {}),
      ])), overrides: [
        ..._signedIn,
        acceptPartSubmitProvider.overrideWithValue((id, k, secret) async { tries++; throw Exception('That PIN is not right.'); }),
      ]);
      await tester.tap(find.byKey(const ValueKey('door-item-2')));
      await settle(tester);
      // Kobo-exact like the server: ₦100 over 3 mugs, 1 missing gives back ₦33.33 (rounded down), the seller keeps ₦66.67.
      expect(find.text('Tunde gets ₦66.67 · ₦33.33 for the missing Mug comes back to your bank'), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('act:acceptPart')));
      await settle(tester);
      await tester.enterText(find.byKey(const ValueKey('door-pin')), '0000');
      await tester.tap(find.byKey(const ValueKey('door-pin-submit')));
      await settle(tester);
      expect(tries, 1);
      expect(find.byKey(const ValueKey('door-pin')), findsOneWidget);
      expect(find.textContaining('That PIN is not right'), findsOneWidget);
    });

    testWidgets('the face/fingerprint check comes first, as for a full release; cancelling it sends nothing', (tester) async {
      final fingerprint = _Fingerprint(passes: false);
      var tries = 0;
      await pumpScreen(tester, Scaffold(body: ListView(children: [
        WhatArrivedCard(agreementId: 'a1', offer: _offer, sellerName: 'Tunde', itemName: 'Lace gown', onWrong: () {}),
      ])), overrides: [
        ..._signedIn.skip(1),
        biometricServiceProvider.overrideWith((ref) => fingerprint),
        acceptPartSubmitProvider.overrideWithValue((id, k, secret) async => tries++),
      ]);
      await tester.tap(find.byKey(const ValueKey('door-item-1')));
      await settle(tester);
      await tester.tap(find.byKey(const ValueKey('act:acceptPart')));
      await settle(tester);
      expect(fingerprint.asked, 1);
      expect(find.byKey(const ValueKey('door-pin')), findsNothing);
      expect(tries, 0);
    });

    test('split maths matches the server (rounded down for the buyer, the rest to the seller)', () {
      const o = PartOffer(units: 3, itemTotal: 100);
      expect((o.sellerFor(2), o.refundFor(1)), (66.67, 33.33));
      expect((o.sellerFor(1), o.refundFor(2)), (33.34, 66.66));
      expect(o.sellerFor(1) + o.refundFor(2), 100);
    });
  });

  group('refusing the parcel', () {
    testWidgets('only at the door, and the sheet groups the reasons with what each means', (tester) async {
      await _show(tester, DeliveryState(shipment: _onWay, events: [_ev('PICKED_UP', 30)], actions: const {'resendCode', 'refuseParcel'}));
      expect(find.byKey(const ValueKey('act:refuseParcel')), findsNothing);
      await _show(tester, DeliveryState(shipment: _onWay, events: _atDoor, refusalDeliveryFee: 2000, actions: const {'resendCode', 'refuseParcel'}));
      await tester.tap(find.byKey(const ValueKey('act:refuseParcel')));
      await settle(tester);
      expect(find.text('Why are you refusing it?'), findsOneWidget);
      expect(find.text("The seller's fault"), findsOneWidget);
      expect(find.text('My own choice'), findsOneWidget);
      expect(find.text('You get the item price back. The ₦2,000 delivery fee is not refunded: the rider already brought it.'), findsOneWidget);
      for (final r in [...CleerRules.refusalSellerFault, ...CleerRules.refusalBuyerChoice]) {
        expect(find.byKey(ValueKey('refuse:$r')), findsOneWidget);
      }
      expect(tester.widget<FilledButton>(find.descendant(of: find.byKey(const ValueKey('refuse:confirm')), matching: find.byType(FilledButton))).onPressed, isNull,
          reason: 'a reason must be picked');
    });

    testWidgets("the buyer's own choice sends refuseParcel with the reason and says the refund is coming", (tester) async {
      final repo = _Repo((a, p) => a == 'refuseParcel' ? {'ok': true, 'next': 'REFUND', 'reason': p['reason']} : {'ok': true});
      await _show(tester, DeliveryState(shipment: _onWay, events: _atDoor, actions: const {'resendCode', 'refuseParcel'}), repo: repo);
      await tester.tap(find.byKey(const ValueKey('act:refuseParcel')));
      await settle(tester);
      await tester.tap(find.byKey(const ValueKey('refuse:CHANGED_MIND')));
      await settle(tester);
      await tester.tap(find.byKey(const ValueKey('refuse:confirm')));
      await settle(tester);
      expect(repo.calls.where((c) => c.$1 == 'refuseParcel').map((c) => c.$2['reason']), ['CHANGED_MIND']);
      expect(find.text('Refused. Your refund is on its way.'), findsOneWidget);
    });

    test('the reason lists and the 24h rule live in CleerRules', () {
      expect(CleerRules.refusalSellerFault, ['WRONG_ITEM', 'DAMAGED', 'NOT_AS_DESCRIBED', 'LATE']);
      expect(CleerRules.refusalBuyerChoice, ['CHANGED_MIND', 'NOT_HOME', 'NO_REASON']);
      expect(CleerRules.refusalLateAfter, const Duration(hours: 24));
      expect(CleerRules.refusalIsSellerFault('DAMAGED'), isTrue);
      expect(CleerRules.refusalIsSellerFault('CHANGED_MIND'), isFalse);
    });
  });

  group('what the seller sees', () {
    testWidgets('the split line on the deal page, for each side', (tester) async {
      const split = PartSplit(accepted: 1, units: 2, sellerItems: 10000, refund: 10000);
      await pumpScreen(tester, const Scaffold(body: Column(children: [
        PartSplitNote(split: split, isBuyer: false, deliveryFee: 2000),
        PartSplitNote(split: split, isBuyer: true),
      ])));
      expect(find.text('The buyer accepted 1 of 2 items: you get ₦10,000 + delivery. ₦10,000 goes back to the buyer before your payout.'), findsOneWidget);
      expect(find.text('You accepted 1 of 2 items. ₦10,000 is coming back to your bank.'), findsOneWidget);
    });

    testWidgets('"Paid & locked" fills the refusal box only when there is a delivery fee', (tester) async {
      final deal = SampleData.ongoingAgreements.firstWhere((a) => a.id == 'a1');
      await pumpScreen(tester, Scaffold(body: ListView(children: [
        PaidLockedCard(agreement: deal, delivery: DeliveryState(fundedAt: DateTime(2026, 12, 20), refusalDeliveryFee: 2000), onShip: () {}),
      ])), size: const Size(390, 2000));
      expect(find.text('If the buyer refuses delivery: you get the ₦2,000 delivery fee back from their refund, unless the refusal is your fault. The buyer agreed to this before paying.'), findsOneWidget);
      await pumpScreen(tester, Scaffold(body: ListView(children: [
        PaidLockedCard(agreement: deal, delivery: DeliveryState(fundedAt: DateTime(2026, 12, 20)), onShip: () {}),
      ])), size: const Size(390, 2000));
      expect(find.textContaining('If the buyer refuses delivery'), findsNothing);
    });
  });
}
