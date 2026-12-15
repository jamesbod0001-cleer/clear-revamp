// Trust-Public: the public seller page shows the seller's checks (ID, business, bank in their name), that reviews come
// only from people who paid through Cleer, a way to pay safely, and "Report this page".
import 'dart:async';

import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/domain/use_cases/auth/auth_use_case.dart';
import 'package:cleer/ui/auth/auth_state.dart';
import 'package:cleer/ui/storefront/widgets/public_storefront_screen.dart';
import 'package:cleer/ui/storefront/widgets/storefront_shared.dart';
import 'package:cleer_api/cleer_api.dart' show growthRepositoryProvider;
import 'package:cleer_core/cleer_core.dart' show DataFailure, GrowthRepository;
import 'package:cleer_core/models/v5/v5_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:result_dart/result_dart.dart';

import 'screenshots/harness.dart';

class _GuestOff extends GuestMode {
  @override
  bool build() => false;
}

class _SignedIn extends AuthUseCase {
  @override
  FutureOr<AuthState> build() => const AuthState.signedIn(identity: null);
}

class _Reports extends Fake implements GrowthRepository {
  final sent = <Map<String, dynamic>>[];
  @override
  Future<ResultDart<Object, DataFailure>> publicLookup(String kind, Map<String, dynamic> params) async {
    expect(kind, 'shopReport');
    sent.add(params);
    return const Success({'ok': true, 'reported': true});
  }
}

void main() {
  test('the seller profile reads the bank-in-name answer', () {
    expect(SellerProfile.fromJson({'bankInName': true, 'profile': {'verified': true}}).bankInName, isTrue);
    expect(SellerProfile.fromJson({'profile': {'verified': true}}).bankInName, isFalse);
  });

  testWidgets('Bimbo’s page: her checks, paid-only reviews, pay safely and report', (tester) async {
    final reports = _Reports();
    await pumpScreen(
      tester,
      const PublicStorefrontScreen(handle: 'bimbosbakes'),
      size: const Size(390, 2000),
      overrides: [
        guestModeProvider.overrideWith(_GuestOff.new),
        authUseCaseProvider.overrideWith(_SignedIn.new),
        growthRepositoryProvider.overrideWithValue(reports),
        publicStorefrontProvider('bimbosbakes').overrideWith((ref) async => const Storefront(
              id: 'shop', ownerId: 'bimbo', handle: 'bimbosbakes', name: 'Bimbo’s Bakes', status: 'LIVE', verifiedSellerName: 'Bimbo Adeyemi', isRegisteredBusiness: true,
              listings: [StoreListing(id: 'cake', title: 'Birthday cake', price: 25000, category: 'physical_goods', stock: 3)],
            )),
        sellerProfileProvider('bimbosbakes').overrideWith((ref) async => SellerProfile(
              verified: true, business: true, bankInName: true, trust: 88, completed: 142, lostDisputes: 0, reviewCount: 2, average: 4.9,
              reviews: [SellerReview(stars: 5, name: 'Amaka', comment: 'Cake came exactly like the picture. On time.')],
            )),
      ],
    );
    expect(find.text('ID verified'), findsOneWidget);
    expect(find.text('Business registered'), findsOneWidget);
    expect(find.text('Bank in Bimbo\'s name'), findsOneWidget);
    expect(find.text('Orders done'), findsOneWidget);
    expect(find.text('Disputes lost'), findsOneWidget);

    await tester.tap(find.textContaining('Reviews ·'));
    await tester.pumpAndSettle();
    expect(find.text('Reviews come only from people who paid Bimbo’s Bakes through Cleer.'), findsOneWidget);
    expect(find.text('Pay Bimbo’s Bakes safely with Cleer'), findsOneWidget);

    await tester.ensureVisible(find.byKey(const Key('store-report-page')));
    await tester.tap(find.byKey(const Key('store-report-page')));
    await tester.pumpAndSettle();
    expect(find.text('What is wrong with this page?'), findsOneWidget);
    expect(tester.widget<FilledButton>(find.byKey(const Key('report-send'))).onPressed, isNull, reason: 'a reason is needed first');
    await tester.tap(find.byKey(const Key('report-NOT_DELIVERED')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('report-send')));
    await tester.pumpAndSettle();
    expect(reports.sent.single, {'handle': 'bimbosbakes', 'reason': 'NOT_DELIVERED', 'note': ''});
    expect(find.text('Report sent. Cleer will look at this page.'), findsOneWidget);

    await tester.tap(find.byKey(const Key('store-pay-safely')));
    await tester.pumpAndSettle();
    expect(find.text('Birthday cake'), findsWidgets);
  });
}
