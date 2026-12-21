import 'dart:async';

import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/providers/guest/sample_data.dart';
import 'package:cleer/domain/providers/payout_destination/payout_destination_provider.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/ui/business/widgets/business_tools_screen.dart';
import 'package:cleer/ui/business/tools/real_tools.dart';
import 'package:cleer/ui/storefront/proto/store_proto_screen.dart';
import 'package:cleer/ui/storefront/widgets/storefront_shared.dart';
import 'package:cleer_api/cleer_api.dart' show growthRepositoryProvider, storefrontRepositoryProvider;
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_core/models/v5/v5_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:result_dart/result_dart.dart';

import 'screenshots/harness.dart';

class _GuestOff extends GuestMode {
  @override
  bool build() => false;
}

class _NoBanks extends UserPayoutDestinations {
  @override
  FutureOr<List<PayoutDestination>> build() => const [];
}

class _Profile extends UserProfile {
  @override
  User build() => SampleData.guestUser;
}

class _Growth extends Fake implements GrowthRepository {
  @override
  Future<ResultDart<Object, DataFailure>> action(String action, [Map<String, dynamic> payload = const {}]) async => Success({'enabled': action == 'paymentLinkReminderSettings'});
}

class _RuleSettings extends Fake implements GrowthRepository {
  final enabled = <String, bool>{};
  final writes = <(String, bool)>[];

  @override
  Future<ResultDart<Object, DataFailure>> action(
    String action, [
    Map<String, dynamic> payload = const {},
  ]) async {
    final setting = realRules().singleWhere(
      (rule) => rule.$1 == action || rule.$2 == action,
    );
    if (action == setting.$2) {
      final value = payload['enabled'] as bool;
      writes.add((action, value));
      enabled[setting.$1] = value;
    }
    return Success({'enabled': enabled[setting.$1] ?? false});
  }
}

class _Store extends Fake implements StorefrontRepository {
  @override
  Future<ResultDart<Map<String, dynamic>, DataFailure>> action(String action, [Map<String, dynamic> payload = const {}]) async =>
      Success(action == 'storefrontSalesFunnel' ? {'checkouts': 7, 'funded': 3, 'awaitingPayment': 1} : {'buyers': 4, 'repeatBuyers': 1, 'quietBuyers': 0});
}

const _shop = Storefront(
  id: 's1',
  ownerId: 'u1',
  handle: 'ada-styles',
  name: 'Ada Styles',
  status: 'LIVE',
  bio: 'Ankara gowns made to order',
  city: 'Yaba, Lagos',
  views: 120,
  hours: 'Mon–Sat · 9am–6pm',
  listings: [
    StoreListing(id: 'l1', title: 'Ankara gown', price: 24000, category: 'physical_goods', stock: 2, soldCount: 5),
    StoreListing(id: 'l2', title: 'Head wrap', price: 6000, category: 'physical_goods', stock: 0),
  ],
);

final _real = [
  guestModeProvider.overrideWith(_GuestOff.new),
  userProfileProvider.overrideWith(_Profile.new),
  growthRepositoryProvider.overrideWithValue(_Growth()),
  storefrontRepositoryProvider.overrideWithValue(_Store()),
  sellerProfileProvider.overrideWith((ref, handle) async => const SellerProfile(verified: true, trust: 81, completed: 12)),
];

void main() {
  testWidgets('all three signed-in Autopilot rules save on and off', (tester) async {
    final settings = _RuleSettings();
    await pumpScreen(
      tester,
      const BusinessToolsScreen(),
      size: const Size(390, 1400),
      overrides: [
        guestModeProvider.overrideWith(_GuestOff.new),
        userProfileProvider.overrideWith(_Profile.new),
        growthRepositoryProvider.overrideWithValue(settings),
      ],
    );
    await tester.tap(find.text('Autopilot is off'));
    await tester.pumpAndSettle();
    // Biz-Autopilot: what it does, and what it never does.
    expect(find.text('Cleer runs these steps for you. Money still only moves when the buyer confirms.'), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('auto-never')));
    expect(find.text('Autopilot never releases money, changes your bank or answers a dispute.'), findsOneWidget);
    for (final rule in realRules()) {
      final row = find.text(rule.$3);
      await tester.ensureVisible(row);
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(settings.enabled[rule.$1], isTrue);
      await tester.tap(row);
      await tester.pumpAndSettle();
      expect(settings.enabled[rule.$1], isFalse);
    }
    expect(settings.writes, [for (final rule in realRules()) ...[(rule.$2, true), (rule.$2, false)]]);
    expect(tester.takeException(), isNull);
  });

  testWidgets('signed-in hub hides unbuilt tools and shows real Autopilot status', (tester) async {
    await pumpScreen(tester, const BusinessToolsScreen(), size: const Size(390, 2000), overrides: _real);
    await openAllTools(tester);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('My storefront'), findsOneWidget);
    expect(find.text('Get paid in USDT'), findsNothing);
    expect(find.text('Voice note to listing'), findsOneWidget, reason: 'voice listing is built');
    expect(find.text('Staff'), findsOneWidget, reason: 'staff accounts are built');
    expect(find.text('A gown sold, packed, delivered and paid while you slept'), findsNothing);
    expect(find.text('1 of 3 rules on'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('signed-in storefront shows the seller’s real shop, not the sample', (tester) async {
    await pumpScreen(tester, const StoreProtoScreen(), size: const Size(390, 2000), overrides: [
      ..._real,
      myStorefrontProvider.overrideWith((ref) async => _shop),
    ]);
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Ada Styles'), findsOneWidget);
    expect(find.text('Tunde’s Gadgets'), findsNothing);
    expect(find.text('Ankara gown'), findsOneWidget);
    expect(find.text('Only 2 left'), findsOneWidget);
    expect(find.text('Out of stock · hidden'), findsOneWidget);
    expect(find.text('Trust 81'), findsOneWidget);
    expect(find.text('Demo seller:'), findsNothing);
    expect(find.text('7'), findsOneWidget); // real checkouts
    await snap(tester, 'real_store');
    await tester.tap(find.text('Buyer view'));
    await tester.pump();
    expect(find.text('Head wrap'), findsNothing, reason: 'sold-out items are hidden from buyers');
    expect(tester.takeException(), isNull);
  });

  testWidgets('a seller without a shop sees their real requirements', (tester) async {
    await pumpScreen(tester, const StoreProtoScreen(), size: const Size(390, 1400), overrides: [
      ..._real,
      myStorefrontProvider.overrideWith((ref) async => null),
      storefrontEligibilityProvider.overrideWith((ref) async => const StorefrontEligibility(eligible: false, ninVerified: true, completedCount: 2, trustScore: 55, lostDisputes: 0, missing: [])),
      userPayoutDestinationsProvider.overrideWith(_NoBanks.new),
    ]);
    await tester.pump(const Duration(milliseconds: 300));
    // A shop needs a verified ID and a payout bank only: no count of completed deals, no trust score.
    expect(find.text('5+ completed transactions'), findsNothing);
    expect(find.text('Trust score 60 or higher'), findsNothing);
    expect(find.text('Add one that matches your ID'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
