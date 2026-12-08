import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/providers/guest/sample_svc.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/ui/core/format/naira.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/service/service_setup_screens.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_core/models/v5/v5_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:qr_flutter/qr_flutter.dart';

import 'screenshots/harness.dart';

class _GuestOn extends GuestMode {
  @override
  bool build() => true;
}

class _GuestOff extends GuestMode {
  @override
  bool build() => false;
}

void main() {
  testWidgets('Svc-1 → Svc-2 → Svc-3 in preview: say your work, say a price, get the poster', (tester) async {
    await pumpScreen(tester, const SvcWorkScreen(), overrides: [guestModeProvider.overrideWith(_GuestOn.new)]);
    expect(find.text(tr.svcWorkQuestion), findsOneWidget);
    for (final t in [tr.svcTradeBarber, tr.svcTradeTailor, tr.svcTradeMechanic, tr.svcTradeOther]) {
      expect(find.text(t), findsOneWidget);
    }
    // "Just say it": the sample seller says they are a barber, and Barber is picked.
    await tester.tap(find.byKey(const Key('svc-voice')));
    await settle(tester);
    expect(find.text(tr.svcHeardTrade(SvcSamples.heardTrade, tr.svcTradeBarber)), findsOneWidget);

    await tester.tap(find.byKey(const Key('svc-work-next')));
    await settle(tester);
    expect(find.text(tr.svcPricesQuestion), findsOneWidget);
    for (final p in SvcSamples.prices) {
      expect(find.text(p.title), findsOneWidget);
      expect(find.text(naira(p.price)), findsOneWidget);
    }
    // Saying the next one adds it to the list.
    await tester.tap(find.byKey(const Key('svc-voice')));
    await settle(tester);
    expect(find.text(SvcSamples.heardPrice.title), findsOneWidget);

    await tester.tap(find.byKey(const Key('svc-prices-done')));
    await settle(tester);
    expect(find.text(tr.svcScanToBook), findsOneWidget);
    expect(find.byType(QrImageView), findsOneWidget);
    expect(find.text('${SvcSamples.storeName} · ${SvcSamples.storeCity}'), findsOneWidget);
  });

  testWidgets('Svc-2 for a signed-in seller lists only their own services, never samples', (tester) async {
    const store = Storefront(id: 's1', ownerId: 'u1', handle: 'mine', name: 'My Cuts', status: 'LIVE', listings: [
      StoreListing(id: 'l1', title: 'Beard trim', price: 1200, category: 'service_work'),
      StoreListing(id: 'l2', title: 'Shoe polish', price: 900, category: 'physical_goods'),
      StoreListing(id: 'l3', title: 'Fade 4pm', price: 3000, category: 'service_work', bookingStartsAt: '2026-12-09T15:00:00.000Z'),
    ]);
    await pumpScreen(tester, const SvcPricesScreen(), overrides: [
      guestModeProvider.overrideWith(_GuestOff.new),
      myStorefrontProvider.overrideWith((ref) async => store),
    ]);
    expect(find.text('Beard trim'), findsOneWidget);
    expect(find.text('Shoe polish'), findsNothing);
    expect(find.text('Fade 4pm'), findsNothing);
    for (final p in SvcSamples.prices) {
      expect(find.text(p.title), findsNothing);
    }
    // Typing a price below the shop minimum is refused with the rule's figure.
    await tester.tap(find.byKey(const Key('svc-price-type')));
    await settle(tester);
    await tester.enterText(find.byKey(const Key('svc-price-name')), 'Kids cut');
    await tester.enterText(find.byKey(const Key('svc-price-amount')), '50');
    await tester.tap(find.byKey(const Key('svc-price-save')));
    await settle(tester);
    expect(find.text(tr.svcPriceInvalid(naira(CleerRules.listingMinPrice))), findsOneWidget);
  });

  testWidgets('Svc-3 for a seller without a shop says to open one first', (tester) async {
    await pumpScreen(tester, const SvcPosterScreen(), overrides: [
      guestModeProvider.overrideWith(_GuestOff.new),
      myStorefrontProvider.overrideWith((ref) async => null),
    ]);
    expect(find.text(tr.svcOpenShopFirst), findsOneWidget);
    expect(find.byType(QrImageView), findsNothing);
  });

  testWidgets('Hub card starts set-up for a service seller', (tester) async {
    await pumpScreen(tester, const Scaffold(body: ServiceSetupCard()), overrides: [guestModeProvider.overrideWith(_GuestOn.new)]);
    expect(find.text(tr.svcSetupCardTitle), findsOneWidget);
    await tester.tap(find.text(tr.svcSetupCardStart));
    await settle(tester);
    expect(find.text(tr.svcWorkQuestion), findsOneWidget);
  });
}
