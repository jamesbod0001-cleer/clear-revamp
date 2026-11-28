import 'package:cleer/domain/use_cases/auth/auth_use_case.dart';
import 'package:cleer/ui/auth/auth_state.dart';
import 'package:cleer/ui/storefront/widgets/nearby_storefronts_screen.dart';
import 'package:cleer_api/cleer_api.dart' show growthRepositoryProvider;
import 'package:cleer_core/cleer_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:result_dart/result_dart.dart';

import 'harness.dart';

class _Auth extends AuthUseCase {
  @override
  Future<AuthState> build() async => const AuthState.signedOut();
}

class _Repo extends Fake implements GrowthRepository {
  @override
  Future<ResultDart<Object, DataFailure>> publicLookup(String kind, Map<String, dynamic> params) async => const Success({
        'searchTerm': 'generator', 'radiusKm': null,
        'sellers': [
          {'handle': 'powerhouse', 'name': 'PowerHouse Ikeja', 'product': 'Elepaq 3.5kVA generator', 'listingId': 'l1', 'city': 'Allen Avenue', 'completed': 74, 'rating': 4.8, 'distanceKm': 2.4, 'price': 465000, 'stock': 3},
        ],
        'businesses': [
          {'name': 'Alhaji Musa Generators', 'address': 'Ikeja Under Bridge', 'mapUrl': 'https://www.google.com/maps/dir/?api=1', 'phone': '+2348021234567', 'rating': 4.3, 'ratingCount': 126, 'openNow': true, 'distanceKm': 1.8},
          {'name': 'Sumec Firman Dealer', 'address': 'Obafemi Awolowo Way', 'mapUrl': 'https://www.google.com/maps/dir/?api=1', 'rating': 4.5, 'ratingCount': 88, 'openNow': true, 'distanceKm': 3.1},
        ],
        'externalStatus': 'ready',
      });
}

void main() {
  testWidgets('find a product: idle and results', (tester) async {
    await pumpScreen(tester, const NearbyStorefrontsScreen(), size: const Size(390, 1300), overrides: [
      growthRepositoryProvider.overrideWithValue(_Repo()),
      authUseCaseProvider.overrideWith(() => _Auth()),
    ]);
    await tester.pumpAndSettle();
    await snap(tester, 'find_idle');
    await tester.enterText(find.byType(TextField).first, 'Generator 3.5kVA');
    await tester.tap(find.text('Search'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'Ikeja');
    await tester.tap(find.text('Use this area'));
    await tester.pumpAndSettle(const Duration(seconds: 2));
    await snap(tester, 'find_done');
    expect(tester.takeException(), isNull);
  });
}
