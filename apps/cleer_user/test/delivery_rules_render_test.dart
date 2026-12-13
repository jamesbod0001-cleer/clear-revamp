import 'dart:convert';
import 'dart:io';

import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/ui/delivery/widgets/delivery_screen.dart';
import 'package:cleer_core/models/v5/v5_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'screenshots/details_test.dart' show guestOverrides;
import 'screenshots/harness.dart';

/// What the server allows, per kind, stage and role. Generated from amplify/functions/shared/delivery-rules.ts, and the
/// backend tests fail while it is out of date, so these tests always run against the server's real rules.
final _rules = jsonDecode(File('../../packages/cleer_core/test/fixtures/delivery_rules.json').readAsStringSync()) as Map<String, dynamic>;
Set<String> serverActions(String kind, String status, String role) => {...List<String>.from(_rules['allowed']['$kind/$status/$role'] as List)};

class _Delivery extends AgreementDelivery {
  _Delivery(this.value);
  final DeliveryState value;
  @override
  Future<DeliveryState> build(String agreementId) async => value;
}

const _kinds = {
  'MEETUP': DeliveryKind.meetup, 'RIDER': DeliveryKind.rider, 'COURIER_BOOKED': DeliveryKind.courierBooked,
  'COURIER_PRACTICE': DeliveryKind.courierPractice, 'OWN_WAYBILL': DeliveryKind.ownWaybill, 'BUS': DeliveryKind.bus,
};
const _statuses = {
  'CREATED': ShipmentStatus.created, 'BOOKED': ShipmentStatus.booked, 'PICKED_UP': ShipmentStatus.pickedUp, 'IN_TRANSIT': ShipmentStatus.inTransit,
  'AT_PARK': ShipmentStatus.atPark, 'OUT_FOR_DELIVERY': ShipmentStatus.outForDelivery, 'DELIVERED': ShipmentStatus.delivered,
  'RETURNING': ShipmentStatus.returning,
};

Shipment _shipment(String kind, String status) {
  final (method, provider) = switch (kind) {
    'MEETUP' => (DeliveryMethod.meetup, null), 'RIDER' => (DeliveryMethod.rider, null), 'BUS' => (DeliveryMethod.bus, null),
    'COURIER_BOOKED' => (DeliveryMethod.courier, 'fez'), 'COURIER_PRACTICE' => (DeliveryMethod.courier, 'mock'), _ => (DeliveryMethod.courier, 'GIG'),
  };
  return Shipment(
    id: 's', agreementId: 'a1', method: method, status: _statuses[status]!, kind: _kinds[kind], provider: provider,
    externalTracking: kind == 'OWN_WAYBILL', destinationCountry: kind == 'OWN_WAYBILL' ? 'NG' : null,
    waybillNumber: kind == 'OWN_WAYBILL' || kind == 'BUS' ? 'W-1' : null, riderName: kind == 'RIDER' ? 'Musa' : null, riderPhone: kind == 'RIDER' ? '+2348035551234' : null,
    busCompany: kind == 'BUS' ? 'GUO' : null, destinationPark: kind == 'BUS' ? 'Utako Park' : null,
    meetupPlace: kind == 'MEETUP' ? const Place(name: 'Ikeja City Mall') : null, meetupAt: kind == 'MEETUP' ? DateTime(2026, 12, 30, 16) : null,
  );
}

Set<String> _stepsOnScreen() => {
      for (final e in find.byWidgetPredicate((w) => w.key is ValueKey<String> && (w.key as ValueKey<String>).value.startsWith('act:')).evaluate())
        (e.widget.key as ValueKey<String>).value.split(':')[1],
    };

/// Steps the screen offers. Every one is tagged with the step it runs (ValueKey('act:<step>')). Steps for when
/// something has gone wrong (not arrived, report a problem) sit one tap away, behind the "Something wrong?" link, so
/// that sheet is opened and counted too.
Future<Set<String>> _visibleSteps(WidgetTester tester) async {
  final steps = _stepsOnScreen();
  final wrong = find.byKey(const ValueKey('somethingWrong'));
  if (wrong.evaluate().isNotEmpty) {
    await tester.ensureVisible(wrong);
    await tester.tap(wrong);
    await tester.pumpAndSettle();
    steps.addAll(_stepsOnScreen());
  }
  return steps;
}

/// Steps that must have a button wherever the server allows them, so a step can't silently disappear from the app.
const _mustShow = {
  'SELLER': {'confirmCode', 'markPickedUp', 'callRider', 'cancel', 'reportIssue', 'practiceStep'},
  'BUYER': {'notArrived', 'busArrived', 'reportIssue', 'meetupCheckin', 'meetupLate', 'cancel', 'practiceStep'},
};

void main() {
  for (final kind in _kinds.keys) {
    for (final status in _statuses.keys) {
      for (final role in ['SELLER', 'BUYER']) {
        final allowed = serverActions(kind, status, role);
        // Stages a kind never reaches have no open delivery (only looking and pricing are allowed): nothing to draw.
        if (!allowed.contains('reportIssue')) continue;
        testWidgets('$kind $status $role: the screen offers only what the server allows', (tester) async {
          final state = DeliveryState(shipment: _shipment(kind, status), actions: allowed, courierName: kind == 'COURIER_BOOKED' ? 'Fez Delivery' : null, agreementStatus: 'IN_PROGRESS');
          await pumpScreen(tester, DeliveryScreen(agreementId: 'a1', asStaff: role == 'SELLER'), size: const Size(390, 2600), overrides: [
            ...guestOverrides,
            agreementDeliveryProvider('a1').overrideWith(() => _Delivery(state)),
          ]);
          final visible = await _visibleSteps(tester);
          expect(visible.difference(allowed), isEmpty, reason: 'buttons the server would refuse');
          final missing = allowed.intersection(_mustShow[role]!).difference(visible)
            // A buyer checks the item before the meetup code is shown, so the code card waits for the checklist.
            ..remove(kind == 'MEETUP' ? 'resendCode' : '');
          expect(missing, isEmpty, reason: 'allowed steps with no button');
          if (!_kinds[kind]!.usesHandoverCode) {
            for (final text in ['Your delivery code', 'Enter buyer’s delivery code', 'Have your code ready. Check the item before you share it.', 'Handed over with your code']) {
              expect(find.text(text), findsNothing, reason: '$text shown where no code exists');
            }
          }
          expect(tester.takeException(), isNull);
        });
      }
    }
  }

  test('the app knows every kind and status the server sends', () {
    expect(List<String>.from(_rules['kinds'] as List).map(deliveryKindFrom).where((k) => k == DeliveryKind.unknown).length, 1, reason: 'only UNKNOWN maps to unknown');
    for (final s in List<String>.from(_rules['statuses'] as List)) {
      expect(shipmentStatusFrom(s).name.toUpperCase().replaceAll('_', ''), s.replaceAll('_', ''), reason: s);
    }
    expect({for (final k in DeliveryKind.values) if (k.usesHandoverCode) k}, {for (final k in List<String>.from(_rules['usesHandoverCode'] as List)) deliveryKindFrom(k)});
  });
}
