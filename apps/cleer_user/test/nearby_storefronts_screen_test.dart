import 'package:cleer/domain/use_cases/auth/auth_use_case.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/auth/auth_state.dart';
import 'package:cleer_core/models/auth_identity/auth_identity.dart';
import 'package:cleer/ui/storefront/widgets/nearby_storefronts_screen.dart';
import 'package:cleer/ui/storefront/widgets/ng_places.dart';
import 'package:cleer/ui/storefront/widgets/product_requests.dart';
import 'package:cleer_api/cleer_api.dart' show growthRepositoryProvider;
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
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
  _NearbyRepository({this.empty = false, this.external = false, this.requests = const []});

  final bool empty;
  final bool external;
  /// The buyer's open "Your requests", as the server returns them.
  final List<Map<String, dynamic>> requests;
  Map<String, dynamic>? query;
  String? actionCalled;
  final requestCalls = <(String, Map<String, dynamic>)>[];

  @override
  Future<ResultDart<Object, DataFailure>> action(
    String action, [
    Map<String, dynamic> payload = const {},
  ]) async {
    if (action.startsWith('wanted')) {
      requestCalls.add((action, payload));
      return Success(action == 'wantedAcceptOffer' ? {'agreementId': 'deal-1'} : {'sellersTold': 3});
    }
    if (action.startsWith('productRequest')) {
      requestCalls.add((action, payload));
      if (action == 'productRequests') return Success({'requests': requests});
      if (action == 'productRequestAsk') {
        return Success({'id': 'req1', 'item': payload['item'], 'area': payload['area'], 'status': 'OPEN', 'shops': [
          {'key': payload['shop']['phone'], 'name': payload['shop']['name'], 'phone': payload['shop']['phone'], 'askedAt': DateTime.now().toIso8601String(), 'state': 'ASKED'},
        ]});
      }
      return const Success({});
    }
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
    expect(find.text('Buy safely'), findsOneWidget);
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

  testWidgets('Find a product renders Google shops with call, directions and ask first', (tester) async {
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
    expect(find.text('Ask on WhatsApp'), findsOneWidget);
    expect(find.text('They have it, set up payment'), findsOneWidget);
    // The buyer sees what we understood before contacting anyone.
    expect(find.textContaining('Showing shops for', findRichText: true), findsOneWidget);
    expect(find.text('Pay via Cleer'), findsNothing);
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
    expect(find.text('Search a city, area or state'), findsOneWidget);
    expect(tester.widget<TextField>(find.byType(TextField).first).controller?.text, 'Laptop');
    await tester.tap(find.text('Ikeja'));
    await tester.pumpAndSettle(const Duration(seconds: 2));
    expect(repository.query, {'product': 'Laptop', 'city': 'Ikeja', 'state': 'Lagos', 'latitude': 6.6018, 'longitude': 3.3515, 'radiusKm': 10});
    expect(find.text('Ikeja, Lagos'), findsOneWidget);
    expect(find.text('Use my current location'), findsNothing);
    expect(find.text('1 within 10 km'), findsOneWidget);
  });

  testWidgets('changing the radius or the area waits for Search before searching again', (tester) async {
    final repository = _NearbyRepository();
    await _open(tester, repository);
    await tester.tap(find.text('Laptop'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Ikeja'));
    await tester.pumpAndSettle(const Duration(seconds: 2));
    expect(repository.query?['radiusKm'], 10);
    await tester.tap(find.text('100 km'));
    await tester.pumpAndSettle(const Duration(seconds: 2));
    expect(repository.query?['radiusKm'], 10, reason: 'no search until Search is pressed');
    expect(find.text('1 within 10 km'), findsOneWidget);
    expect(find.text('Press Search to update the results.'), findsOneWidget);
    await tester.tap(find.text('Ikeja, Lagos'));
    await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField).last, 'wus');
    await tester.pumpAndSettle();
    expect(find.text('Ikeja'), findsNothing);
    await tester.tap(find.text('Wuse'));
    await tester.pumpAndSettle(const Duration(seconds: 2));
    expect(repository.query?['city'], 'Ikeja');
    expect(find.text('Wuse, FCT Abuja'), findsOneWidget);
    await tester.tap(find.text('Search'));
    await tester.pumpAndSettle(const Duration(seconds: 2));
    expect(repository.query, {'product': 'Laptop', 'city': 'Wuse', 'state': 'Abuja', 'latitude': 9.0764, 'longitude': 7.4698, 'radiusKm': 100});
    expect(find.text('1 within 100 km'), findsOneWidget);
    expect(find.text('Press Search to update the results.'), findsNothing);
  });

  testWidgets('the back arrow goes home when the page was opened directly', (tester) async {
    await pumpScreen(
      tester,
      const NearbyStorefrontsScreen(),
      size: const Size(390, 1400),
      overrides: [
        growthRepositoryProvider.overrideWithValue(_NearbyRepository()),
        authUseCaseProvider.overrideWith(() => _NearbyAuth()),
      ],
      extraRoutes: [GoRoute(path: HomeRoute().location, builder: (_, _) => const Text('Home page'))],
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byIcon(PhosphorIconsRegular.arrowLeft).first);
    await tester.pumpAndSettle();
    expect(find.text('Home page'), findsOneWidget);
  });

  testWidgets('every state has a place to pick, listed by typing the state', (tester) async {
    for (final state in ['Taraba', 'Yobe', 'Jigawa', 'Kebbi', 'Zamfara', 'Bayelsa']) {
      expect(searchPlaces(state), isNotEmpty, reason: state);
    }
    expect(searchPlaces('Lagos').length, greaterThan(30));
    expect(nearestPlace(12.45, 4.20)?.label, 'Birnin Kebbi, Kebbi');
    expect(parentCity('ikeja'), 'Lagos');
    expect(parentCity('Wuse'), 'Abuja');
    expect(parentCity('Lagos'), isNull);
    expect(parentCity('Alaba Market'), isNull);
  });

  testWidgets('Ask on WhatsApp sends a plain question naming the item, with no link, and records the ask', (tester) async {
    final repository = _NearbyRepository(external: true);
    await _open(tester, repository, signedIn: true);
    await _search(tester);
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String?;
      return null;
    });
    // This device "has no WhatsApp", so the question is copied instead: the same text the chat would get.
    String? opened;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/url_launcher'), (call) async {
      opened = (call.arguments as Map)['url'] as String?;
      return false;
    });
    await tester.tap(find.text('Ask on WhatsApp'));
    await tester.pumpAndSettle();
    expect(opened, startsWith('https://wa.me/2348021234567?text='));
    expect(copied, startsWith('Hello, I found your shop on Google Maps. Do you have iPhone 13? How much is it? I’m in Alaba Market.'));
    expect(copied, isNot(contains('http')));
    expect(copied, isNot(contains('Cleer')));
    final ask = repository.requestCalls.where((c) => c.$1 == 'productRequestAsk').single.$2;
    expect(ask['item'], 'iPhone 13');
    expect(ask['area'], 'Alaba Market');
    expect((ask['shop'] as Map)['phone'], '+2348021234567');
    expect(find.text('Asked · ask again'), findsOneWidget);
  });

  test('"They have it, set up payment" opens Send funds with the item and the shop’s number', () {
    final location = setUpPaymentLocation(item: 'iPhone 13 Pro', phone: '+2348021234567', requestId: 'req1', shopKey: '+2348021234567');
    final uri = Uri.parse(location);
    expect(uri.path, '/agreements/create_agreement/send');
    expect(uri.queryParameters, {'item': 'iPhone 13 Pro', 'to': '+2348021234567', 'req': 'req1', 'shop': '+2348021234567'});
  });

  testWidgets('Your requests shows who was asked and records what each answered', (tester) async {
    final repository = _NearbyRepository(requests: [
      {'id': 'req1', 'item': 'iPhone 13', 'status': 'OPEN', 'shops': [
        {'key': '+2348021234567', 'name': 'Outside phone shop', 'phone': '+2348021234567', 'askedAt': DateTime.now().subtract(const Duration(minutes: 5)).toIso8601String(), 'state': 'ASKED'},
        {'key': '+2348021234568', 'name': 'Slow shop', 'phone': '+2348021234568', 'askedAt': DateTime.now().subtract(const Duration(hours: 1)).toIso8601String(), 'state': 'ASKED'},
      ]},
    ]);
    await _open(tester, repository, signedIn: true);
    await tester.pumpAndSettle();
    expect(find.text('Your requests'), findsOneWidget);
    expect(find.text('Asked 2 shops · no answer yet'), findsOneWidget);
    expect(find.text('Asked 5 min ago'), findsOneWidget);
    // After half an hour with no answer, Call and Remind come up for that shop only.
    expect(find.text('Remind'), findsOneWidget);
    expect(find.text('No reply for a while? Call, send a reminder, or ask another shop.'), findsOneWidget);
    await tester.tap(find.text('Has it').first);
    await tester.pumpAndSettle();
    expect(repository.requestCalls.where((c) => c.$1 == 'productRequestShop').single.$2, {'id': 'req1', 'shopKey': '+2348021234567', 'state': 'HAS_IT'});
    await tester.tap(find.text('Found it'));
    await tester.pumpAndSettle();
    expect(repository.requestCalls.where((c) => c.$1 == 'productRequestClose').single.$2, {'id': 'req1', 'reason': 'FOUND'});
  });

  testWidgets('an offer from a Cleer shop can be taken, viewed or turned down', (tester) async {
    final repository = _NearbyRepository(requests: [
      {'id': 'req1', 'item': 'iPhone 13', 'status': 'OPEN', 'wanted': true, 'sellersTold': 4, 'shops': [], 'offers': [
        {'id': 'o1', 'storeName': 'Kemi gadgets', 'handle': 'kemi-gadgets', 'price': 430000, 'note': 'UK used, with charger', 'state': 'OPEN', 'sellerCompleted': 12},
      ]},
    ]);
    await _open(tester, repository, signedIn: true);
    await tester.pumpAndSettle();
    expect(find.text('1 offer from Cleer shops'), findsOneWidget);
    expect(find.text('Kemi gadgets'), findsOneWidget);
    expect(find.text('₦430,000'), findsOneWidget);
    expect(find.text('“UK used, with charger”'), findsOneWidget);
    expect(find.text('View shop'), findsOneWidget);
    await tester.tap(find.text('No thanks'));
    await tester.pumpAndSettle();
    expect(repository.requestCalls.where((c) => c.$1 == 'wantedDeclineOffer').single.$2, {'id': 'req1', 'offerId': 'o1'});
    await tester.tap(find.text('Take offer · pay through Cleer'));
    await tester.pump();
    expect(repository.requestCalls.where((c) => c.$1 == 'wantedAcceptOffer').single.$2, {'id': 'req1', 'offerId': 'o1'});
  });

  testWidgets('a request not yet posted offers to ask Cleer shops too', (tester) async {
    final repository = _NearbyRepository(requests: [
      {'id': 'req1', 'item': 'iPhone 13', 'area': 'Ikeja', 'status': 'OPEN', 'shops': [
        {'key': '+2348021234567', 'name': 'Outside phone shop', 'phone': '+2348021234567', 'askedAt': DateTime.now().toIso8601String(), 'state': 'ASKED'},
      ]},
    ]);
    await _open(tester, repository, signedIn: true);
    await tester.pumpAndSettle();
    await tester.tap(find.text('Also ask Cleer shops near you'));
    await tester.pumpAndSettle();
    expect(find.text('Ask Cleer shops near you'), findsOneWidget);
    await tester.enterText(find.widgetWithText(TextField, 'Budget (optional)'), '450000');
    await tester.tap(find.text('Post to Cleer shops'));
    await tester.pumpAndSettle();
    expect(repository.requestCalls.where((c) => c.$1 == 'wantedPost').single.$2, {'item': 'iPhone 13', 'area': 'Ikeja', 'state': 'Lagos', 'budget': 450000});
    expect(find.text('Posted to 3 Cleer shops near you. Offers will show in Your requests.'), findsOneWidget);
  });

  testWidgets('signed out, no requests are fetched or shown', (tester) async {
    final repository = _NearbyRepository(requests: [{'id': 'req1', 'item': 'iPhone 13', 'status': 'OPEN', 'shops': []}]);
    await _open(tester, repository);
    await tester.pumpAndSettle();
    expect(find.text('Your requests'), findsNothing);
    expect(repository.requestCalls, isEmpty);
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
