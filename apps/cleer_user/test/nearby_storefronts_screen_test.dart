import 'package:cleer/domain/use_cases/auth/auth_use_case.dart';
import 'package:cleer/ui/auth/auth_state.dart';
import 'package:cleer_core/models/auth_identity/auth_identity.dart';
import 'package:cleer/ui/storefront/widgets/nearby_storefronts_screen.dart';
import 'package:cleer_api/cleer_api.dart' show growthRepositoryProvider;
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:result_dart/result_dart.dart';

import 'screenshots/harness.dart';

class _NearbyAuth extends AuthUseCase {
  _NearbyAuth({this.signedIn = false});

  final bool signedIn;

  @override
  AuthState build() => signedIn
      ? const AuthState.signedIn(
          identity: AuthIdentity(
            userId: 'buyer',
            identityId: 'buyer-identity',
            firstName: 'Test',
            lastName: 'Buyer',
            phoneNumber: '+2348012345678',
          ),
        )
      : const AuthState.signedOut();
}

class _NearbyRepository extends Fake implements GrowthRepository {
  _NearbyRepository({this.empty = false, this.external = false});

  final bool empty;
  final bool external;
  Map<String, dynamic>? query;
  String? actionCalled;

  @override
  Future<ResultDart<Object, DataFailure>> action(
    String action, [
    Map<String, dynamic> payload = const {},
  ]) {
    actionCalled = action;
    return publicLookup('nearbyStorefronts', payload);
  }

  @override
  Future<ResultDart<Object, DataFailure>> publicLookup(
    String kind,
    Map<String, dynamic> params,
  ) async {
    expect(kind, 'nearbyStorefronts');
    query = params;
    if (external) {
      return const Success({
        'searchTerm': 'iphone 13',
        'radiusKm': null,
        'sellers': [],
        'businesses': [
          {
            'name': 'Outside phone shop',
            'address': 'Lagos, Nigeria',
            'mapUrl': 'https://www.google.com/maps/dir/?api=1',
            'phone': '+2348021234567',
            'rating': 4.3,
            'ratingCount': 126,
            'openNow': true,
            'distanceKm': 1.1,
          },
        ],
        'externalStatus': 'ready',
      });
    }
    if (empty) {
      return const Success({
        'searchTerm': 'iphone 13',
        'radiusKm': null,
        'sellers': [],
        'businesses': [],
        'externalStatus': 'disabled',
      });
    }
    return const Success({
      'searchTerm': 'iphone 13',
      'radiusKm': null,
      'sellers': [
        {
          'handle': 'phone-store',
          'name': 'Phone store',
          'product': 'iPhone 13',
          'listingId': 'listing-1',
          'city': 'Lagos',
          'business': true,
          'completed': 12,
          'distanceKm': 2,
          'price': 200000,
          'salePrice': 175000,
          'saleEndsAt': '2099-01-01T00:00:00Z',
          'stock': 2,
        },
      ],
      'businesses': [],
      'externalStatus': 'ready',
    });
  }
}

/// Types a product and searches. With no phone location (as in tests and many browsers), the screen asks for an area.
/// 'Alaba Market' is not in the place list, so it is used as typed; a listed place is picked from the list.
Future<void> _search(WidgetTester tester, {String area = 'Alaba Market'}) async {
  await tester.enterText(find.byType(TextField).first, 'iPhone 13');
  await tester.tap(find.text('Search'));
  await tester.pumpAndSettle();
  expect(find.text('Use my current location'), findsOneWidget);
  await tester.enterText(find.byType(TextField).last, area);
  await tester.pumpAndSettle();
  await tester.tap(find.text('Use “$area”'));
  await tester.pumpAndSettle(const Duration(seconds: 2));
}

Future<void> _open(WidgetTester tester, _NearbyRepository repository, {bool signedIn = false}) => pumpScreen(
      tester,
      const NearbyStorefrontsScreen(),
      size: const Size(390, 1400),
      overrides: [
        growthRepositoryProvider.overrideWithValue(repository),
        authUseCaseProvider.overrideWith(() => _NearbyAuth(signedIn: signedIn)),
      ],
    );

void main() {
  testWidgets('Find a product shows a protected Cleer result first', (tester) async {
    final repository = _NearbyRepository();
    await _open(tester, repository);
    await tester.pumpAndSettle();
    expect(find.text('Type it or tap the mic'), findsOneWidget);
    expect(find.text('Set your area'), findsOneWidget);
    expect(find.text('Try'), findsOneWidget);
    expect(find.text('How Find works'), findsOneWidget);
    await _search(tester);
    expect(repository.query, {'product': 'iPhone 13', 'city': 'Alaba Market'});
    expect(find.text('On Cleer · protected'), findsOneWidget);
    expect(find.text('1 in Alaba Market'), findsOneWidget);
    expect(find.text('Phone store'), findsOneWidget);
    expect(find.text('Lagos · 2 km · 12 deals'), findsOneWidget);
    expect(find.textContaining('175,000'), findsOneWidget);
    expect(find.text('2 left'), findsOneWidget);
    expect(find.text('View store'), findsOneWidget);
    expect(find.text('Buy with escrow'), findsOneWidget);
    expect(find.text('Nearby, not on Cleer'), findsNothing);
    expect(find.text('How Find works'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Find a product does not hand off an empty search to Google', (tester) async {
    final repository = _NearbyRepository(empty: true);
    await _open(tester, repository);
    await _search(tester);
    expect(find.text('No Cleer seller has this in Alaba Market yet. Try a wider area or another name for it.'), findsOneWidget);
    expect(find.text('Search outside Cleer is unavailable right now.'), findsOneWidget);
    expect(find.text('On Cleer · protected'), findsNothing);
    expect(find.text('Nearby, not on Cleer'), findsNothing);
  });

  testWidgets('Find a product renders Google shops with call, directions and Pay via Cleer', (tester) async {
    final repository = _NearbyRepository(external: true);
    await _open(tester, repository, signedIn: true);
    await _search(tester);
    expect(repository.actionCalled, 'nearbySearch');
    expect(find.text('No Cleer seller has this in Alaba Market yet. We checked shops near you instead.'), findsOneWidget);
    expect(find.text('Nearby, not on Cleer'), findsOneWidget);
    expect(find.text('From Google'), findsOneWidget);
    expect(find.text('Outside phone shop'), findsOneWidget);
    expect(find.text('Lagos · 1.1 km'), findsOneWidget);
    expect(find.text('4.3 (126 reviews) · Open now'), findsOneWidget);
    expect(find.text('Not protected'), findsOneWidget);
    expect(find.text('Call'), findsOneWidget);
    expect(find.text('Directions'), findsOneWidget);
    expect(find.text('Pay via Cleer'), findsOneWidget);
    expect(find.text('On Cleer · protected'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('a sample search with no area asks where to look, then searches around the place picked', (tester) async {
    final repository = _NearbyRepository();
    await _open(tester, repository);
    await tester.tap(find.text('Laptop'));
    await tester.pumpAndSettle();
    expect(repository.query, isNull);
    expect(find.text('Use my current location'), findsOneWidget);
    expect(find.text('Search a city or area in Nigeria'), findsOneWidget);
    expect(tester.widget<TextField>(find.byType(TextField).first).controller?.text, 'Laptop');
    await tester.tap(find.text('Ikeja'));
    await tester.pumpAndSettle(const Duration(seconds: 2));
    expect(repository.query, {'product': 'Laptop', 'city': 'Ikeja', 'latitude': 6.6018, 'longitude': 3.3515, 'radiusKm': 10});
    expect(find.text('Ikeja, Lagos'), findsOneWidget);
    expect(find.text('Use my current location'), findsNothing);
    expect(find.text('1 within 10 km'), findsOneWidget);
  });

  testWidgets('changing the radius or the area refreshes the results on screen', (tester) async {
    final repository = _NearbyRepository();
    await _open(tester, repository);
    await tester.tap(find.text('Laptop'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ikeja'));
    await tester.pumpAndSettle(const Duration(seconds: 2));
    await tester.tap(find.text('25 km'));
    await tester.pumpAndSettle(const Duration(seconds: 2));
    expect(repository.query?['radiusKm'], 25);
    expect(find.text('1 within 25 km'), findsOneWidget);
    await tester.tap(find.text('Ikeja, Lagos'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'wus');
    await tester.pumpAndSettle();
    expect(find.text('Ikeja'), findsNothing);
    await tester.tap(find.text('Wuse'));
    await tester.pumpAndSettle(const Duration(seconds: 2));
    expect(repository.query, {'product': 'Laptop', 'city': 'Wuse', 'latitude': 9.0764, 'longitude': 7.4698, 'radiusKm': 25});
    expect(find.text('Wuse, FCT Abuja'), findsOneWidget);
  });

  testWidgets('clearing the box returns to the start and drops the results', (tester) async {
    final repository = _NearbyRepository();
    await _open(tester, repository);
    await _search(tester);
    expect(find.text('On Cleer · protected'), findsOneWidget);
    await tester.tap(find.byIcon(PhosphorIconsFill.xCircle));
    await tester.pumpAndSettle();
    expect(find.text('On Cleer · protected'), findsNothing);
    expect(find.text('How Find works'), findsOneWidget);
  });
}
