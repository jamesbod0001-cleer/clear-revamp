import 'package:cleer/domain/services/biometric_service.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:local_auth/local_auth.dart';
import 'dart:async';

import 'package:cleer/domain/providers/agreement/agreement_provider.dart';
import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/providers/guest/sample_data.dart';
import 'package:cleer/domain/providers/network/network_provider.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/ui/delivery/widgets/delivery_notices.dart';
import 'package:cleer/ui/delivery/widgets/delivery_screen.dart';
import 'package:cleer/ui/delivery/widgets/mark_as_shipped_view.dart';
import 'package:cleer_api/cleer_api.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:result_dart/result_dart.dart';

import 'screenshots/harness.dart';

// The owner's tap-through of delivery: each test follows the person's path on the delivery screen and checks what they
// are shown and what reaches the server. In these tests the guest is the buyer; asStaff draws the seller's side.

class _Delivery extends AgreementDelivery {
  _Delivery(this.value);
  final DeliveryState value;
  @override
  Future<DeliveryState> build(String agreementId) async => value;
}

/// Records each step asked of the server and answers with [reply].
/// A phone with no fingerprint or face sensor, so a release goes straight to the password.
class _NoFingerprint extends BiometricService {
  _NoFingerprint() : super(LocalAuthentication(), const FlutterSecureStorage());
  @override
  Future<bool> isAvailable() async => false;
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

/// Signed in as the sample buyer of deal a1, so steps really reach the (recorded) server instead of a sign-in prompt.
final guestOverrides = [
  guestModeProvider.overrideWith(_GuestOff.new),
  userProfileProvider.overrideWith(_Me.new),
  agreementDetailsProvider('a1').overrideWith(_Deal.new),
  connectionStatusProvider.overrideWith((ref) => Stream.value(AppConnectionStatus.connected)),
];

Future<void> _show(WidgetTester tester, DeliveryState st, {bool seller = false, _Repo? repo, String name = ''}) async {
  // A fresh app each time: provider overrides can't change inside one that is already running.
  await tester.pumpWidget(const SizedBox());
  await pumpScreen(tester, DeliveryScreen(agreementId: 'a1', asStaff: seller), size: const Size(390, 2400), overrides: [
    ...guestOverrides,
    agreementDeliveryProvider('a1').overrideWith(() => _Delivery(st)),
    if (repo != null) deliveryRepositoryProvider.overrideWithValue(repo),
    biometricServiceProvider.overrideWith((ref) => _NoFingerprint()),
  ]);
  await settle(tester);
  if (name.isNotEmpty) await snap(tester, name);
}

DeliveryEvent _ev(String type, int minutesAgo) => DeliveryEvent(id: '$type$minutesAgo', type: type, source: 'RIDER_WEB', occurredAt: DateTime.now().subtract(Duration(minutes: minutesAgo)));

Shipment _riderAt(ShipmentStatus status) => Shipment(id: 's', agreementId: 'a1', method: DeliveryMethod.rider, kind: DeliveryKind.rider, status: status, riderName: 'Musa Bello', riderPhone: '+2348035551234');
final _rider = _riderAt(ShipmentStatus.booked);

void main() {
  testWidgets('a courier booking under review: both sides see it is being checked, nobody is offered a form or a meetup', (tester) async {
    await _show(tester, const DeliveryState(bookingPending: true, actions: {}), name: 'booking_pending_buyer');
    expect(find.text('Cleer is checking the courier booking'), findsOneWidget);
    expect(find.textContaining('hasn’t chosen how to deliver'), findsNothing);
    expect(find.text('Set up a meetup'), findsNothing);
    await _show(tester, const DeliveryState(bookingPending: true, actions: {}), seller: true);
    expect(find.text('Cleer is checking the courier booking'), findsOneWidget);
    expect(find.textContaining('Don’t book again'), findsOneWidget);
    expect(find.byType(MarkAsShippedView), findsNothing);
  });

  testWidgets('the buyer is offered a meetup only when the server allows one', (tester) async {
    await _show(tester, const DeliveryState(actions: {}, agreementStatus: 'DISPUTED'));
    expect(find.text('Set up a meetup'), findsNothing);
    await _show(tester, const DeliveryState(actions: {'setMeetup', 'assignRider'}, agreementStatus: 'FUNDED'));
    expect(find.text('Set up a meetup'), findsOneWidget);
  });

  testWidgets('the seller sees the rider pickup code until pickup, to show the rider', (tester) async {
    await _show(tester, DeliveryState(shipment: _rider, pickupCode: '4821', actions: const {'callRider', 'reportIssue'}), seller: true, name: 'rider_pickup_code_seller');
    expect(find.text('Show Musa this code'), findsOneWidget);
    for (final d in ['4', '8', '2', '1']) {
      expect(find.text(d), findsOneWidget);
    }
    expect(find.textContaining('Musa types it on their phone to confirm pickup'), findsOneWidget);
    await _show(tester, DeliveryState(shipment: _rider, actions: const {'resendCode', 'reportIssue'}));
    expect(find.byKey(const ValueKey('riderPickupCode')), findsNothing, reason: 'never on the buyer’s screen');
  });

  testWidgets('“Text me my code” texts and shows the same code; the card refreshes, and an expired code says so', (tester) async {
    var expires = DateTime.now().add(const Duration(hours: 70));
    final repo = _Repo((a, p) => {'handoverCode': '305918', 'expiresAt': expires.toIso8601String(), if (p['sms'] == true) 'texted': true});
    await _show(tester, DeliveryState(shipment: _riderAt(ShipmentStatus.pickedUp), actions: const {'resendCode', 'reportIssue', 'buyerConfirm', 'notArrived'}), repo: repo);
    await tester.tap(find.byKey(const ValueKey('act:resendCode:sms')));
    await settle(tester);
    expect(repo.calls.last.$1, 'resendCode');
    expect(repo.calls.last.$2, {'sms': true});
    for (final d in ['3', '0', '5', '9', '1', '8']) {
      expect(find.text(d), findsOneWidget, reason: 'the texted code is the one on screen');
    }
    expect(find.textContaining('stays the same until it expires'), findsOneWidget);
    await snap(tester, 'handover_code_shown');
    // Expired: tapping the card shows it has expired (the server gives a new one on the next tap).
    expires = DateTime.now().subtract(const Duration(minutes: 1));
    await tester.tap(find.text('Your delivery code'));
    await settle(tester);
    expect(repo.calls.last.$1, 'resendCode');
    expect(find.text('This code has expired. Tap for a new one.'), findsOneWidget);
  });

  testWidgets('“I received it” while the money is held safely says it waits for a check, not that it is on its way', (tester) async {
    final repo = _Repo((a, p) => a == 'buyerConfirm' ? {'ok': true, 'held': true} : {'ok': true});
    final courier = Shipment(id: 's', agreementId: 'a1', method: DeliveryMethod.courier, kind: DeliveryKind.courierBooked, status: ShipmentStatus.delivered, provider: 'fez');
    await _show(tester, DeliveryState(shipment: courier, courierName: 'Fez Delivery', actions: {'buyerConfirm', 'reportIssue'}), repo: repo);
    await tester.tap(find.text('I received it. Release money'));
    await settle(tester);
    await tester.tap(find.byType(CheckboxListTile));
    await settle(tester);
    await tester.tap(find.text('Release money'));
    await settle(tester);
    // It sends the money, so it asks for the password first, and the server gets it to check.
    expect(repo.calls.where((c) => c.$1 == 'buyerConfirm'), isEmpty);
    await tester.enterText(find.byKey(const ValueKey('releasePassword')), 'secret-pass');
    await tester.tap(find.descendant(of: find.byType(AlertDialog), matching: find.byType(FilledButton)));
    await settle(tester);
    expect(repo.calls.last.$1, 'buyerConfirm');
    expect(repo.calls.last.$2['password'], 'secret-pass');
    expect(find.textContaining('The money is with Cleer for a quick check'), findsOneWidget);
    expect(find.text('Thanks! Funds are on the way to the seller.'), findsNothing);
  });

  testWidgets('a confirmed delivery on hold does not say the money was released', (tester) async {
    final done = Shipment(id: 's', agreementId: 'a1', method: DeliveryMethod.courier, kind: DeliveryKind.courierBooked, status: ShipmentStatus.confirmed, provider: 'fez');
    await _show(tester, DeliveryState(shipment: done, releaseHeld: true, actions: {}));
    expect(find.textContaining('Funds released to the seller'), findsNothing);
    expect(find.textContaining('quick check before it goes to the seller'), findsWidgets);
  });

  testWidgets('the buyer can cancel a meetup they set up, after confirming', (tester) async {
    final repo = _Repo();
    final meetup = Shipment(id: 's', agreementId: 'a1', method: DeliveryMethod.meetup, kind: DeliveryKind.meetup, status: ShipmentStatus.booked, meetupPlace: const Place(name: 'Ikeja City Mall'), meetupAt: DateTime.now().add(const Duration(days: 1)));
    await _show(tester, DeliveryState(shipment: meetup, actions: const {'cancel', 'meetupCheckin', 'meetupLate', 'meetupChecklist', 'setMeetup', 'reportIssue', 'meetupLeave', 'meetupNoShow'}), repo: repo);
    await tester.ensureVisible(find.text('Cancel meetup'));
    await tester.tap(find.text('Cancel meetup'));
    await settle(tester);
    expect(find.text('Cancel the meetup?'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('confirmCancel')));
    await settle(tester);
    expect(repo.calls.single.$1, 'cancel');
    expect(find.text('Meetup cancelled. Your money stays held.'), findsOneWidget);
  });

  testWidgets('shop staff at a meetup are not offered the seller’s or buyer’s own steps', (tester) async {
    final meetup = Shipment(id: 's', agreementId: 'a1', method: DeliveryMethod.meetup, kind: DeliveryKind.meetup, status: ShipmentStatus.booked, meetupPlace: const Place(name: 'Ikeja City Mall'), meetupAt: DateTime.now().subtract(const Duration(hours: 2)));
    await _show(tester, DeliveryState(shipment: meetup, actions: const {'meetupCheckin', 'meetupLate', 'confirmCode'}), seller: true);
    expect(find.byKey(const ValueKey('act:meetupCheckin')), findsOneWidget);
    for (final step in ['proposeMeetupChange', 'meetupNoShow', 'meetupLeave']) {
      expect(find.byKey(ValueKey('act:$step')), findsNothing, reason: '$step is refused for staff');
    }
  });

  testWidgets('after a rider brings the parcel back, each side is told what happened and what comes next', (tester) async {
    final back = _riderAt(ShipmentStatus.returned);
    await _show(tester, DeliveryState(shipment: back, actions: const {'setMeetup'}), name: 'returned_buyer');
    expect(find.textContaining('The rider couldn’t deliver, so the parcel is back with'), findsOneWidget);
    expect(find.textContaining('hasn’t chosen how to deliver'), findsNothing);
    await _show(tester, DeliveryState(shipment: back, actions: const {'assignRider', 'bookCourier', 'registerBus'}), seller: true, repo: _Repo(), name: 'returned_seller');
    expect(find.byKey(const ValueKey('lastDeliveryNotice')), findsOneWidget);
    expect(find.textContaining('the parcel is back with you'), findsOneWidget);
  });

  testWidgets('after a courier fails, the seller is told it is coming back before the form', (tester) async {
    final failed = Shipment(id: 's', agreementId: 'a1', method: DeliveryMethod.courier, kind: DeliveryKind.courierBooked, status: ShipmentStatus.failed, provider: 'fez');
    await _show(tester, DeliveryState(shipment: failed, courierName: 'Fez Delivery', actions: {'bookCourier'}), seller: true, repo: _Repo());
    expect(find.textContaining('Fez Delivery couldn’t deliver. It’s coming back to you.'), findsOneWidget);
    await _show(tester, DeliveryState(shipment: failed, courierName: 'Fez Delivery', events: [_ev('RETURNED', 1)], actions: const {}), seller: true, repo: _Repo());
    expect(find.textContaining('Fez Delivery couldn’t deliver, so the parcel is back with you'), findsOneWidget);
  });

  testWidgets('“Ask Cleer to cancel” becomes “Request sent” once asked', (tester) async {
    final booked = Shipment(id: 's', agreementId: 'a1', method: DeliveryMethod.courier, kind: DeliveryKind.courierBooked, status: ShipmentStatus.booked, provider: 'fez');
    await _show(tester, DeliveryState(shipment: booked, courierName: 'Fez Delivery', actions: {'askCancelCourier', 'reportIssue'}), seller: true);
    expect(find.byKey(const ValueKey('act:askCancelCourier')), findsOneWidget);
    await _show(tester, DeliveryState(shipment: booked, courierName: 'Fez Delivery', cancelRequested: true, actions: {'reportIssue'}), seller: true);
    expect(find.byKey(const ValueKey('act:askCancelCourier')), findsNothing);
    expect(find.textContaining('Request sent'), findsOneWidget);
  });

  testWidgets('the “rider is at your door” card waits until the rider says they are at the gate', (tester) async {
    final onWay = _riderAt(ShipmentStatus.outForDelivery);
    await _show(tester, DeliveryState(shipment: onWay, events: [_ev('PICKED_UP', 30)], actions: const {'resendCode', 'reportIssue'}));
    expect(find.text('Rider is at your door'), findsNothing);
    await _show(tester, DeliveryState(shipment: onWay, events: [_ev('PICKED_UP', 30), _ev('AT_DOOR', 1)], actions: const {'resendCode', 'reportIssue'}));
    expect(find.text('Rider is at your door'), findsOneWidget);
  });

  testWidgets('“I’ve booked already” shows the seller where to send it, with state, phone and who to ask for', (tester) async {
    final repo = _Repo((a, p) => a == 'ownCourierAddress'
        ? {'buyerAddress': {'name': 'Chioma Obi', 'address': '4 Admiralty Way, Lekki', 'state': 'Lagos', 'phone': '+2348031112222', 'contactName': 'Gate man Sule'}}
        : {'ok': true});
    await pumpScreen(tester, const Scaffold(body: SafeArea(child: MarkAsShippedView(agreementId: 'a1', amount: 25000))), size: const Size(390, 1800), overrides: [
      ...guestOverrides,
      deliveryRepositoryProvider.overrideWithValue(repo),
      agreementDeliveryProvider('a1').overrideWith(() => _Delivery(const DeliveryState(addressHeld: true, actions: {'attachDomesticTracking', 'ownCourierAddress'}))),
    ]);
    await settle(tester);
    expect(repo.calls.where((c) => c.$1 == 'ownCourierAddress'), isEmpty, reason: 'not before the seller says they use their own courier');
    await tester.tap(find.text('I’ve booked already'));
    await settle(tester);
    expect(repo.calls.where((c) => c.$1 == 'ownCourierAddress').length, 1);
    final card = find.byKey(const ValueKey('ownCourierAddress'));
    expect(card, findsOneWidget);
    final text = (tester.widget<SelectableText>(find.descendant(of: card, matching: find.byType(SelectableText)))).data!;
    expect(text, contains('4 Admiralty Way, Lekki'));
    expect(text, contains('Lagos'));
    expect(text, contains('+2348031112222'));
    expect(text, contains('Contact: Gate man Sule'));
    await snap(tester, 'own_courier_address');
  });

  testWidgets('shop staff are not asked for an address Cleer holds', (tester) async {
    await pumpScreen(tester, const Scaffold(body: SafeArea(child: MarkAsShippedView(agreementId: 'a1', amount: 0, asStaff: true))), size: const Size(390, 1800), overrides: [
      ...guestOverrides,
      deliveryRepositoryProvider.overrideWithValue(_Repo()),
      agreementDeliveryProvider('a1').overrideWith(() => _Delivery(const DeliveryState(addressHeld: true, paidDeliveryFee: 0, actions: {'quotes', 'bookCourier'}))),
    ]);
    await settle(tester);
    expect(find.text('Buyer’s delivery address'), findsNothing);
    expect(find.text('The courier goes to the address the buyer gave. You don\'t need to enter it.'), findsOneWidget);
  });

  test('a delivery that could not be added while accepting is said plainly, with what to do', () {
    final text = showAcceptDeliveryProblem(courierFailure: const DataFailure.unknown(message: 'These prices have expired'));
    expect(text, contains('your courier price wasn’t added: These prices have expired.'));
    expect(text, contains('Add courier delivery'));
    expect(showAcceptDeliveryProblem(), isEmpty);
  });
}
