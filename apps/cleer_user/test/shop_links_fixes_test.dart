// Seller tools, shop and link fixes (Dec 2026 walk-through): each test follows what a person taps.
import 'package:cleer/ui/storefront/widgets/edit_shop_screen.dart';
import 'dart:async';

import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/providers/payout_destination/payout_destination_provider.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/domain/use_cases/auth/auth_use_case.dart';
import 'package:cleer/ui/auth/auth_state.dart';
import 'package:cleer/ui/business/tools/real_promote.dart';
import 'package:cleer/ui/business/tools/staff_tools.dart';
import 'package:cleer/ui/business/widgets/business_books_screen.dart';
import 'package:cleer/ui/business/widgets/business_tools_screen.dart';
import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/core/widgets/share_text.dart';
import 'package:cleer/ui/payment_links/checkout/payment_link_checkout_screen.dart';
import 'package:cleer/ui/payment_links/widgets/create_payment_link_sheet.dart';
import 'package:cleer/ui/security/verify_link/verify_link_screen.dart';
import 'package:cleer/ui/storefront/widgets/listing_questions.dart';
import 'package:cleer/ui/storefront/widgets/my_storefront_screen.dart';
import 'package:cleer/ui/storefront/widgets/public_storefront_screen.dart';
import 'package:cleer/ui/storefront/widgets/storefront_shared.dart';
import 'package:cleer_api/cleer_api.dart' show growthRepositoryProvider, storefrontRepositoryProvider;
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_core/models/v5/v5_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/misc.dart' show Override;
import 'package:result_dart/result_dart.dart';

import 'screenshots/harness.dart';

class _GuestOff extends GuestMode {
  @override
  bool build() => false;
}

class _SignedOut extends AuthUseCase {
  @override
  FutureOr<AuthState> build() => const AuthState.signedOut();
}

class _SignedIn extends AuthUseCase {
  @override
  FutureOr<AuthState> build() => const AuthState.signedIn(identity: null);
}

class _NoProfile extends UserProfile {
  @override
  User? build() => null;
}

class _NamelessSeller extends UserProfile {
  @override
  User build() => const User(id: 'u1', identityId: 'u1', phoneNumber: '+2348030000000', firstName: '', lastName: '', flutterwaveCustomerId: '');
}

class _Banks extends UserPayoutDestinations {
  @override
  FutureOr<List<PayoutDestination>> build() => const [];
}

/// Records every shop action. Answers come from [answers]; an action with no answer fails as "not found".
class _Shop extends Fake implements StorefrontRepository {
  _Shop([this.answers = const {}]);
  final Map<String, Object> answers;
  final actions = <String>[];
  final payloads = <String, Map<String, dynamic>>{};
  @override
  Future<ResultDart<Map<String, dynamic>, DataFailure>> action(String action, [Map<String, dynamic> payload = const {}]) async {
    actions.add(action);
    payloads[action] = payload;
    final a = answers[action];
    if (a is DataFailure) return Failure(a);
    if (a is Map<String, dynamic>) return Success(a);
    return const Failure(DataFailure.unknown(code: 'NOT_FOUND', message: 'Not found'));
  }
}

class _Growth extends Fake implements GrowthRepository {
  _Growth({this.lookups = const []});
  /// Answers to public lookups, in order (the last one repeats); a DataFailure fails that call.
  List<Object?> lookups;
  var _lookup = 0;
  final calls = <String, Map<String, dynamic>>{};
  Map<String, dynamic> books = {'moneyIn': 24000, 'expenseTotal': 0, 'rows': [], 'expenses': []};

  @override
  Future<ResultDart<Object, DataFailure>> action(String action, [Map<String, dynamic> payload = const {}]) async {
    calls[action] = payload;
    return switch (action) {
      'createPaymentLink' => Success({'id': 'new', 'title': payload['title'], 'slug': 'logo-ab12', 'handle': 'ada', 'amount': payload['amount'], 'category': payload['category']}),
      'businessBooks' => Success(books),
      _ => const Success({'enabled': false}),
    };
  }

  @override
  Future<ResultDart<Object, DataFailure>> publicLookup(String kind, Map<String, dynamic> params) async {
    if (kind != 'paymentLink') return const Success({'recorded': false});
    final next = lookups[_lookup.clamp(0, lookups.length - 1)];
    _lookup++;
    if (next is DataFailure) return Failure(next);
    return Success(Box(next));
  }
}

const _shopFixture = Storefront(
  id: 'shop',
  ownerId: 'ada',
  handle: 'ada-shop',
  name: 'Ada Shop',
  status: 'LIVE',
  listings: [
    StoreListing(id: 'item', title: 'Ankara fabric', price: 2500, category: 'physical_goods', stock: 3, soldCount: 4),
    StoreListing(id: 'gone', title: 'Head wrap', price: 1500, category: 'physical_goods', stock: 0),
    StoreListing(id: 'bag', title: 'Beaded bag', price: 9000, category: 'physical_goods', stock: 2),
  ],
);

/// Pages a public visitor can be sent to, so the test can see where they land.
final _authRoutes = [
  GoRoute(path: '/create_account', builder: (_, s) => Scaffold(body: Text('Create account → ${s.uri.queryParameters['redirect-to']}'))),
  GoRoute(path: '/login', builder: (_, s) => Scaffold(body: Text('Log in → ${s.uri.queryParameters['redirect-to']}'))),
  GoRoute(path: '/check', builder: (_, _) => const Scaffold(body: Text('Free checker'))),
  GoRoute(path: '/shield', builder: (_, _) => const Scaffold(body: Text('Full Scam Shield'))),
];

Future<_Shop> _openShopSignedOut(WidgetTester tester) async {
  final shop = _Shop();
  await pumpScreen(
    tester,
    const PublicStorefrontScreen(handle: 'ada-shop'),
    size: const Size(390, 1400),
    overrides: [
      guestModeProvider.overrideWith(_GuestOff.new),
      authUseCaseProvider.overrideWith(_SignedOut.new),
      userProfileProvider.overrideWith(_NoProfile.new),
      storefrontRepositoryProvider.overrideWithValue(shop),
      growthRepositoryProvider.overrideWithValue(_Growth()),
      publicStorefrontProvider('ada-shop').overrideWith((ref) async => _shopFixture),
      sellerProfileProvider('ada-shop').overrideWith((ref) async => const SellerProfile(verified: true)),
      publicQuestionsProvider('item').overrideWith((ref) async => const []),
    ],
    extraRoutes: _authRoutes,
  );
  return shop;
}

/// A device or browser with no share sheet (sharing fails), with the clipboard recorded.
void _noShareSheet(WidgetTester tester, void Function(String) onCopy) {
  const share = MethodChannel('dev.fluttercommunity.plus/share');
  final m = tester.binding.defaultBinaryMessenger;
  m.setMockMethodCallHandler(share, (call) async => throw PlatformException(code: 'unavailable'));
  m.setMockMethodCallHandler(SystemChannels.platform, (call) async {
    if (call.method == 'Clipboard.setData') onCopy((call.arguments as Map)['text'] as String);
    return null;
  });
  addTearDown(() {
    m.setMockMethodCallHandler(share, null);
    m.setMockMethodCallHandler(SystemChannels.platform, null);
  });
}

void main() {
  group('a signed-out visitor on a shop page', () {
    testWidgets('Buy safely asks them to sign up and brings them back to the same item', (tester) async {
      final shop = await _openShopSignedOut(tester);
      await tester.tap(find.text('Buy safely with Cleer').first);
      await tester.pumpAndSettle();
      expect(find.text('Create a free account to continue'), findsOneWidget);
      expect(find.textContaining('Could not check your account limit'), findsNothing);
      await snap(tester, 'shop_signed_out_buy');
      await tester.tap(find.text('Create an account'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Create account → '), findsOneWidget);
      expect(find.textContaining('listing=item'), findsOneWidget);
      expect(shop.actions, isNot(contains('buyListing')));
    });

    testWidgets('Log in from the same sheet also comes back to the item', (tester) async {
      await _openShopSignedOut(tester);
      await tester.tap(find.text('Buy safely with Cleer').first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Log in'));
      await tester.pumpAndSettle();
      expect(find.textContaining('Log in → '), findsOneWidget);
      expect(find.textContaining('listing=item'), findsOneWidget);
    });

    testWidgets('a promo code, a restock alert and a question all ask for an account first', (tester) async {
      final shop = await _openShopSignedOut(tester);
      expect(shop.actions, isNot(contains('restockWatchStatus')), reason: 'nothing to look up for a visitor');

      await tester.tap(find.text('Have a promo code?'));
      await tester.pump();
      await tester.enterText(find.widgetWithText(TextField, 'Promo code'), 'SAVE10');
      await tester.pump();
      await tester.tap(find.text('Apply'));
      await tester.pumpAndSettle();
      expect(find.text('Create a free account to continue'), findsOneWidget);
      await tester.tap(find.text('Not now'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Tell me when it’s back'));
      await tester.pumpAndSettle();
      expect(find.text('Create a free account to continue'), findsOneWidget);
      await tester.tap(find.text('Not now'));
      await tester.pumpAndSettle();

      await tester.tap(find.text('Questions').first);
      await tester.pumpAndSettle();
      await tester.enterText(find.byType(TextField).last, 'Is it real wax print?');
      await tester.tap(find.text('Send'));
      await tester.pumpAndSettle();
      expect(find.text('Create a free account to continue'), findsOneWidget);
      expect(shop.actions, isEmpty, reason: 'no promo, alert or question call is made for a visitor');
    });
  });

  group('payment link checkout', () {
    const link = {'id': 'l1', 'title': 'Logo design', 'handle': 'ada', 'slug': 'logo-ab12', 'amount': 20000, 'active': true};

    testWidgets('a failed load offers Try again, not a scam warning', (tester) async {
      final growth = _Growth(lookups: [const DataFailure.unknown(code: 'NETWORK', message: 'No connection')]);
      await pumpScreen(tester, const PaymentLinkCheckoutScreen(handle: 'ada', slug: 'logo-ab12'), overrides: [
        growthRepositoryProvider.overrideWithValue(growth),
        userProfileProvider.overrideWith(_NoProfile.new),
        authUseCaseProvider.overrideWith(_SignedOut.new),
      ]);
      // Riverpod retries a failed load by itself for a while before showing the failure.
      for (var i = 0; i < 45; i++) {
        await tester.pump(const Duration(seconds: 1));
      }
      expect(find.text('Try again'), findsOneWidget);
      expect(find.text('Check a seller or link'), findsNothing);
      expect(find.text('This link isn’t available'), findsNothing);
      await snap(tester, 'link_checkout_failed_load');
      growth.lookups = [link];
      await tester.tap(find.text('Try again'));
      await settle(tester);
      expect(find.text('Logo design'), findsOneWidget);
    });

    testWidgets('a link that does not exist says so and offers the checker', (tester) async {
      await pumpScreen(tester, const PaymentLinkCheckoutScreen(handle: 'ada', slug: 'nope'), overrides: [
        growthRepositoryProvider.overrideWithValue(_Growth(lookups: [null])),
        userProfileProvider.overrideWith(_NoProfile.new),
        authUseCaseProvider.overrideWith(_SignedOut.new),
      ]);
      expect(find.text('This link isn’t available'), findsOneWidget);
      expect(find.text('Check a seller or link'), findsOneWidget);
    });

    testWidgets('PayBtn-8: a product the seller paused reads Out of stock', (tester) async {
      await pumpScreen(tester, const PaymentLinkCheckoutScreen(handle: 'ada', slug: 'logo-ab12'), overrides: [
        growthRepositoryProvider.overrideWithValue(_Growth(lookups: [{...link, 'active': false}])),
        userProfileProvider.overrideWith(_NoProfile.new),
        authUseCaseProvider.overrideWith(_SignedOut.new),
      ]);
      expect(find.text('Out of stock'), findsOneWidget);
      expect(find.text('This link is no longer active'), findsNothing);
    });
  });

  group('new payment link', () {
    Future<_Growth> open(WidgetTester tester) async {
      final growth = _Growth();
      await pumpScreen(
        tester,
        Builder(builder: (context) => Scaffold(body: Center(child: TextButton(onPressed: () => CreatePaymentLinkSheet.show(context), child: const Text('New link'))))),
        size: const Size(390, 1200),
        overrides: [growthRepositoryProvider.overrideWithValue(growth)],
        extraRoutes: [GoRoute(path: '/profile/payment_links/:id', builder: (_, _) => const Scaffold(body: Text('Link detail')))],
      );
      await tester.tap(find.text('New link'));
      await tester.pumpAndSettle();
      return growth;
    }

    SegmentedButton<String> kind(WidgetTester tester) => tester.widget<SegmentedButton<String>>(find.byKey(const ValueKey('payment-link-kind')));

    testWidgets('a buyer-enters-amount link is a service unless the seller says otherwise', (tester) async {
      final growth = await open(tester);
      expect(kind(tester).selected, {'physical_goods'});
      await tester.enterText(find.byType(TextField).first, 'Logo design');
      await tester.tap(find.text('Let buyer enter the amount'));
      await tester.pumpAndSettle();
      expect(kind(tester).selected, {'service_work'});
      expect(find.textContaining('approves the work'), findsOneWidget);
      await snap(tester, 'payment_link_kind_service');
      await tester.tap(find.text('Create link'));
      await tester.pumpAndSettle();
      expect(growth.calls['createPaymentLink']?['category'], 'service_work');
      expect(find.text('Link detail'), findsOneWidget);
    });

    testWidgets('a fixed-price service is saved as a service and offers no courier', (tester) async {
      final growth = await open(tester);
      await tester.enterText(find.byType(TextField).first, 'Hair braiding');
      await tester.tap(find.text('Service'));
      await tester.pumpAndSettle();
      expect(find.text('Offer courier delivery on this link'), findsNothing);
      await tester.enterText(find.byType(TextField).at(1), '15000');
      await tester.pump();
      await tester.tap(find.text('Create link'));
      await tester.pumpAndSettle();
      expect(growth.calls['createPaymentLink']?['category'], 'service_work');
      expect(growth.calls['createPaymentLink']?['amount'], 15000);
    });
  });

  testWidgets('Verify a link sends a signed-out visitor to the free checker, not sign-up', (tester) async {
    await pumpScreen(tester, const VerifyLinkScreen(), overrides: [
      authUseCaseProvider.overrideWith(_SignedOut.new),
      growthRepositoryProvider.overrideWithValue(_Growth()),
    ], extraRoutes: _authRoutes);
    await tester.tap(find.widgetWithText(ListTile, 'Scam Shield'));
    await tester.pumpAndSettle();
    expect(find.text('Free checker'), findsOneWidget);
  });

  testWidgets('Verify a link opens the full Scam Shield for a signed-in person', (tester) async {
    await pumpScreen(tester, const VerifyLinkScreen(), overrides: [
      authUseCaseProvider.overrideWith(_SignedIn.new),
      growthRepositoryProvider.overrideWithValue(_Growth()),
    ], extraRoutes: _authRoutes);
    await tester.tap(find.widgetWithText(ListTile, 'Scam Shield'));
    await tester.pumpAndSettle();
    expect(find.text('Full Scam Shield'), findsOneWidget);
  });

  group('Business tools for a signed-in seller', () {
    List<Override> real({Storefront? store, _Shop? shop}) => [
      guestModeProvider.overrideWith(_GuestOff.new),
      userProfileProvider.overrideWith(_NamelessSeller.new),
      growthRepositoryProvider.overrideWithValue(_Growth()),
      storefrontRepositoryProvider.overrideWithValue(shop ?? _Shop()),
      myStorefrontProvider.overrideWith((ref) async => store),
      sellerProfileProvider.overrideWith((ref, handle) async => SellerProfile(verified: true, completed: 12, reviews: [SellerReview(stars: 5, name: 'Tola', comment: 'Exactly like the photo')])),
      storefrontEligibilityProvider.overrideWith((ref) async => const StorefrontEligibility(eligible: false, ninVerified: true, completedCount: 2, trustScore: 50, lostDisputes: 0, missing: [])),
      userPayoutDestinationsProvider.overrideWith(_Banks.new),
    ];

    testWidgets('no sample names, and tiles promise only what the app does', (tester) async {
      await pumpScreen(tester, const BusinessToolsScreen(), size: const Size(390, 2200), overrides: [...real()]);
      await openAllTools(tester);
      expect(find.textContaining('Adaeze'), findsNothing);
      expect(find.text('AS'), findsNothing);
      expect(find.textContaining(RegExp(r'^Good (morning|afternoon|evening)$')), findsOneWidget);
      expect(find.text('Pay when the stock arrives'), findsOneWidget);
      expect(find.text('Pay suppliers in stages'), findsNothing);
      expect(find.text('Sales, expenses, profit'), findsOneWidget);
      expect(find.textContaining('tax'), findsNothing);
      await snap(tester, 'tools_hub_signed_in_no_name');
    });

    testWidgets('Voice, Pre-orders and Staff say to open a storefront first when there is none', (tester) async {
      await pumpScreen(tester, const BusinessToolsScreen(), size: const Size(390, 2200), overrides: [...real()], extraRoutes: [
        GoRoute(path: '/profile/storefront', builder: (_, _) => const Scaffold(body: Text('Storefront page'))),
      ]);
      await openAllTools(tester);
      for (final tile in ['Voice note to listing', 'Pre-orders', 'Staff']) {
        await tester.ensureVisible(find.text(tile));
        await tester.tap(find.text(tile));
        await tester.pumpAndSettle();
        expect(find.text('Open your storefront first'), findsOneWidget, reason: tile);
        expect(find.textContaining('Tap Add product'), findsNothing);
        if (tile != 'Staff') {
          await tester.tap(find.text('Not now'));
          await tester.pumpAndSettle();
        }
      }
      await snap(tester, 'tools_open_store_first');
      await tester.tap(find.text('Open my storefront'));
      await tester.pumpAndSettle();
      expect(find.text('Storefront page'), findsOneWidget);
    });

    testWidgets('with a storefront, Voice, Pre-orders and Bookings open the new-listing form for that tool', (tester) async {
      for (final (tile, add) in [('Voice note to listing', 'voice'), ('Pre-orders', 'pre')]) {
        await pumpScreen(tester, const BusinessToolsScreen(), size: const Size(390, 2200), overrides: [...real(store: _shopFixture)], extraRoutes: [
          GoRoute(path: '/profile/storefront', builder: (_, s) => Scaffold(body: Text('Storefront page ${s.uri.queryParameters['add']}'))),
        ]);
        await openAllTools(tester);
        await tester.ensureVisible(find.text(tile));
        await tester.tap(find.text(tile));
        await tester.pumpAndSettle();
        expect(find.text('Storefront page $add'), findsOneWidget, reason: tile);
      }
    });

    testWidgets('the storefront opened from the Pre-orders tile shows a new listing with pre-order already on', (tester) async {
      int switchesOn() => tester.widgetList<SwitchListTile>(find.byType(SwitchListTile)).where((s) => s.value).length;
      // Opened the ordinary way, the form starts with pre-order off.
      await pumpScreen(tester, const MyStorefrontScreen(), size: const Size(390, 1800), overrides: [...real(store: _shopFixture)]);
      await tester.pumpAndSettle();
      expect(find.text('New listing'), findsNothing);
      await tester.tap(find.text('Add listing').last);
      await tester.pumpAndSettle();
      final plain = switchesOn();
      await pumpScreen(tester, const MyStorefrontScreen(startAdd: 'pre'), size: const Size(390, 1800), overrides: [...real(store: _shopFixture)]);
      await tester.pumpAndSettle();
      expect(find.text('New listing'), findsOneWidget);
      expect(switchesOn(), plain + 1);
    });

    testWidgets('Promote makes posts from the seller’s real sales and shares them', (tester) async {
      String? copied;
      _noShareSheet(tester, (text) => copied = text);
      await pumpScreen(tester, const BusinessToolsScreen(), size: const Size(390, 2200), overrides: [...real(store: _shopFixture)]);
      await openAllTools(tester);
      await tester.ensureVisible(find.text('Promote'));
      await tester.tap(find.text('Promote'));
      await tester.pumpAndSettle();
      expect(find.text('12 finished sales on Cleer'), findsOneWidget);
      expect(find.text('Seller badge'), findsNothing);
      await snap(tester, 'tools_promote_real');
      await tester.tap(find.text('Best seller'));
      await tester.pumpAndSettle();
      expect(find.text('Ankara fabric'), findsOneWidget);
      expect(find.textContaining('4 sold on Cleer'), findsOneWidget);
      await tester.tap(find.text('Reviews'));
      await tester.pumpAndSettle();
      expect(find.text('“Exactly like the photo”'), findsOneWidget);
      // No share sheet in the test: the post is copied instead, never an email draft.
      await tester.tap(find.text('Post now'));
      await tester.pumpAndSettle();
      expect(copied, contains('Exactly like the photo'));
      expect(copied, contains(_shopFixture.url));
      expect(find.textContaining('Copied. Paste it'), findsOneWidget);
    });

    test('Promote leaves out a post with nothing real behind it', () {
      final posts = promoPosts(const Storefront(id: 's', ownerId: 'u', handle: 'new', name: 'New Shop', status: 'LIVE'), const SellerProfile(), DateTime.now());
      expect(posts, isEmpty);
    });

    testWidgets('Staff without a storefront explains how to open one, with no invite button', (tester) async {
      await pumpScreen(tester, const RealStaffScreen(), size: const Size(390, 1200), overrides: [...real()]);
      expect(find.text('Open your storefront first'), findsOneWidget);
      expect(find.textContaining('couldn'), findsNothing);
      expect(find.text('Invite a team member'), findsNothing);
    });
  });

  group('My books', () {
    Future<void> open(WidgetTester tester, num moneyIn, num spent) async {
      final growth = _Growth()..books = {'moneyIn': moneyIn, 'expenseTotal': spent, 'rows': [], 'expenses': []};
      await pumpScreen(tester, const BusinessBooksScreen(), overrides: [
        userProfileProvider.overrideWith(_NoProfile.new),
        growthRepositoryProvider.overrideWithValue(growth),
      ]);
    }

    testWidgets('shows profit as sales minus expenses', (tester) async {
      await open(tester, 24000, 4000);
      expect(find.text('Profit (sales minus expenses)'), findsOneWidget);
      final row = tester.widget<ListTile>(find.byKey(const ValueKey('books-profit')));
      expect((row.trailing as Text).data, '₦20,000.00');
      await snap(tester, 'books_profit');
    });

    testWidgets('a month that spent more than it made shows a loss', (tester) async {
      await open(tester, 1000, 4000);
      expect(find.text('Loss (expenses more than sales)'), findsOneWidget);
      final row = tester.widget<ListTile>(find.byKey(const ValueKey('books-profit')));
      expect((row.trailing as Text).data, '-₦3,000.00');
    });
  });

  group('the seller’s own storefront', () {
    _Shop shop({bool customersFail = false}) => _Shop({
          'storefrontSalesFunnel': {'checkouts': 3, 'funded': 1, 'awaitingPayment': 0},
          if (!customersFail) 'storefrontCustomers': {'buyers': 4, 'repeatBuyers': 1, 'quietBuyers': 0},
          'myListingQuestions': {
            'questions': [
              {'id': 'q1', 'listingId': 'item', 'listingTitle': 'Ankara fabric', 'question': 'Is it real wax print?', 'answer': null},
            ],
          },
          'warmLeads': {'leads': []},
          'promoGet': {'promo': null},
          'boostInfo': {'price': 2000, 'balance': 5000, 'days': 7},
          'boostListing': {'boostedUntil': '2026-12-11T00:00:00Z'},
        });

    Future<_Shop> open(WidgetTester tester, {bool customersFail = false}) async {
      final s = shop(customersFail: customersFail);
      await pumpScreen(tester, const MyStorefrontScreen(), size: const Size(390, 1800), overrides: [
        guestModeProvider.overrideWith(_GuestOff.new),
        userProfileProvider.overrideWith(_NamelessSeller.new),
        storefrontRepositoryProvider.overrideWithValue(s),
        growthRepositoryProvider.overrideWithValue(_Growth()),
        myStorefrontProvider.overrideWith((ref) async => _shopFixture),
        sellerProfileProvider.overrideWith((ref, handle) async => const SellerProfile(verified: true, completed: 12)),
        sellerCardProfileProvider.overrideWith((ref, handle) async => const SellerProfile(verified: true, completed: 12)),
      ]);
      return s;
    }

    testWidgets('the seller card, buyer questions and bundles can be reached', (tester) async {
      await open(tester);
      await snap(tester, 'my_store_shop');
      expect(find.text('1 waiting for an answer'), findsOneWidget);
      await tester.tap(find.text('Questions from buyers'));
      await tester.pumpAndSettle();
      expect(find.text('Is it real wax print?'), findsOneWidget);
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();

      await tester.tap(find.byKey(const ValueKey('shop-make-bundle')));
      await tester.pumpAndSettle();
      expect(find.text('New bundle'), findsOneWidget);
      await tester.tapAt(const Offset(10, 10));
      await tester.pumpAndSettle();

      await tester.tap(find.byTooltip('Seller card'));
      await tester.pumpAndSettle();
      expect(find.text('Your seller card'), findsOneWidget);
    });

    testWidgets('a product can be boosted from its menu after seeing the price', (tester) async {
      final s = await open(tester);
      await tester.tap(find.byType(PopupMenuButton<String>).first);
      await tester.pumpAndSettle();
      await tester.tap(find.text('Boost'));
      await tester.pumpAndSettle();
      expect(find.text('Boost Ankara fabric'), findsOneWidget);
      await tester.tap(find.textContaining('Pay ₦2,000'));
      await tester.pumpAndSettle();
      expect(s.payloads['boostListing'], {'listingId': 'item'});
    });

    testWidgets('Grow lists built tools as working and only unbuilt ones as coming soon', (tester) async {
      await open(tester);
      await tester.tap(find.text('Grow'));
      await settle(tester);
      // The About quick win opens the shop details editor.
      final about = find.widgetWithText(FilledButton, 'About');
      await tester.ensureVisible(about);
      await tester.tap(about);
      await tester.pumpAndSettle();
      expect(find.byType(EditShopScreen), findsOneWidget);
      await tester.pageBack();
      await tester.pumpAndSettle();

      await tester.ensureVisible(find.widgetWithText(KitChip, 'Offers'));
      await tester.tap(find.widgetWithText(KitChip, 'Offers'));
      await settle(tester);
      expect(find.byKey(const ValueKey('grow-make-bundle')), findsOneWidget);

      // Each tool has its own named section; nothing is tucked under "More".
      expect(find.widgetWithText(KitChip, 'More'), findsNothing);
      Future<void> chip(String name) async {
        await tester.ensureVisible(find.byKey(ValueKey('grow-chip-$name')));
        await tester.tap(find.byKey(ValueKey('grow-chip-$name')));
        await settle(tester);
      }

      await chip('leads');
      await snap(tester, 'my_store_grow_leads');
      expect(find.text('Warm leads · last 14 days'), findsOneWidget);
      expect(find.textContaining('One reminder a week'), findsOneWidget);
      await chip('boost');
      expect(find.text('Boost on Cleer search'), findsOneWidget);
      await chip('listings');
      await snap(tester, 'my_store_grow_listings');
      expect(find.text('Questions on your listings'), findsOneWidget);
      expect(find.text('Is it real wax print?'), findsOneWidget);
      expect(find.text('Product videos'), findsOneWidget);
      // Import products works now, so nothing in Grow says "coming soon".
      expect(find.byKey(const Key('grow-import')), findsOneWidget);
      expect(find.text('COMING SOON'), findsNothing);
    });

    testWidgets('buyers that fail to load show an error with Try again, not dashes', (tester) async {
      final s = await open(tester, customersFail: true);
      await tester.tap(find.text('Grow'));
      await settle(tester);
      expect(find.text('We couldn’t load your buyers.'), findsOneWidget);
      final before = s.actions.where((a) => a == 'storefrontCustomers').length;
      await tester.tap(find.text('Try again').first);
      await settle(tester);
      expect(s.actions.where((a) => a == 'storefrontCustomers').length, before + 1);
    });
  });

  testWidgets('a share with no share sheet copies the words and says so', (tester) async {
    String? copied;
    _noShareSheet(tester, (text) => copied = text);
    await pumpScreen(tester, Builder(builder: (context) => Scaffold(body: Center(child: TextButton(onPressed: () => shareText(context, 'Pay me safely: https://example.test/p/ada/x'), child: const Text('Share'))))));
    await tester.tap(find.text('Share'));
    await tester.pumpAndSettle();
    expect(copied, 'Pay me safely: https://example.test/p/ada/x');
    expect(find.text('Copied. Paste it into WhatsApp or anywhere you want to share it.'), findsOneWidget);
  });
}
