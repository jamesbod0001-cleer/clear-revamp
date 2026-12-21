import 'dart:async';

import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/providers/guest/sample_data.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/ui/agreements/agreements/widgets/ongoing_agreements_view.dart';
import 'package:cleer/ui/business/tools/real_delivery_prices.dart';
import 'package:cleer/ui/business/widgets/business_tools_screen.dart';
import 'package:cleer_api/cleer_api.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:result_dart/result_dart.dart';

import 'screenshots/harness.dart';

class _GuestOff extends GuestMode {
  @override
  bool build() => false;
}

class _Profile extends UserProfile {
  @override
  User build() => SampleData.guestUser;
}

class _Growth extends Fake implements GrowthRepository {
  @override
  Future<ResultDart<Object, DataFailure>> action(String action, [Map<String, dynamic> payload = const {}]) async => const Success({'enabled': false});
}

class _Couriers implements DeliveryRepository {
  final calls = <(String, Map<String, dynamic>)>[];
  @override
  Future<ResultDart<Map<String, dynamic>, DataFailure>> action(String agreementId, String action, [Map<String, dynamic> payload = const {}]) async {
    calls.add((action, payload));
    if (action == 'myPickup') return const Success({'saved': true, 'address': '12 Allen Avenue, Ikeja, Lagos'});
    return const Success({
      'quotes': [
        {'provider': 'fez', 'providerName': 'Fez Delivery', 'serviceName': 'Next day', 'price': 2500, 'etaHours': 24},
        {'provider': 'gig', 'providerName': 'GIG Logistics', 'serviceName': 'Standard', 'price': 3100, 'etaHours': 48},
      ],
    });
  }

  @override
  Stream<DeliveryEvent> observeEvents(String agreementId) => const Stream.empty();
  @override
  Stream<Shipment> observeShipment(String agreementId) => const Stream.empty();
}

void main() {
  testWidgets('Business tools → Delivery prices opens a real price check, not the Agreements list', (tester) async {
    final couriers = _Couriers();
    await pumpScreen(tester, const BusinessToolsScreen(), size: const Size(390, 2400), overrides: [
      guestModeProvider.overrideWith(_GuestOff.new),
      userProfileProvider.overrideWith(_Profile.new),
      growthRepositoryProvider.overrideWithValue(_Growth()),
      deliveryRepositoryProvider.overrideWithValue(couriers),
    ]);
    await openAllTools(tester);
    await tester.pump(const Duration(milliseconds: 300));
    final tile = find.text('Delivery prices');
    await tester.ensureVisible(tile);
    await tester.tap(tile);
    await tester.pumpAndSettle();
    expect(find.byType(RealDeliveryPricesScreen), findsOneWidget);
    expect(find.byType(OngoingAgreementsView), findsNothing);
    expect(find.text('12 Allen Avenue, Ikeja, Lagos'), findsOneWidget, reason: 'the saved pickup is the starting point');

    Future<void> tapCheck() async {
      await tester.ensureVisible(find.byKey(const ValueKey('price-check')));
      await tester.tap(find.byKey(const ValueKey('price-check')));
      await tester.pumpAndSettle();
    }
    // Tapping too early never does nothing silently: it says what is missing and asks no courier.
    await tapCheck();
    expect(find.text('Type the buyer’s street and area.'), findsOneWidget);
    expect(couriers.calls.where((c) => c.$1 == 'priceCheck'), isEmpty);
    await tester.enterText(find.byKey(const ValueKey('price-area')), 'Admiralty Way, Lekki Phase 1');
    await tester.tap(find.byKey(const ValueKey('price-state')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Lagos').last);
    await tester.pumpAndSettle();
    await tester.enterText(find.byKey(const ValueKey('price-value')), '25000');
    await tester.pump();
    await tapCheck();

    final sent = couriers.calls.lastWhere((c) => c.$1 == 'priceCheck').$2;
    expect(sent['dropoff'], {'address': 'Admiralty Way, Lekki Phase 1, Lagos', 'state': 'Lagos'});
    expect(sent['weightKg'], 1);
    expect(sent['itemNgn'], 25000);
    expect(sent.containsKey('pickup'), isFalse, reason: 'the saved pickup is used on the server');
    expect(find.text('Fez Delivery'), findsOneWidget);
    expect(find.text('GIG Logistics'), findsOneWidget);
    expect(find.text('Cheapest'), findsOneWidget);
    await snap(tester, 'delivery_prices_tool');
    expect(tester.takeException(), isNull);
  });

  testWidgets('the Agreements page has no “Pay to a bank account” button', (tester) async {
    await pumpScreen(tester, const Scaffold(body: OngoingAgreementsView()), overrides: [
      guestModeProvider.overrideWith(_GuestOff.new),
      userProfileProvider.overrideWith(_Profile.new),
    ]);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Pay to a bank account'), findsNothing);
  });
}
