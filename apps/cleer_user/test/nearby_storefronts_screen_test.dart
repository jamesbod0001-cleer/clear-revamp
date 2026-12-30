import 'package:cleer/domain/use_cases/auth/auth_use_case.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/auth/auth_state.dart';
import 'package:cleer_core/models/auth_identity/auth_identity.dart';
import 'package:cleer/ui/common/voice_reply.dart';
import 'package:cleer/ui/storefront/voice/ava_session.dart';
import 'package:cleer/ui/storefront/find/find_area_store.dart';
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
  _NearbyRepository({this.empty = false, this.external = false, this.requests = const [], this.found, this.similar = false, this.cleerAsks = false});

  /// Cleer can ask shops for the buyer here (the server says so on a signed-in search).
  final bool cleerAsks;

  /// The search also returns an item that is only similar, and a shop the search named.
  final bool similar;

  /// What Ava's shop check answers. When set, the outside shop is one she can check online.
  final Map<String, dynamic>? found;
  Map<String, dynamic>? shopCheck;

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
    if (action == 'shopProducts') {
      shopCheck = payload;
      return Success({'found': found ?? const {}, 'checked': payload['shops']});
    }
    actionCalled = action;
    final r = await publicLookup('nearbyStorefronts', payload);
    return cleerAsks ? Success({...r.getOrThrow() as Map, 'cleerAsks': true}) : r;
  }

  @override
  Future<ResultDart<Object, DataFailure>> publicLookup(
    String kind,
    Map<String, dynamic> params,
  ) async {
    expect(kind, 'nearbyStorefronts');
    query = params;
    if (external) {
      return Success({
        'searchTerm': 'iphone 13',
        'radiusKm': null,
        'sellers': [],
        'businesses': [
          {
            if (found != null) ...{'id': 'ChIJoutsideshop1', 'online': true},
            if (cleerAsks) 'id': 'ChIJoutsideshop1',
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
    if (similar) return const Success(_withSimilar);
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

/// A search with one exact item, one that is only similar, and a shop found by its name.
const _withSimilar = {
  'searchTerm': 'wig',
  'radiusKm': null,
  'sellers': [
    {'handle': 'kemi-beauty', 'name': 'Kemi Beauty', 'product': 'Curly wig', 'listingId': 'l1', 'city': 'Ikeja', 'completed': 4, 'price': 30000, 'match': 'exact'},
    {'handle': 'tola-hair', 'name': 'Tola Hair', 'product': 'Bone straight 22 inches', 'listingId': 'l2', 'city': 'Ikeja', 'completed': 9, 'price': 45000, 'match': 'similar'},
  ],
  'shops': [
    {'handle': 'wig-palace', 'name': 'Zainab’s Wig Palace', 'city': 'Ikeja', 'logo': null, 'items': 6, 'distanceKm': null, 'completed': 3, 'newSeller': false},
  ],
  'businesses': [],
  'externalStatus': 'ready',
};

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
  avaTests();
  testWidgets('items that are only similar go under their own heading, and a shop the search named shows as a shop', (tester) async {
    await _open(tester, _NearbyRepository(similar: true));
    await tester.pumpAndSettle();
    await _search(tester);
    expect(find.text('1 in Alaba Market'), findsOneWidget, reason: 'only the item that was named is counted');
    final exact = tester.getTopLeft(find.text('Curly wig')).dy;
    final heading = tester.getTopLeft(find.byKey(const ValueKey('find-similar-heading'))).dy;
    final similar = tester.getTopLeft(find.text('Bone straight 22 inches')).dy;
    final shops = tester.getTopLeft(find.byKey(const ValueKey('find-shops-heading'))).dy;
    expect(find.text('Similar items near you'), findsOneWidget);
    expect(exact < heading && heading < similar && similar < shops, isTrue, reason: 'named item, then similar, then shops');
    expect(find.text('Shops with this name'), findsOneWidget);
    expect(find.text('Zainab’s Wig Palace'), findsOneWidget);
    expect(find.text('Ikeja · 6 items · 3 deals'), findsOneWidget);
    expect(find.text('ZW'), findsOneWidget, reason: 'initials when the shop has no picture');
    await snap(tester, 'find_similar');
    expect(tester.takeException(), isNull);
  });

  testWidgets('Find a product shows a protected Cleer result first', (tester) async {
    final repository = _NearbyRepository();
    await _open(tester, repository);
    await tester.pumpAndSettle();
    expect(find.text('Type it or tap the mic'), findsOneWidget);
    expect(find.text('Set your area'), findsOneWidget);
    expect(find.text('Try'), findsOneWidget);
    expect(find.text('How Find works'), findsOneWidget);
    await _search(tester);
    expect(repository.query, {'product': 'iPhone 13', 'kind': 'product', 'city': 'Alaba Market'});
    expect(find.text('On Cleer · protected'), findsOneWidget);
    expect(find.text('1 in Alaba Market'), findsOneWidget);
    expect(find.text('Phone store'), findsOneWidget);
    // As drawn: the distance first, then deals. The city is only shown for a shop that shared no location.
    expect(find.text('About 2 km away · 12 deals'), findsOneWidget);
    expect(find.textContaining('175,000'), findsWidgets);
    expect(find.text('2 left'), findsOneWidget);
    expect(find.text('View store'), findsOneWidget);
    expect(find.text('Buy safely with Cleer'), findsOneWidget);
    expect(find.byKey(const ValueKey('find-external-title')), findsNothing);
    expect(find.text('How Find works'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Find a product does not hand off an empty search to Google', (tester) async {
    final repository = _NearbyRepository(empty: true);
    await _open(tester, repository);
    await _search(tester);
    expect(find.text('No Cleer seller has this in Alaba Market yet. Try a wider area or another name for it.'), findsOneWidget);
    // Google unavailable: a visible notice, never an empty "Found 0 shops nearby".
    expect(find.byKey(const ValueKey('find-external-unavailable')), findsOneWidget);
    expect(find.text('Shops outside Cleer aren’t available right now. Try again later, or ask Cleer sellers near you below.'), findsOneWidget);
    expect(find.textContaining('Found 0 shops'), findsNothing);
    expect(find.text('On Cleer · protected'), findsNothing);
    expect(find.byKey(const ValueKey('find-external-title')), findsNothing);
  });

  testWidgets('Find a product renders Google shops with call, directions and ask first', (tester) async {
    final repository = _NearbyRepository(external: true);
    await _open(tester, repository, signedIn: true);
    await _search(tester);
    expect(repository.actionCalled, 'nearbySearch');
    expect(find.text('No Cleer seller has this in Alaba Market yet. We checked shops near you instead.'), findsOneWidget);
    expect(find.text('Nearby, not on Cleer · 1 shop'), findsOneWidget);
    expect(find.text('From Google · prices not shown'), findsOneWidget);
    expect(find.text('Outside phone shop'), findsOneWidget);
    expect(find.text('Lagos · 1.1 km'), findsOneWidget);
    expect(find.text('4.3 (126 reviews) · Open now'), findsOneWidget);
    expect(find.text('Not protected'), findsOneWidget);
    expect(find.text('Call'), findsOneWidget);
    expect(find.text('Directions'), findsOneWidget);
    expect(find.text('Ask on WhatsApp'), findsOneWidget);
    // The warning names the button, in one sentence, as the board has it.
    expect(
      find.textContaining('Cleer can’t protect money you send straight to these shops. Tap Pay via Cleer on a shop to send it a secure link, so your money stays held until you have the item.', findRichText: true),
      findsOneWidget,
    );
    expect(find.text('Pay via Cleer'), findsOneWidget);
    // The buyer sees what we understood before contacting anyone.
    expect(find.byKey(const ValueKey('find-looking-for')), findsOneWidget);
    expect(find.text('On Cleer · protected'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  group('opened with an item already filled in', () {
    Future<_NearbyRepository> open(WidgetTester tester, {String? area, FindAreaStore? store}) async {
      final repository = _NearbyRepository();
      await pumpScreen(tester, NearbyStorefrontsScreen(initialQuery: 'Laptop', initialArea: area), size: const Size(390, 1400), overrides: [
        growthRepositoryProvider.overrideWithValue(repository),
        authUseCaseProvider.overrideWith(() => _NearbyAuth()),
        findAreaStoreProvider.overrideWithValue(store ?? FindAreaStore.memory()),
      ]);
      await tester.pumpAndSettle(const Duration(seconds: 4));
      return repository;
    }

    testWidgets('searches at once in the area last used on this device, and remembers a new one', (tester) async {
      final store = FindAreaStore.memory();
      await store.save(typed: 'Surulere');
      final repository = await open(tester, store: store);
      expect(repository.query?['product'], 'Laptop');
      expect(repository.query?['city'], 'Surulere');
      expect(find.text('Use my current location'), findsNothing);
    });

    testWidgets('a place picked from the list is remembered with its point', (tester) async {
      final store = FindAreaStore.memory();
      await store.save(label: 'Ikeja, Lagos', area: 'Ikeja', latitude: 6.6018, longitude: 3.3515);
      final repository = await open(tester, store: store);
      expect(repository.query, {'product': 'Laptop', 'kind': 'product', 'city': 'Ikeja', 'state': 'Lagos', 'latitude': 6.6018, 'longitude': 3.3515, 'radiusKm': 10});
    });

    testWidgets('searches in the area the link names', (tester) async {
      final repository = await open(tester, area: 'Yaba');
      expect(repository.query?['city'], 'Yaba');
    });

    testWidgets('with no area known it asks where, then searches and remembers the place picked', (tester) async {
      final store = FindAreaStore.memory();
      final repository = await open(tester, store: store);
      expect(repository.query, isNull);
      expect(find.text('Use my current location'), findsOneWidget);
      await tester.tap(find.text('Ikeja'));
      await tester.pumpAndSettle(const Duration(seconds: 2));
      expect(repository.query?['city'], 'Ikeja');
      expect((await store.load())?['area'], 'Ikeja');
    });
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
    expect(repository.query, {'product': 'Laptop', 'kind': 'product', 'city': 'Ikeja', 'state': 'Lagos', 'latitude': 6.6018, 'longitude': 3.3515, 'radiusKm': 10});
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
    expect(repository.query, {'product': 'Laptop', 'kind': 'product', 'city': 'Wuse', 'state': 'Abuja', 'latitude': 9.0764, 'longitude': 7.4698, 'radiusKm': 100});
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

  testWidgets('Ava checks an outside shop’s own site and shows the exact product, its price and where to see it', (tester) async {
    final repository = _NearbyRepository(external: true, found: {
      'ChIJoutsideshop1': {'source': 'website', 'title': 'Apple iPhone 13 128GB Blue', 'price': 650000, 'imageUrl': null, 'link': 'https://outsideshop.example/p/iphone-13'},
    });
    await _open(tester, repository, signedIn: true);
    await _search(tester);
    // Shops are named by id only; the app never sends an address for the server to read.
    expect(repository.shopCheck, {'product': 'iPhone 13', 'shops': ['ChIJoutsideshop1']});
    expect(find.text('Ava found it at 1 shop.'), findsOneWidget);
    expect(find.text('Ava found this · On their website'), findsOneWidget);
    expect(find.text('Apple iPhone 13 128GB Blue'), findsOneWidget);
    expect(find.text('₦650,000'), findsOneWidget);
    expect(find.text('Price on their site. Confirm with the shop.'), findsOneWidget);
    await snap(tester, 'ava_found_at_shop');
    final opened = <String>[];
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String?;
      return null;
    });
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(const MethodChannel('plugins.flutter.io/url_launcher'), (call) async {
      opened.add((call.arguments as Map)['url'] as String);
      return call.method == 'canLaunch' ? true : !opened.last.contains('?text=');
    });
    await tester.tap(find.byKey(const ValueKey('shop-found-see')));
    await tester.pumpAndSettle();
    expect(opened.last, 'https://outsideshop.example/p/iphone-13');
    await tester.ensureVisible(find.byKey(const ValueKey('shop-catalogue')));
    await tester.tap(find.byKey(const ValueKey('shop-catalogue')));
    await tester.pumpAndSettle();
    expect(opened.last, 'https://wa.me/c/2348021234567');
    // The question to the shop is now about that exact product, with the shop's own link.
    await tester.tap(find.text('Ask on WhatsApp'));
    await tester.pumpAndSettle();
    expect(copied, startsWith('Hello, I saw this on your page: Apple iPhone 13 128GB Blue (https://outsideshop.example/p/iphone-13). Do you still have it? How much is it?'));
    expect(tester.takeException(), isNull);
  });

  testWidgets('a shop where Ava finds nothing keeps its plain card', (tester) async {
    final none = _NearbyRepository(external: true, found: const {});
    await _open(tester, none, signedIn: true);
    await _search(tester);
    expect(none.shopCheck, isNotNull);
    expect(find.byKey(const ValueKey('shop-found')), findsNothing);
    expect(find.byKey(const ValueKey('ava-shop-check')), findsNothing);
    expect(find.text('Ask on WhatsApp'), findsOneWidget);
  });

  testWidgets('a signed-out visitor’s search checks no shops', (tester) async {
    final out = _NearbyRepository(external: true, found: const {'ChIJoutsideshop1': {'source': 'website', 'title': 'x', 'link': 'https://a.example/'}});
    await _open(tester, out);
    await _search(tester);
    expect(out.shopCheck, isNull);
    expect(find.byKey(const ValueKey('shop-found')), findsNothing);
  });

  test('a found product from a page that is not https is never offered', () {
    expect(askShopMessage(item: 'wig', found: 'Wig 18 inches', link: null), startsWith('Hello, I found your shop on Google Maps. Do you have wig?'));
  });

  test('"Pay via Cleer" opens Send funds with the item and the shop’s number', () {
    final location = setUpPaymentLocation(item: 'iPhone 13 Pro', phone: '+2348021234567', requestId: 'req1', shopKey: '+2348021234567');
    final uri = Uri.parse(location);
    expect(uri.path, '/agreements/create_agreement/send');
    expect(uri.queryParameters, {'item': 'iPhone 13 Pro', 'to': '+2348021234567', 'req': 'req1', 'shop': '+2348021234567'});
  });

  testWidgets('where Cleer can ask for the buyer, one tap sends the shop by its place id only, never a phone number', (tester) async {
    final repository = _NearbyRepository(external: true, cleerAsks: true);
    await _open(tester, repository, signedIn: true);
    await _search(tester);
    await tester.ensureVisible(find.byKey(const ValueKey('shop-ask-for-me')));
    await tester.tap(find.byKey(const ValueKey('shop-ask-for-me')));
    await tester.pumpAndSettle();
    final ask = repository.requestCalls.where((c) => c.$1 == 'productRequestAskForMe').single.$2;
    expect(ask['item'], 'iPhone 13');
    expect(ask['placeId'], 'ChIJoutsideshop1');
    expect(ask.containsKey('phone'), isFalse);
    expect(ask.containsKey('shop'), isFalse);
    expect(find.byKey(const ValueKey('shop-cleer-asked')), findsOneWidget);
    expect(find.text('Ask on WhatsApp'), findsOneWidget, reason: 'the buyer can still ask from their own WhatsApp');
  });

  testWidgets('where Cleer cannot ask, there is no such button', (tester) async {
    await _open(tester, _NearbyRepository(external: true), signedIn: true);
    await _search(tester);
    expect(find.byKey(const ValueKey('shop-ask-for-me')), findsNothing);
  });

  testWidgets('Your requests shows what a shop wrote back to Cleer, and when Cleer could not reach it', (tester) async {
    final at = DateTime.now().subtract(const Duration(minutes: 5)).toIso8601String();
    await _open(tester, _NearbyRepository(requests: [
      {'id': 'req1', 'item': 'iPhone 13', 'status': 'OPEN', 'shops': [
        {'key': '+2348021234567', 'name': 'Outside phone shop', 'phone': '+2348021234567', 'askedAt': at, 'state': 'HAS_IT', 'cleerAskedAt': at, 'reply': 'Yes, 128GB is 650k'},
        {'key': '+2348021234568', 'name': 'Waiting shop', 'phone': '+2348021234568', 'askedAt': at, 'state': 'ASKED', 'cleerAskedAt': at},
        {'key': '+2348021234569', 'name': 'Unreached shop', 'phone': '+2348021234569', 'askedAt': at, 'state': 'ASKED', 'cleerAskedAt': at, 'cleerFailed': true},
      ]},
    ]), signedIn: true);
    await tester.pumpAndSettle();
    expect(find.text('They said: “Yes, 128GB is 650k”'), findsOneWidget);
    expect(find.text('Cleer asked this shop on WhatsApp for you. We’ll tell you when they reply.'), findsOneWidget);
    expect(find.text('Cleer couldn’t reach this shop on WhatsApp. Call them, or ask on WhatsApp yourself.'), findsOneWidget);
    expect(find.text('Set up payment'), findsOneWidget);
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

/// Find a product opened with what Ava worked out with the buyer (from the home mic).
Future<void> _openWithAva(WidgetTester tester, _NearbyRepository repository, AvaResult ava) => pumpScreen(
      tester,
      NearbyStorefrontsScreen(ava: ava),
      size: const Size(390, 1400),
      overrides: [
        growthRepositoryProvider.overrideWithValue(repository),
        authUseCaseProvider.overrideWith(() => _NearbyAuth()),
        voiceReplyProvider.overrideWithValue(VoiceReply.silent()),
      ],
    );

void avaTests() {
  testWidgets('what Ava worked out is searched on opening: the area she heard, the details as chips, over-budget listings tucked away', (tester) async {
    final repository = _NearbyRepository();
    await _openWithAva(tester, repository, AvaResult(product: 'iPhone 13', details: const {'condition': 'Used', 'budget': '150k'}, place: placeNamed('Lekki')));
    await tester.pumpAndSettle(const Duration(seconds: 4));
    expect(repository.query!['product'], 'iPhone 13 Used');
    expect(repository.query!['city'], 'Lekki');
    expect(find.byKey(const ValueKey('ava-details')), findsOneWidget);
    expect(find.text('Up to ₦150,000'), findsOneWidget);
    // The one Cleer listing is ₦175,000 on sale: above the ₦150,000 budget, so it is hidden until asked for.
    expect(find.text('Phone store'), findsNothing);
    expect(find.text('1 on Cleer above your budget is hidden'), findsOneWidget);
    await tester.tap(find.text('Show'));
    await tester.pumpAndSettle();
    expect(find.text('Phone store'), findsOneWidget);
  });

  testWidgets('when Ava was not sure, her words go in the box to correct and nothing is searched', (tester) async {
    final repository = _NearbyRepository();
    await _openWithAva(tester, repository, const AvaResult(product: 'week', needsEdit: true, note: AvaLines.checkHeard));
    await tester.pumpAndSettle(const Duration(seconds: 4));
    expect(repository.query, isNull);
    expect(find.text(AvaLines.checkHeard), findsOneWidget);
    expect(tester.widget<TextField>(find.byType(TextField).first).controller!.text, 'week');
  });

  testWidgets('with no area known and “Pick area” chosen, the area list opens and the search waits for it', (tester) async {
    final repository = _NearbyRepository();
    await _openWithAva(tester, repository, const AvaResult(product: 'wig', pickArea: true));
    await tester.pumpAndSettle(const Duration(seconds: 4));
    expect(repository.query, isNull);
    expect(find.text('Use my current location'), findsOneWidget);
  });
}
