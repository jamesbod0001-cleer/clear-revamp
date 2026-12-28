// The picture at the top of the Delivery page follows the real status and nothing else.
import 'package:cleer/ui/core/art/art_pieces.dart';
import 'package:cleer/ui/delivery/widgets/delivery_scene.dart';
import 'package:cleer_core/models/v5/v5_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

Widget _host(ShipmentStatus status, DeliveryKind kind, {bool held = false, bool reduceMotion = false, String? id}) => MaterialApp(
  home: Builder(
    builder: (context) => MediaQuery(
      data: MediaQuery.of(context).copyWith(disableAnimations: reduceMotion),
      child: Scaffold(body: Center(child: SizedBox(width: 326, child: DeliveryScene(status: status, kind: kind, releaseHeld: held, shipmentId: id)))),
    ),
  ),
);

Future<void> _loadArt(WidgetTester tester) async {
  await tester.pumpWidget(const SizedBox());
  await tester.runAsync(() => precacheImage(const AssetImage(DeliveryArt.asset), tester.element(find.byType(SizedBox))));
}

void main() {
  test('never ahead of the server: the parcel is delivered or open only when the status says so', () {
    for (final kind in DeliveryKind.values.where((k) => k != DeliveryKind.unknown)) {
      for (final held in [false, true]) {
        for (final status in ShipmentStatus.values) {
          final p = deliveryPictureFor(status, kind, releaseHeld: held);
          final why = '$kind $status held=$held';
          expect(p == DeliveryPicture.opened, status == ShipmentStatus.confirmed && !held, reason: why);
          expect(p == DeliveryPicture.held, status == ShipmentStatus.confirmed && held, reason: why);
          expect(p == DeliveryPicture.doorstep, status == ShipmentStatus.delivered && kind != DeliveryKind.meetup, reason: why);
          if (p == DeliveryPicture.road) {
            expect(status, isIn([ShipmentStatus.pickedUp, ShipmentStatus.inTransit, ShipmentStatus.outForDelivery]), reason: why);
          }
        }
        for (final status in [ShipmentStatus.issue, ShipmentStatus.failed, ShipmentStatus.cancelled, ShipmentStatus.returning, ShipmentStatus.returned]) {
          expect(deliveryPictureFor(status, kind, releaseHeld: held), DeliveryPicture.calm);
        }
      }
    }
  });

  testWidgets('a kind this app does not know shows nothing', (tester) async {
    await tester.pumpWidget(_host(ShipmentStatus.inTransit, DeliveryKind.unknown));
    expect(tester.getSize(find.byType(DeliveryScene)).height, 0);
  });

  testWidgets('every picture paints, moving and still', (tester) async {
    await _loadArt(tester);
    for (final reduce in [false, true]) {
      for (final kind in [DeliveryKind.rider, DeliveryKind.courierBooked, DeliveryKind.bus, DeliveryKind.meetup]) {
        for (final held in [false, true]) {
          for (final status in ShipmentStatus.values) {
            await tester.pumpWidget(_host(status, kind, held: held, reduceMotion: reduce, id: '$kind$held$reduce'));
            for (var i = 0; i < 5; i++) {
              await tester.pump(const Duration(milliseconds: 160));
            }
            expect(tester.takeException(), isNull, reason: '$kind $status held=$held reduce=$reduce');
            if (reduce) expect(tester.hasRunningAnimations, isFalse, reason: 'reduce motion: $kind $status');
          }
        }
      }
      await tester.pumpWidget(const SizedBox());
    }
  });

  testWidgets('it moves only while the parcel is on the road, and comes to rest if the page is left open', (tester) async {
    await _loadArt(tester);
    await tester.pumpWidget(_host(ShipmentStatus.inTransit, DeliveryKind.rider));
    await tester.pump();
    await tester.pump(const Duration(seconds: 3));
    await tester.pump(const Duration(seconds: 3));
    expect(tester.hasRunningAnimations, isTrue);
    await tester.pump(const Duration(seconds: 13));
    await tester.pump();
    expect(tester.hasRunningAnimations, isFalse, reason: 'at rest');
    await tester.pumpWidget(_host(ShipmentStatus.outForDelivery, DeliveryKind.rider));
    await tester.pump(const Duration(seconds: 1));
    expect(tester.hasRunningAnimations, isTrue, reason: 'the next step sets it going again');
    await tester.pumpWidget(_host(ShipmentStatus.delivered, DeliveryKind.rider));
    await tester.pump(const Duration(seconds: 3));
    await tester.pump(const Duration(seconds: 3));
    expect(tester.hasRunningAnimations, isFalse);
  });
}
