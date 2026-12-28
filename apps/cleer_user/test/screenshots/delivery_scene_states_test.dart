// Every delivery state, for the buyer and the seller, on a small phone (360 wide), at normal and large text: the
// Delivery page opens with no layout errors, and the picture at the top of its white card follows the status. Frames
// land in build/shots (or $SHOTS) as dstate_<kind>_<role>_<text>_<status>.png, with the card's place on each line of
// dstate_cards.txt.
import 'dart:io';

import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/ui/delivery/widgets/delivery_scene.dart';
import 'package:cleer/ui/delivery/widgets/delivery_screen.dart';
import 'package:cleer_core/models/v5/v5_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import '../delivery_rules_render_test.dart' show serverActions;
import 'details_test.dart' show guestOverrides;
import 'harness.dart';

class _Delivery extends AgreementDelivery {
  _Delivery(this.value);
  final DeliveryState value;
  @override
  Future<DeliveryState> build(String agreementId) async => value;
}

const _kinds = {
  'MEETUP': DeliveryKind.meetup,
  'RIDER': DeliveryKind.rider,
  'COURIER_BOOKED': DeliveryKind.courierBooked,
  'COURIER_PRACTICE': DeliveryKind.courierPractice,
  'OWN_WAYBILL': DeliveryKind.ownWaybill,
  'BUS': DeliveryKind.bus,
};

String _serverName(ShipmentStatus s) => s.name.replaceAllMapped(RegExp('[A-Z]'), (m) => '_${m[0]}').toUpperCase();

/// What the server allows here, or nothing for a stage its rules do not list (the delivery is over).
Set<String> _allowed(String kind, ShipmentStatus status, String role) {
  try {
    return serverActions(kind, _serverName(status), role);
  } catch (_) {
    return const {};
  }
}

Shipment _shipment(String kind, ShipmentStatus status) {
  final (method, provider) = switch (kind) {
    'MEETUP' => (DeliveryMethod.meetup, null),
    'RIDER' => (DeliveryMethod.rider, null),
    'BUS' => (DeliveryMethod.bus, null),
    'COURIER_BOOKED' => (DeliveryMethod.courier, 'fez'),
    'COURIER_PRACTICE' => (DeliveryMethod.courier, 'mock'),
    _ => (DeliveryMethod.courier, 'GIG'),
  };
  return Shipment(
    id: 's-$kind', agreementId: 'a1', method: method, status: status, kind: _kinds[kind], provider: provider,
    externalTracking: kind == 'OWN_WAYBILL', destinationCountry: kind == 'OWN_WAYBILL' ? 'NG' : null,
    waybillNumber: kind == 'OWN_WAYBILL' || kind == 'BUS' ? 'W-1' : null, riderName: kind == 'RIDER' ? 'Musa' : null, riderPhone: kind == 'RIDER' ? '+2348035551234' : null,
    busCompany: kind == 'BUS' ? 'GUO' : null, originPark: kind == 'BUS' ? 'Jibowu Park' : null, destinationPark: kind == 'BUS' ? 'Utako Park' : null,
    meetupPlace: kind == 'MEETUP' ? const Place(name: 'Ikeja City Mall') : null, meetupAt: kind == 'MEETUP' ? DateTime(2026, 12, 30, 16) : null,
  );
}

/// Every status, and a confirmed delivery whose money is held for Cleer's check.
final _states = [for (final s in ShipmentStatus.values) (s, false), (ShipmentStatus.confirmed, true)];

void main() {
  final cards = File('${Platform.environment['SHOTS'] ?? 'build/shots'}/dstate_cards.txt');
  setUpAll(() {
    cards.parent.createSync(recursive: true);
    if (cards.existsSync()) cards.deleteSync();
  });
  for (final kind in _kinds.keys) {
    for (final role in ['BUYER', 'SELLER']) {
      for (final (text, scale) in [('normal', 1.0), ('large', 2.0)]) {
        testWidgets('$kind $role, 360 wide, $text text: every state', (tester) async {
          for (final (status, held) in _states) {
            final name = 'dstate_${kind.toLowerCase()}_${role.toLowerCase()}_${text}_${status.name}${held ? '_held' : ''}';
            final state = DeliveryState(
              shipment: _shipment(kind, status), actions: _allowed(kind, status, role), releaseHeld: held,
              courierName: kind == 'COURIER_BOOKED' ? 'Fez Delivery' : null, agreementStatus: 'IN_PROGRESS',
            );
            await tester.pumpWidget(const SizedBox());
            await pumpScreen(
              tester,
              Builder(
                builder: (context) => MediaQuery(
                  data: MediaQuery.of(context).copyWith(textScaler: TextScaler.linear(scale)),
                  child: DeliveryScreen(agreementId: 'a1', asStaff: role == 'SELLER'),
                ),
              ),
              size: const Size(360, 2600),
              overrides: [...guestOverrides, agreementDeliveryProvider('a1').overrideWith(() => _Delivery(state))],
            );
            await settleArt(tester);
            expect(tester.takeException(), isNull, reason: '$name: no layout errors');
            final card = find.byKey(const ValueKey('trackHero'));
            final scene = find.byType(DeliveryScene);
            if (card.evaluate().isNotEmpty) {
              // The picture is the first thing in the card, for every kind this app knows.
              expect(scene, findsOneWidget, reason: name);
              final picture = deliveryPictureFor(status, _kinds[kind]!, releaseHeld: held);
              expect(tester.widget<DeliveryScene>(scene).status, status, reason: name);
              final r = tester.getRect(card);
              cards.writeAsStringSync('$name ${r.left} ${r.top} ${r.right} ${r.bottom} ${picture?.name}\n', mode: FileMode.append);
            } else {
              cards.writeAsStringSync('$name - - - - ended\n', mode: FileMode.append);
            }
            await snap(tester, name);
          }
        });
      }
    }
  }
}
