// The seller boards finished on 9 Dec 2026, as PNGs (SHOTS=dir, else build/shots): Trust-Share's list, Tell my
// customers in Yorùbá with someone from the phone's contacts, and the two pricing proposals as they look when on.
import 'package:cleer/domain/providers/bring/bring_provider.dart';
import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/providers/proposals/proposals_provider.dart';
import 'package:cleer/ui/badge/widgets/trust_share_screen.dart';
import 'package:cleer/ui/bring/bring_screens.dart';
import 'package:cleer/ui/core/widgets/payment_breakdown_card.dart';
import 'package:cleer/ui/levels/widgets/proposed_levels_screen.dart';
import 'package:cleer/ui/storefront/widgets/wanted_near_you_screen.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer/ui/core/localization/generated/app_localizations_yo.dart' as yo;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'harness.dart';

class _GuestOn extends GuestMode {
  @override
  bool build() => true;
}

void main() {
  final guest = [guestModeProvider.overrideWith(_GuestOn.new)];

  testWidgets('trust share', (tester) async {
    await pumpScreen(tester, const TrustShareScreen(storeName: 'Bimbo’s Bakes', storeUrl: 'https://example.com/s/bimbo', trust: 88), size: const Size(390, 900), overrides: guest);
    await snap(tester, '10_trust_share');
  });

  testWidgets('tell my customers in Yoruba with a contact', (tester) async {
    await pumpScreen(tester, const BringTellScreen(), size: const Size(390, 1300), overrides: [
      ...guest,
      pickPhoneContactProvider.overrideWithValue(() async => const PhoneContact(ref: 'k1', name: 'Kemi Bello', whatsApp: '2348031234567')),
      // Yorùbá is loaded from its own file in the app; here it is used directly.
      messageLanguageLoaderProvider.overrideWithValue((_) async => yo.AppLocalizationsYo()),
    ]);
    await tester.tap(find.byKey(const Key('bring-language')));
    await settle(tester);
    await tester.tap(find.byKey(const Key('bring-lang-yo')));
    await settle(tester);
    await tester.ensureVisible(find.byKey(const Key('bring-contacts')));
    await tester.tap(find.byKey(const Key('bring-contacts')));
    await settle(tester);
    await snap(tester, '11_tell_customers');
  });

  testWidgets('wanted within km', (tester) async {
    final asked = DateTime.now().subtract(const Duration(minutes: 12)).toUtc().toIso8601String();
    await pumpScreen(tester, const WantedNearYouScreen(), size: const Size(390, 900), overrides: [
      wantedHiddenStoreProvider.overrideWithValue(WantedHiddenStore.memory()),
      wantedNearYouProvider.overrideWith((ref) async => {
            'shopLive': true, 'shopCity': 'Ikeja',
            'posts': [{'id': 'r1', 'item': '50kg bag of rice, long grain', 'area': 'Ikeja', 'budget': 90000, 'postedAt': asked, 'withinKm': 10}],
          }),
    ]);
    await snap(tester, '12_wanted_near_you');
  });

  testWidgets('fee-2 free deal (proposal, off)', (tester) async {
    await pumpScreen(tester, Scaffold(appBar: AppBar(title: const Text('Checkout')), body: Padding(
      padding: const EdgeInsets.all(16),
      child: PaymentBreakdownCard(breakdown: PaymentBreakdown.of(item: 450000, delivery: 2500, feeWaived: true), freeDeal: (dealNo: 3, of: 5)),
    )));
    await snap(tester, '13_fee2_free_deal');
  });

  testWidgets('back-5 level (proposal, off)', (tester) async {
    final data = ProposedLevels.fromJson({
      'on': true, 'level': 'SILVER', 'deals': 38, 'trust': 82,
      'next': {'level': 'GOLD', 'dealsLeft': 2, 'trustNeeded': 80, 'trustMet': true},
      'levels': [{'level': 'SILVER', 'deals': 10, 'trust': 0}, {'level': 'GOLD', 'deals': 40, 'trust': 80}, {'level': 'PLATINUM', 'deals': 150, 'trust': 90}],
      'minDeal': 2000, 'samePersonPerYear': 3,
    })!;
    await pumpScreen(tester, ProposedLevelsScreen(data: data), size: const Size(390, 1300));
    await snap(tester, '14_back5_level');
  });
}
