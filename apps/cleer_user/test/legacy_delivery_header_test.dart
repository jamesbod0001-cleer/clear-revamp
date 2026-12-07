import 'dart:async';

import 'package:cleer/domain/providers/agreement/agreement_provider.dart';
import 'package:cleer/domain/providers/guest/sample_data.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/ui/agreements/agreement_details/widgets/agreement_details_screen.dart';
import 'package:cleer/ui/agreements/agreement_details/widgets/dynamic_agreement_header.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart' show AsyncData, AsyncLoading;

import 'deal_fixes_test.dart' show deal;
import 'screenshots/details_test.dart' show guestOverrides;
import 'screenshots/harness.dart';

// Old deals carry a delivery-steps field (package photos, then delivery details). Once a real delivery exists the
// header follows it: no stale "Waiting for package images" above a meetup card.

class _Profile extends UserProfile {
  @override
  FutureOr<User?> build() => SampleData.guestUser;
}

class _Details extends AgreementDetails {
  _Details(this.value);
  final Agreement value;
  @override
  FutureOr<Agreement> build(String id) => value;
}

class _Delivery extends AgreementDelivery {
  _Delivery(this.value);
  final DeliveryState value;
  @override
  Future<DeliveryState> build(String agreementId) async => value;
}

final _meetup = Shipment(id: 'sh1', agreementId: 'd1', method: DeliveryMethod.meetup, status: ShipmentStatus.booked, kind: DeliveryKind.meetup,
    meetupPlace: const Place(name: 'Ikeja City Mall'), meetupAt: DateTime(2026, 12, 6, 14));

Future<void> _pumpDetails(WidgetTester tester, Agreement a, DeliveryState delivery) => pumpScreen(
      tester, AgreementDetailsScreen(agreementId: 'd1', initialAgreement: a), size: const Size(390, 2400), overrides: [
        ...guestOverrides,
        userProfileProvider.overrideWith(_Profile.new),
        agreementDetailsProvider('d1').overrideWith(() => _Details(a)),
        agreementDeliveryProvider('d1').overrideWith(() => _Delivery(delivery)),
      ]);

void main() {
  // An old-style deal: the buyer paid, the stored delivery steps still say "awaiting packaging".
  final old = deal(status: AgreementStatus.inProgress, iAmBuyer: true);

  testWidgets('an old deal with a meetup shows no “Waiting for package images” banner', (tester) async {
    await _pumpDetails(tester, old, DeliveryState(shipment: _meetup));
    await tester.pump(const Duration(seconds: 1));
    expect(find.text('Waiting for package images'), findsNothing);
    expect(find.text('Tolu is preparing your item'), findsNothing);
    await snap(tester, 'old-deal-meetup-no-stale-banner');
  });

  testWidgets('the old steps still show on an old deal with no delivery set up', (tester) async {
    await _pumpDetails(tester, old, const DeliveryState());
    await tester.pump(const Duration(seconds: 1));
    // The state is the bold title; "no action needed" is the small label above it.
    expect(find.text('Tolu is preparing your item'), findsOneWidget);
    expect(find.text('No action needed from you'), findsOneWidget);
  });

  test('the old steps apply only while no real delivery exists', () {
    const none = AsyncData(DeliveryState());
    for (final kind in [DeliveryKind.meetup, DeliveryKind.rider, DeliveryKind.courierBooked, DeliveryKind.bus]) {
      final s = Shipment(id: 's', agreementId: 'd1', method: DeliveryMethod.courier, status: ShipmentStatus.booked, kind: kind);
      expect(legacyDeliveryStepsApply(old, AsyncData(DeliveryState(shipment: s))), isFalse, reason: '$kind');
    }
    expect(legacyDeliveryStepsApply(old, none), isTrue);
    expect(legacyDeliveryStepsApply(old, const AsyncLoading()), isFalse, reason: 'never flash a stale step while loading');
    expect(legacyDeliveryStepsApply(deal(deliveryChoice: 'SELF'), none), isFalse, reason: 'delivery chosen the new way');
    expect(legacyDeliveryStepsApply(deal(delivery: null), none), isFalse, reason: 'a new deal has no old steps');
  });
}
