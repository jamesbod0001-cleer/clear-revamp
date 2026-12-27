import 'package:cleer/domain/providers/v5/v5_providers.dart';
import '../delivery_rules_render_test.dart' show serverActions;
import 'package:cleer/ui/delivery/widgets/delivery_screen.dart';
import 'package:cleer_core/models/v5/v5_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'details_test.dart' show guestOverrides;
import 'harness.dart';

class _Delivery extends AgreementDelivery {
  _Delivery(this.value);
  final DeliveryState value;
  @override
  Future<DeliveryState> build(String agreementId) async => value;
}

DeliveryEvent _event(String type, String source) => DeliveryEvent(id: type, type: type, source: source, occurredAt: DateTime(2026, 10, 30, 10));

void main() {
  testWidgets('buyer meetup: details, actions and inspection before the code', (tester) async {
    final shipment = Shipment(
      id: 's', agreementId: 'a1', method: DeliveryMethod.meetup, status: ShipmentStatus.booked,
      meetupPlace: const Place(name: 'Ikeja City Mall, main entrance', kind: 'MALL'), meetupAt: DateTime(2026, 10, 30, 16), meetupWaitMinutes: 30,
    );
    await pumpScreen(tester, const DeliveryScreen(agreementId: 'a1'), size: const Size(390, 2000), overrides: [
      ...guestOverrides,
      agreementDeliveryProvider('a1').overrideWith(() => _Delivery(DeliveryState(shipment: shipment, actions: serverActions('MEETUP', 'BOOKED', 'BUYER'), events: [_event('MEETUP_SET', 'BUYER_APP'), _event('MEETUP_CHECKIN', 'SELLER_APP')]))),
    ]);
    expect(find.text('In-person meetup'), findsOneWidget);
    expect(find.text('Ikeja City Mall, main entrance · waits up to 30 min'), findsOneWidget);
    for (final label in ['Check in when you arrive', 'Directions', 'Add to calendar', 'Message', 'Reschedule', '+10 min', 'I’m here', 'Check it before you hand over the code', 'All good · show code', 'Problem']) {
      expect(find.text(label), findsWidgets, reason: label);
    }
    expect(find.text('Your delivery code'), findsNothing, reason: 'the code is shown only after the checks');
    await settleArt(tester);
    await snap(tester, 'track_meetup');
    expect(tester.takeException(), isNull);
  });

  testWidgets('buyer bus parcel at the park: collect or report, no code', (tester) async {
    const shipment = Shipment(
      id: 's', agreementId: 'a1', method: DeliveryMethod.bus, status: ShipmentStatus.atPark,
      busCompany: 'GUO', originPark: 'Jibowu Park', destinationPark: 'Utako Park', waybillNumber: 'W-123', busPlate: 'LSR-482-XA', busAgentPhone: '+2348035551234',
    );
    await pumpScreen(tester, const DeliveryScreen(agreementId: 'a1'), size: const Size(390, 1500), overrides: [
      ...guestOverrides,
      agreementDeliveryProvider('a1').overrideWith(() => _Delivery(DeliveryState(shipment: shipment, actions: serverActions('BUS', 'AT_PARK', 'BUYER'), events: [_event('DEPARTED', 'SELLER_APP')]))),
    ]);
    expect(find.text('At Utako Park · check it before you leave'), findsOneWidget);
    expect(find.text('GUO · Jibowu Park → Utako Park'), findsOneWidget, reason: 'who is carrying it is named once, above the title');
    // At the park the parcel has arrived, so "not arrived yet" is not offered (the server refuses it there).
    expect(find.text('Not arrived yet'), findsNothing);
    expect(find.text('Call agent'), findsOneWidget);
    expect(find.text('Collected · it’s fine'), findsOneWidget);
    expect(find.text('Problem with it'), findsOneWidget);
    expect(find.text('Your delivery code'), findsNothing);
    await settleArt(tester);
    await snap(tester, 'track_bus');
    expect(tester.takeException(), isNull);
  });
}
