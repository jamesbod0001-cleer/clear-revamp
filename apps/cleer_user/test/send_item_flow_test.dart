import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/ui/delivery/widgets/courier_steps.dart';
import 'package:cleer/ui/delivery/widgets/delivery_screen.dart';
import 'package:cleer/ui/delivery/widgets/delivery_sheets.dart';
import 'package:cleer_core/models/v5/v5_models.dart';
import 'package:cleer_ui/widgets/bottom_sheets/custom_bottom_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'screenshots/details_test.dart' show guestOverrides;
import 'screenshots/harness.dart';

class _Delivery extends AgreementDelivery {
  _Delivery(this.value);
  final DeliveryState value;
  @override
  Future<DeliveryState> build(String agreementId) async => value;
}

Shipment _courier(ShipmentStatus status, {String provider = 'mock', DeliveryKind kind = DeliveryKind.courierPractice}) =>
    Shipment(id: 's', agreementId: 'a1', method: DeliveryMethod.courier, status: status, kind: kind, provider: provider, bookingRef: 'MOCK123', pickupAddress: '12 Allen Avenue, Ikeja');

void main() {
  test('the step happening now follows the courier, from collection to paid', () {
    expect(courierStepNow(ShipmentStatus.booked), CourierStep.collect);
    expect(courierStepNow(ShipmentStatus.pickedUp), CourierStep.onTheWay);
    expect(courierStepNow(ShipmentStatus.outForDelivery), CourierStep.onTheWay);
    expect(courierStepNow(ShipmentStatus.delivered), CourierStep.check);
    expect(courierStepNow(ShipmentStatus.confirmed), CourierStep.paid);
  });

  testWidgets('seller, pickup booked: every step to being paid, the booking, and the test courier’s next step', (tester) async {
    final state = DeliveryState(
      shipment: _courier(ShipmentStatus.booked), actions: const {'get', 'reportIssue', 'cancel', 'practiceStep'}, agreementStatus: 'IN_PROGRESS',
      deliveryArea: 'Lekki, Lagos', paidDeliveryFee: 2500,
    );
    await pumpScreen(tester, const DeliveryScreen(agreementId: 'a1', asStaff: true), size: const Size(390, 2600), overrides: [
      ...guestOverrides,
      agreementDeliveryProvider('a1').overrideWith(() => _Delivery(state)),
    ]);
    expect(find.text('What happens next'), findsOneWidget);
    for (final t in ['Courier booked', 'The courier collects it from you', 'You’re paid']) {
      expect(find.text(t), findsOneWidget, reason: t);
    }
    expect(find.text('Now'), findsOneWidget);
    expect(find.textContaining('Have it packed and sealed'), findsOneWidget);
    // The booking, so the seller can see what was arranged.
    expect(find.text('Your booking'), findsOneWidget);
    expect(find.text('MOCK123'), findsOneWidget);
    expect(find.text('12 Allen Avenue, Ikeja'), findsOneWidget);
    expect(find.text('Lekki, Lagos'), findsOneWidget);
    expect(find.text('₦2,500, already paid'), findsOneWidget);
    // The test courier says what it is and offers its next step. Nothing claims there is no tracking.
    expect(find.text('Next test step: courier collects it'), findsOneWidget);
    expect(find.textContaining('no live tracking'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('buyer, delivered: the check step is now, with the time it ends; a real courier has no test step', (tester) async {
    final state = DeliveryState(
      shipment: _courier(ShipmentStatus.delivered, provider: 'fez', kind: DeliveryKind.courierBooked), actions: const {'get', 'reportIssue', 'buyerConfirm'},
      agreementStatus: 'READY_FOR_RELEASE', courierName: 'Fez Delivery',
    );
    await pumpScreen(tester, const DeliveryScreen(agreementId: 'a1'), size: const Size(390, 2600), overrides: [
      ...guestOverrides,
      agreementDeliveryProvider('a1').overrideWith(() => _Delivery(state)),
    ]);
    expect(find.text('You check the item'), findsOneWidget);
    expect(find.text('Delivered to you'), findsOneWidget);
    expect(find.byKey(const ValueKey('practiceCourier')), findsNothing);
    expect(find.text('Your booking'), findsNothing, reason: 'the booking card is the seller’s');
    expect(tester.takeException(), isNull);
  });

  group('Report a problem', () {
    testWidgets('on a short phone the send button stays in view, and is off until a reason is chosen', (tester) async {
      final sent = <String>[];
      await pumpScreen(
        tester,
        Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: TextButton(
                onPressed: () => CustomBottomSheet.show(
                  context: context,
                  child: ReportDeliveryIssueSheet(
                    reasons: deliveryIssueReasons(isSeller: true, s: _courier(ShipmentStatus.booked)),
                    onSubmit: (note, keys) async => sent.add(note),
                  ),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
        // Shorter than the sheet's content: this is where the button used to fall off the screen.
        size: const Size(390, 560),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      // The seller's reasons before the courier has collected.
      for (final t in ['Courier didn’t come', 'Courier refused the parcel', 'Wrong pickup details', 'Other']) {
        expect(find.text(t), findsOneWidget, reason: t);
      }
      expect(find.text('Package tampered'), findsNothing);
      final send = find.byKey(const ValueKey('sendReport'));
      expect(send, findsOneWidget);
      final box = tester.getRect(send);
      expect(box.bottom, lessThanOrEqualTo(560), reason: 'the send button is on the screen');
      expect(find.text('Choose what went wrong to send your report.'), findsOneWidget);
      await tester.tap(find.text('Send report'));
      await tester.pumpAndSettle();
      expect(sent, isEmpty, reason: 'nothing is sent without a reason');
      await tester.tap(find.text('Courier didn’t come'));
      await tester.pumpAndSettle();
      expect(find.text('Choose what went wrong to send your report.'), findsNothing);
      await tester.tap(find.text('Send report'));
      await tester.pumpAndSettle();
      expect(sent, ['Courier didn’t come']);
      expect(tester.takeException(), isNull);
    });

    testWidgets('a buyer keeps the reasons about what arrived', (tester) async {
      await pumpScreen(tester, Scaffold(body: Builder(builder: (context) => SizedBox(height: 700, child: ReportDeliveryIssueSheet(reasons: deliveryIssueReasons(isSeller: false, s: null), onSubmit: (_, __) async {})))));
      for (final t in ['Not delivered', 'Wrong item', 'Damaged', 'Package tampered']) {
        expect(find.text(t), findsOneWidget, reason: t);
      }
      expect(find.text('Courier didn’t come'), findsNothing);
    });
  });

  group('sheets and photos', () {
    testWidgets('a sheet whose content is taller than the sheet scrolls, so its last button can be reached', (tester) async {
      var tapped = false;
      await pumpScreen(
        tester,
        Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: TextButton(
                onPressed: () => CustomBottomSheet.show(
                  context: context,
                  scrollable: true,
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    for (var i = 0; i < 12; i++) SizedBox(height: 80, child: Text('Line $i')),
                    FilledButton(key: const ValueKey('last'), onPressed: () => tapped = true, child: const Text('Done')),
                  ]),
                ),
                child: const Text('open'),
              ),
            ),
          ),
        ),
        size: const Size(390, 560),
      );
      await tester.tap(find.text('open'));
      await tester.pumpAndSettle();
      expect(tester.takeException(), isNull, reason: 'no overflow');
      await tester.ensureVisible(find.byKey(const ValueKey('last')));
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const ValueKey('last')));
      expect(tapped, isTrue);
    });

    testWidgets('photos just added can be taken out again before sending', (tester) async {
      final removed = <String>[];
      await pumpScreen(tester, Scaffold(body: ProofThumbs(keys: const ['https://example.com/a.jpg', 'https://example.com/b.jpg'], onRemove: removed.add)), overrides: guestOverrides);
      await tester.pump();
      expect(find.byKey(const ValueKey('proof-remove:https://example.com/a.jpg')), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('proof-remove:https://example.com/b.jpg')));
      expect(removed, ['https://example.com/b.jpg']);
      // The picture failing to load (no network in tests) shows a "broken picture" mark, never an error.
      await tester.pump(const Duration(seconds: 1));
      expect(tester.takeException(), isNull);
    });
  });
}
