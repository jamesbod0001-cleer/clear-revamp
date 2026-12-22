import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/delivery/widgets/courier_steps.dart';
import 'package:cleer/ui/security/verify_link/verify_link_screen.dart';
import 'package:cleer/ui/storefront/widgets/buy_delivery_sheet.dart';
import 'package:cleer/ui/trust/complaint_screen.dart';
import 'package:cleer/ui/trust/trust_more_screens.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'screenshots/harness.dart';

CourierQuote _q(String id, double total, double eta) =>
    CourierQuote(provider: id, serviceName: id, price: total, quoteId: id, etaHours: eta);

void main() {
  group('checkout timing', () {
    test('rider today vs courier tomorrow only when the prices split that way', () {
      final fast = _q('rider', 4500, 3), cheap = _q('courier', 2500, 24);
      expect(todayOrTomorrow([fast, cheap]), (fast, cheap));
      // The cheapest is also the fastest: nothing to choose.
      expect(todayOrTomorrow([_q('a', 2000, 3), _q('b', 3000, 24)]), isNull);
      // One price only.
      expect(todayOrTomorrow([fast]), isNull);
      // Both next-day.
      expect(todayOrTomorrow([_q('a', 4000, 20), _q('b', 3000, 30)]), isNull);
    });

    test('the buyer’s choice reads back in words', () {
      expect(deliveryWhenText(const {'asap': true}), 'As soon as possible');
      expect(deliveryWhenText(const {'day': '2026-12-22', 'slot': 'AFTERNOON'}), 'Tue 22 Dec, 12–4pm');
      expect(deliverySlots().map((s) => s.$1), ['MORNING', 'AFTERNOON', 'EVENING']);
    });
  });

  group('verify a link', () {
    test('a link Cleer did not make: no record, don’t pay', () {
      expect(verifyRows(LinkCheck.notCleer, const {}), [(tr.ckxRowCleerRecord, tr.ckxRowNone), (tr.ckxRowAdvice, tr.ckxRowDontPay)]);
      expect(verifyRows(LinkCheck.notFound, const {}), isEmpty);
    });

    test('a genuine link: creator (first name and initial), status, locked to (masked)', () {
      final rows = verifyRows(LinkCheck.genuine, const {'creator': 'Ngozi O.', 'creatorVerified': true, 'stage': 'AWAITING_PAYMENT', 'lockedToMasked': '•••• 4410'});
      expect(rows, contains((tr.ckxRowCreatedBy, tr.ckxIdVerified('Ngozi O.'))));
      expect(rows, contains((tr.ckxRowStatus, tr.ckxStagePay)));
      expect(rows, contains((tr.ckxRowLockedTo, '•••• 4410')));
    });

    test('Open safely only goes to Cleer’s own pages', () {
      expect(inAppPath('https://${AppConfig.publicHost}/a/K7P2QX'), '/a/K7P2QX');
      expect(inAppPath('${AppConfig.publicHost}/p/shop/bag'), '/p/shop/bag');
      expect(inAppPath('https://cleer-ng.com/a/K7P2QX'), isNull);
      expect(inAppPath('https://${AppConfig.publicHost}/admin'), isNull);
      expect(verifySamples(), hasLength(3));
    });
  });

  test('the complaint ladder has five steps, ending with the regulators', () {
    final ladder = complaintLadder();
    expect(ladder.map((s) => s.$1), [tr.ckxLadderSupport, tr.ckxLadderDisputes, tr.ckxLadderOfficer, tr.ckxLadderCbn, tr.ckxLadderFccpc]);
  });

  group('Cleer in numbers', () {
    const numbers = {
      'completedDeals': 120, 'paidOut': 500000, 'heldNow': 20000, 'openDeals': 4, 'people': 300, 'openDisputes': 1, 'paidDeals': 200,
      'month': {'from': '2026-12-01', 'dealsStarted': 30, 'paidIn': 90000, 'newPeople': 12, 'paidDeals': 20},
      'disputes': {
        'allTime': {'opened': 10, 'decided': 8, 'buyerPct': 50, 'sellerPct': 38, 'splitPct': 13, 'medianDecisionHours': 30.5},
        'month': {'opened': 2, 'decided': 0, 'buyerPct': null, 'sellerPct': null, 'splitPct': null, 'medianDecisionHours': null},
      },
    };

    test('dispute split comes from decided disputes only', () {
      final all = disputeSplit(numbers, month: false)!;
      expect((all.buyerPct, all.sellerPct, all.splitPct, all.decided), (50, 38, 13, 8));
      expect(all.ratePct, 5.0);
      expect(all.medianHours, 30.5);
      // Nothing decided this month: no card rather than empty shares.
      expect(disputeSplit(numbers, month: true), isNull);
      expect(disputeSplit(const {'completedDeals': 1}, month: false), isNull);
    });

    testWidgets('This month / All time tabs', (tester) async {
      await pumpScreen(tester, const CleerNumbersScreen(), overrides: [cleerNumbersProvider.overrideWith((ref) async => Map<String, dynamic>.from(numbers))]);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('numbers-tabs')), findsOneWidget);
      expect(find.byKey(const Key('numbers-disputes')), findsOneWidget);
      expect(find.text('120'), findsOneWidget);
      await tester.tap(find.text(tr.ckxThisMonth));
      await tester.pumpAndSettle();
      expect(find.text('30'), findsOneWidget);
      expect(find.text(tr.ckxDealsStarted), findsOneWidget);
      expect(find.byKey(const Key('numbers-disputes')), findsNothing);
    });
  });

  group('seller dispatch safety', () {
    const ship = Shipment(id: 's1', agreementId: 'a1', method: DeliveryMethod.rider, status: ShipmentStatus.booked, riderName: 'Musa');
    final packed = [DeliveryEvent(id: 'e1', type: 'PACKING_PHOTO', source: 'SELLER', occurredAt: DateTime(2026, 12, 20))];

    testWidgets('"This is not my rider" while the rider comes; no call button without the bridge', (tester) async {
      var tapped = 0;
      await pumpScreen(tester, Material(child: RiderStepsCard(shipment: ship, events: packed, onNotMyRider: () => tapped++)));
      await tester.tap(find.byKey(const ValueKey('notMyRider')));
      expect(tapped, 1);
      expect(find.byKey(const ValueKey('callRiderBridge')), findsNothing);
    });

    testWidgets('once stopped, the card says so and the button goes', (tester) async {
      final events = [...packed, DeliveryEvent(id: 'e2', type: 'ISSUE', source: 'SELLER', occurredAt: DateTime(2026, 12, 20, 1), note: wrongRiderNote)];
      await pumpScreen(tester, Material(child: RiderStepsCard(shipment: ship, events: events, onNotMyRider: () {})));
      expect(find.byKey(const ValueKey('pickupStopped')), findsOneWidget);
      expect(find.byKey(const ValueKey('notMyRider')), findsNothing);
    });
  });
}
