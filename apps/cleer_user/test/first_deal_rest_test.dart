import 'dart:async';

import 'package:cleer/domain/policies/first_deal.dart';
import 'package:cleer/domain/providers/agreement/agreement_provider.dart';
import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/providers/guest/sample_data.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/domain/providers/v6/v6_providers.dart';
import 'package:cleer/ui/agreements/agreement_details/widgets/rate_counterparty_sheet.dart';
import 'package:cleer/ui/agreements/agreement_details/widgets/rate_prompt.dart';
import 'package:cleer/ui/agreements/agreements/view_model/agreements_view_model.dart';
import 'package:cleer/ui/core/format/naira.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/first_deal/first_deal_done_screen.dart';
import 'package:cleer/ui/home/home/widgets/home_returning.dart';
import 'package:cleer/ui/levels/widgets/levels_screen.dart';
import 'package:cleer/ui/storefront/reorder/reorder_screen.dart';
import 'package:cleer_api/cleer_api.dart' show growthRepositoryProvider;
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_core/models/paginated_list/paginated_list.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:hooks_riverpod/misc.dart';
import 'package:result_dart/result_dart.dart';

import 'screenshots/harness.dart';

/// The rest of the first-deal journey: the step-by-step guide, "First deal done", and what Home adds for someone who
/// has used Cleer before. Sample data stands in for the server; every figure on the pages is read from the deal or
/// from the shared rules.

final _now = DateTime.now();
final _sample = SampleData.ongoingAgreements.first;
const _nigerian = '+2348012345678';
const _british = '+447911123456';

User _person(String phone) => SampleData.guestUser.copyWith(id: 'me', firstName: 'Tunde', lastName: 'Ade', phoneNumber: phone);

Agreement _deal({
  String id = 'd1',
  AgreementStatus status = AgreementStatus.inProgress,
  bool buyer = true,
  AgreementCategory category = AgreementCategory.physicalGoods,
  String? goodsDestination,
  DateTime? createdAt,
  bool shopOrder = false,
  bool iMadeIt = true,
  DateTime? checkEnds,
  DateTime? due,
}) =>
    _sample.copyWith(
      id: id,
      shortCode: '7KQ2M',
      amount: 450000,
      description: 'iPhone 13, 128 GB, Midnight',
      status: status,
      category: category,
      senderId: buyer ? 'me' : 'other',
      recipientId: buyer ? 'other' : 'me',
      initiatorId: iMadeIt ? 'me' : 'other',
      sender: null,
      recipient: null,
      initiator: null,
      senderName: buyer ? 'Tunde Ade' : 'Adaeze Okafor',
      recipientName: buyer ? 'Adaeze Okafor' : 'Tunde Ade',
      participants: const ['me', 'other'],
      goodsDestination: goodsDestination,
      physicalDeliveryContext: null,
      releaseEligibleAt: checkEnds,
      expectedReleaseDate: due,
      activeMilestoneName: null,
      activeMilestoneExpectedReleaseDate: null,
      createdAt: createdAt ?? _now.subtract(const Duration(days: 2)),
      shopOrder: shopOrder,
    );

Shipment _shipment(DeliveryMethod method, ShipmentStatus status, DeliveryKind kind) =>
    Shipment(id: 's1', agreementId: 'd1', method: method, status: status, kind: kind);

final _riderOnWay = _shipment(DeliveryMethod.rider, ShipmentStatus.pickedUp, DeliveryKind.rider);
final _courierOnWay = _shipment(DeliveryMethod.courier, ShipmentStatus.inTransit, DeliveryKind.courierBooked);

class _Guest extends GuestMode {
  _Guest(this.on);
  final bool on;
  @override
  bool build() => on;
}

class _User extends UserProfile {
  _User(this.user);
  final User user;
  @override
  Future<User?> build() async => user;
}

class _Details extends AgreementDetails {
  _Details(this.value);
  final Agreement value;
  @override
  FutureOr<Agreement> build(String agreementId) => value;
}

class _Delivery extends AgreementDelivery {
  _Delivery(this.value);
  final DeliveryState value;
  @override
  Future<DeliveryState> build(String agreementId) async => value;
}

class _Open extends UserOngoingAgreements {
  _Open(this.deals);
  final List<Agreement> deals;
  @override
  Future<List<Agreement>> build() async => deals;
}

class _Finished extends UserCompletedAgreements {
  _Finished(this.deals);
  final List<Agreement> deals;
  @override
  FutureOr<PaginatedList<Agreement>> build() => PaginatedList(items: deals, hasNextPage: false);
}

class _Repo extends Fake implements GrowthRepository {
  _Repo(this.answer);
  final Object answer;
  final calls = <(String, Map<String, dynamic>)>[];
  @override
  Future<ResultDart<Object, DataFailure>> action(String action, [Map<String, dynamic> payload = const {}]) async {
    calls.add((action, payload));
    return Success(answer);
  }
}

StorefrontEligibility _record({required int completed, int trust = 42}) =>
    StorefrontEligibility(eligible: false, ninVerified: true, completedCount: completed, trustScore: trust, lostDisputes: 0, missing: const []);

/// The pages the buttons lead to, each standing in for the real one.
final _pages = [
  for (final (path, label) in [
    ('/agreements/details/:id/delivery', 'delivery page'),
    ('/agreements/details/:id/trusted', 'trusted person page'),
    ('/agreements/details/:id', 'deal page'),
    ('/agreements', 'deals page'),
    ('/profile/help_support', 'support page'),
    ('/profile/referrals', 'refer and earn page'),
    ('/profile/levels', 'levels page'),
    ('/home', 'home page'),
  ])
    GoRoute(path: path, builder: (_, state) => Scaffold(body: Text('$label ${state.pathParameters['id'] ?? ''}'.trim()))),
];

/// Takes the page down, so the next one in the same test starts with its own providers and nothing left over.
Future<void> _clear(WidgetTester tester) => tester.pumpWidget(const SizedBox.shrink());

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  group('which step a deal is on, and whether it is the first', () {
    test('the five steps follow the deal: agreed, paid, on its way, check, done', () {
      expect(firstDealStep(_deal(status: AgreementStatus.awaitingRecipient)), 0);
      expect(firstDealStep(_deal(status: AgreementStatus.awaitingFunding)), 1);
      expect(firstDealStep(_deal(status: AgreementStatus.funded)), 2);
      expect(firstDealStep(_deal(status: AgreementStatus.inProgress), shipment: _riderOnWay), 2);
      // Delivered before the status catches up: it is already the buyer's check.
      expect(firstDealStep(_deal(status: AgreementStatus.inProgress), shipment: _shipment(DeliveryMethod.rider, ShipmentStatus.delivered, DeliveryKind.rider)), 3);
      expect(firstDealStep(_deal(status: AgreementStatus.readyForRelease)), 3);
      expect(firstDealStep(_deal(status: AgreementStatus.processingRelease)), 4);
      expect(firstDealStep(_deal(status: AgreementStatus.released)), firstDealSteps);
      for (final ended in [AgreementStatus.disputed, AgreementStatus.cancelled, AgreementStatus.rejected]) {
        expect(firstDealStep(_deal(status: ended)), isNull, reason: ended.name);
      }
    });

    test('a first deal is the oldest open deal of someone who has finished none', () {
      final first = _deal(id: 'first', createdAt: _now.subtract(const Duration(days: 3)));
      final second = _deal(id: 'second', createdAt: _now.subtract(const Duration(days: 1)));
      expect(isFirstDeal(first, completedCount: 0, open: [second, first], finished: const []), isTrue);
      expect(isFirstDeal(second, completedCount: 0, open: [second, first], finished: const []), isFalse);
      // An older deal that was cancelled never happened: it doesn't take "first" away.
      final dropped = _deal(id: 'dropped', status: AgreementStatus.cancelled, createdAt: _now.subtract(const Duration(days: 9)));
      expect(isFirstDeal(first, completedCount: 0, open: [first, dropped], finished: [dropped]), isTrue);
      // Someone who has finished a deal before is not on their first.
      expect(isFirstDeal(first, completedCount: 1, open: [first], finished: const []), isFalse);
      expect(isFirstDeal(first, completedCount: 0, open: [first], finished: [_deal(id: 'old', status: AgreementStatus.released)]), isFalse);
    });

    test('once released it is the first only while it is the one finished deal', () {
      final done = _deal(id: 'first', status: AgreementStatus.released);
      // The server's count can lag a moment behind the release.
      expect(isFirstDeal(done, completedCount: 0, open: const [], finished: [done]), isTrue);
      expect(isFirstDeal(done, completedCount: 1, open: const [], finished: [done]), isTrue);
      expect(isFirstDeal(done, completedCount: 2, open: const [], finished: [done]), isFalse);
      expect(isFirstDeal(done, completedCount: 1, open: const [], finished: [done, _deal(id: 'other', status: AgreementStatus.released)]), isFalse);
    });

    test('a number from outside Nigeria marks someone abroad', () {
      expect(phoneOutsideNigeria(_british), isTrue);
      expect(phoneOutsideNigeria('+1 (415) 555-0100'), isTrue);
      expect(phoneOutsideNigeria(_nigerian), isFalse);
      expect(phoneOutsideNigeria('08012345678'), isFalse);
      expect(phoneOutsideNigeria(''), isFalse);
      expect(phoneOutsideNigeria(null), isFalse);
    });
  });

  group('first deal done', () {
    List<Override> done(Agreement a, {int trust = 42, Map<String, dynamic> rating = const {'available': true}, Map<String, dynamic> reorder = const {'reorderable': false}}) => [
          guestModeProvider.overrideWith(() => _Guest(false)),
          userProfileProvider.overrideWith(() => _User(_person(_nigerian))),
          storefrontEligibilityProvider.overrideWith((ref) async => _record(completed: 1, trust: trust)),
          completedDealRatingProvider(a.id!).overrideWith((ref) async => rating),
          reorderInfoProvider(a.id!).overrideWith((ref) async => reorder),
        ];

    testWidgets('as designed, with the real score and the real invite reward', (tester) async {
      final a = _deal(status: AgreementStatus.released);
      await pumpScreen(tester, FirstDealDoneScreen(agreement: a), size: const Size(390, 1200), overrides: done(a), extraRoutes: _pages);
      expect(find.text('First deal done. That’s how Cleer works'), findsOneWidget);
      expect(find.text('You checked it, you released ₦450,000, and Adaeze was paid. Nobody had to trust a stranger.'), findsOneWidget);
      expect(find.text('Your trust score has started'), findsOneWidget);
      expect(find.text('42 · Building'), findsOneWidget);
      expect(find.text('Every deal you finish well moves it up.'), findsOneWidget);
      expect(find.text('Rate Adaeze'), findsOneWidget);
      expect(find.text('Takes 10 seconds'), findsOneWidget);
      expect(find.text('Know someone who sells?'), findsOneWidget);
      // The reward the rules pay, not a fee-free deal.
      expect(find.text('Invite them: you get ${naira(CleerRules.referralReward)}, they get ${naira(CleerRules.referralFriendDiscount)}'), findsOneWidget);
      expect(find.text('Invite them: you get ₦1,000, they get ₦500'), findsOneWidget);
      expect(find.textContaining('fee-free'), findsNothing);
      // This deal was between two people, not a shop order: there is nothing to order again.
      expect(find.byKey(const Key('done-again')), findsNothing);
      expect(find.descendant(of: find.byKey(const Key('done-primary')), matching: find.text('Go to Home')), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the score shown is the person’s own, in its band', (tester) async {
      final a = _deal(status: AgreementStatus.released);
      await pumpScreen(tester, FirstDealDoneScreen(agreement: a), size: const Size(390, 1200), overrides: done(a, trust: 63), extraRoutes: _pages);
      expect(find.text('63 · Good'), findsOneWidget);
      expect(find.text('42 · Building'), findsNothing);
    });

    testWidgets('no number is shown when the score can’t be read', (tester) async {
      final a = _deal(status: AgreementStatus.released);
      await pumpScreen(tester, FirstDealDoneScreen(agreement: a), size: const Size(390, 1200), extraRoutes: _pages, overrides: [
        guestModeProvider.overrideWith(() => _Guest(false)),
        userProfileProvider.overrideWith(() => _User(_person(_nigerian))),
        storefrontEligibilityProvider.overrideWith((ref) async => throw Exception('offline')),
        completedDealRatingProvider('d1').overrideWith((ref) async => const {'available': true}),
        reorderInfoProvider('d1').overrideWith((ref) async => const {'reorderable': false}),
      ]);
      expect(find.text('First deal done. That’s how Cleer works'), findsOneWidget);
      expect(find.byKey(const Key('done-score')), findsNothing);
      expect(find.text('Rate Adaeze'), findsOneWidget);
    });

    testWidgets('each row opens what it names', (tester) async {
      final a = _deal(status: AgreementStatus.released, shopOrder: true);
      Future<void> open() async {
        await _clear(tester);
        await pumpScreen(tester, FirstDealDoneScreen(agreement: a), size: const Size(390, 1200), extraRoutes: _pages,
            overrides: done(a, reorder: {...SampleDataReorder.sample, 'storeName': 'Adaeze Phones'}));
      }

      await open();
      expect(find.text('Buy from Adaeze again'), findsOneWidget);
      expect(find.text('Skip the form next time'), findsOneWidget);
      await tester.tap(find.byKey(const Key('done-rate')));
      await tester.pumpAndSettle();
      expect(find.byType(RateCounterpartySheet), findsOneWidget);

      await open();
      await tester.tap(find.byKey(const Key('done-invite')));
      await settle(tester);
      expect(find.text('refer and earn page'), findsOneWidget);

      await open();
      await tester.tap(find.byKey(const Key('done-again')));
      await settle(tester);
      expect(find.byType(ReorderScreen), findsOneWidget);
      expect(find.text('Adaeze Phones'), findsOneWidget);

      await open();
      await tester.tap(find.byKey(const Key('done-primary')));
      await settle(tester);
      expect(find.text('home page'), findsOneWidget);
    });

    testWidgets('a shop that can’t take the order today is not offered again; a deal already rated has no Rate row', (tester) async {
      final a = _deal(status: AgreementStatus.released, shopOrder: true);
      await pumpScreen(tester, FirstDealDoneScreen(agreement: a), size: const Size(390, 1200), extraRoutes: _pages,
          overrides: done(a, rating: const {'available': false}, reorder: {...SampleDataReorder.sample, 'available': false}));
      expect(find.byKey(const Key('done-again')), findsNothing);
      expect(find.byKey(const Key('done-rate')), findsNothing);
      expect(find.byKey(const Key('done-invite')), findsOneWidget);
    });

    testWidgets('a seller reads their own side and is not offered to buy from themselves', (tester) async {
      final a = _deal(status: AgreementStatus.released, buyer: false, shopOrder: true);
      await pumpScreen(tester, FirstDealDoneScreen(agreement: a), size: const Size(390, 1200), extraRoutes: _pages, overrides: done(a, reorder: SampleDataReorder.sample));
      expect(find.text('Adaeze checked it and released ₦450,000 to you. Nobody had to trust a stranger.'), findsOneWidget);
      expect(find.text('Rate Adaeze'), findsOneWidget);
      expect(find.byKey(const Key('done-again')), findsNothing);
    });
  });

  group('on the deal page', () {
    List<Override> account(Agreement a, {required int completed, List<Agreement>? open, List<Agreement> finished = const [], bool guest = false}) => [
          guestModeProvider.overrideWith(() => _Guest(guest)),
          userProfileProvider.overrideWith(() => _User(_person(_nigerian))),
          storefrontEligibilityProvider.overrideWith((ref) async => _record(completed: completed)),
          userOngoingAgreementsProvider.overrideWith(() => _Open(open ?? [a])),
          userCompletedAgreementsProvider.overrideWith(() => _Finished(finished)),
          agreementDetailsProvider(a.id!).overrideWith(() => _Details(a)),
          agreementDeliveryProvider(a.id!).overrideWith(() => _Delivery(const DeliveryState())),
          trustedPersonProvider(a.id!).overrideWith((ref) async => null),
          completedDealRatingProvider(a.id!).overrideWith((ref) async => const {'available': true}),
          reorderInfoProvider(a.id!).overrideWith((ref) async => const {'reorderable': false}),
        ];

    testWidgets('a finished first deal opens "First deal done" once, and the rating card does not open over it', (tester) async {
      final a = _deal(status: AgreementStatus.released);
      final shown = FirstDealDoneStore.memory();
      final rated = RatePromptStore.memory();
      Future<void> open() async {
        await _clear(tester);
        await pumpScreen(
          tester,
          Scaffold(body: FirstDealDonePrompt(agreement: a, otherwise: const Text('rating card'))),
          size: const Size(390, 1200),
          extraRoutes: _pages,
          overrides: [
            ...account(a, completed: 1, open: const [], finished: [a]),
            firstDealDoneStoreProvider.overrideWithValue(shown),
            ratePromptStoreProvider.overrideWithValue(rated),
          ],
        );
      }

      await open();
      await tester.pumpAndSettle();
      expect(find.text('First deal done. That’s how Cleer works'), findsOneWidget);
      expect(find.text('rating card'), findsNothing);
      // The page carries its own Rate row, so the deal counts as already prompted for rating.
      expect(await rated.claim('d1'), isFalse);

      // Opening the deal again: it does not come back.
      await open();
      await tester.pumpAndSettle();
      expect(find.text('First deal done. That’s how Cleer works'), findsNothing);
      expect(find.text('rating card'), findsNothing);
    });

    testWidgets('any other finished deal gets the usual rating card', (tester) async {
      final a = _deal(status: AgreementStatus.released);
      await pumpScreen(tester, Scaffold(body: FirstDealDonePrompt(agreement: a, otherwise: const Text('rating card'))), extraRoutes: _pages, overrides: [
        ...account(a, completed: 7, open: const [], finished: [a, _deal(id: 'old', status: AgreementStatus.released)]),
        firstDealDoneStoreProvider.overrideWithValue(FirstDealDoneStore.memory()),
        ratePromptStoreProvider.overrideWithValue(RatePromptStore.memory()),
      ]);
      await tester.pumpAndSettle();
      expect(find.text('rating card'), findsOneWidget);
      expect(find.text('First deal done. That’s how Cleer works'), findsNothing);
    });
  });

  group('Home, for someone who has used Cleer before', () {
    testWidgets('level progress: how many deals to the next level and its real perks', (tester) async {
      await pumpScreen(tester, const Scaffold(body: HomeLevelProgress(current: CleerLevel.silver, completed: 48)), extraRoutes: _pages);
      final gold = levelSpecs.firstWhere((l) => l.level == CleerLevel.gold);
      expect(find.text('${gold.threshold - 48} more deals to Gold'), findsOneWidget);
      expect(find.text('2 more deals to Gold'), findsOneWidget);
      expect(find.text('See perks'), findsOneWidget);
      expect(find.text('Gold perks: ${gold.perks[0]} · ${gold.perks[1]}'), findsOneWidget);
      await tester.tap(find.byKey(const Key('home-level-progress')));
      await settle(tester);
      expect(find.text('levels page'), findsOneWidget);
    });

    testWidgets('level progress: one deal to go, a condition still unmet, and when there is nothing to say', (tester) async {
      await pumpScreen(tester, const Scaffold(body: HomeLevelProgress(current: CleerLevel.bronze, completed: 24)));
      expect(find.text('1 more deal to Silver'), findsOneWidget);

      // Enough deals for Gold but the ID isn't verified: what is left is the condition, not a number of deals.
      await _clear(tester);
      await pumpScreen(tester, const Scaffold(body: HomeLevelProgress(current: CleerLevel.silver, completed: 50)));
      expect(find.text(levelSpecs.firstWhere((l) => l.level == CleerLevel.gold).requirement), findsOneWidget);
      expect(find.textContaining('more deal'), findsNothing);

      await _clear(tester);
      await pumpScreen(tester, const Scaffold(body: HomeLevelProgress(current: null, completed: 0)));
      expect(find.byKey(const Key('home-level-progress')), findsNothing);
      await _clear(tester);
      await pumpScreen(tester, const Scaffold(body: HomeLevelProgress(current: CleerLevel.platinum, completed: 300)));
      expect(find.byKey(const Key('home-level-progress')), findsNothing);
    });

    test('buy again asks only about deals this person bought and finished, newest first, within the rule', () {
      final deals = [
        _deal(id: 'old', status: AgreementStatus.released, createdAt: _now.subtract(const Duration(days: 40))),
        _deal(id: 'new', status: AgreementStatus.released, createdAt: _now.subtract(const Duration(days: 2))),
        _deal(id: 'sold', status: AgreementStatus.released, buyer: false),
        _deal(id: 'dropped', status: AgreementStatus.cancelled),
      ];
      expect(buyAgainCandidates(deals, 'me'), ['new', 'old']);
      final many = [for (var i = 0; i < 40; i++) _deal(id: 'd$i', status: AgreementStatus.released, createdAt: _now.subtract(Duration(days: i)))];
      expect(buyAgainCandidates(many, 'me'), hasLength(CleerRules.buyAgainCandidates));
      expect(buyAgainCandidates(many, 'me').first, 'd0');
    });

    test('"3 weeks ago" in days, weeks and months', () {
      expect(agoText(_now.subtract(const Duration(hours: 3)), _now), 'today');
      expect(agoText(_now.subtract(const Duration(days: 1, hours: 1)), _now), 'yesterday');
      expect(agoText(_now.subtract(const Duration(days: 5)), _now), '5 days ago');
      expect(agoText(_now.subtract(const Duration(days: 8)), _now), '1 week ago');
      expect(agoText(_now.subtract(const Duration(days: 21)), _now), '3 weeks ago');
      expect(agoText(_now.subtract(const Duration(days: 95)), _now), '3 months ago');
    });

    testWidgets('buy again: the server is asked about the finished deals, and each answer is one card', (tester) async {
      final repo = _Repo({
        'items': [
          {'agreementId': 'cut', 'storeName': 'Sunny Cuts', 'title': 'Fade', 'category': 'service_work', 'price': 3000, 'lastAt': _now.subtract(const Duration(days: 21)).toIso8601String()},
          {'agreementId': 'cake', 'storeName': 'Bimbo’s Bakes', 'title': 'Red velvet, 3 tiers', 'category': 'physical_goods', 'price': 45000, 'lastAt': _now.subtract(const Duration(days: 60)).toIso8601String()},
        ],
      });
      final finished = [
        _deal(id: 'cake', status: AgreementStatus.released, createdAt: _now.subtract(const Duration(days: 60))),
        _deal(id: 'cut', status: AgreementStatus.released, createdAt: _now.subtract(const Duration(days: 21))),
        _deal(id: 'mine-as-seller', status: AgreementStatus.released, buyer: false),
      ];
      await pumpScreen(tester, const Scaffold(body: HomeBuyAgain()), extraRoutes: _pages, overrides: [
        guestModeProvider.overrideWith(() => _Guest(false)),
        userProfileProvider.overrideWith(() => _User(_person(_nigerian))),
        userCompletedAgreementsProvider.overrideWith(() => _Finished(finished)),
        growthRepositoryProvider.overrideWithValue(repo),
        reorderInfoProvider('cut').overrideWith((ref) async => {...SampleDataReorder.sample, 'storeName': 'Sunny Cuts', 'title': 'Fade'}),
      ]);
      expect(repo.calls, hasLength(1));
      expect(repo.calls.single.$1, 'buyAgain');
      expect(repo.calls.single.$2, {'agreementIds': ['cut', 'cake']});
      expect(find.text('Buy again'), findsOneWidget);
      expect(find.text('See all'), findsOneWidget);
      expect(find.text('Sunny Cuts'), findsOneWidget);
      // A service says when it was last had; goods just say what they were.
      expect(find.text('Fade · 3 weeks ago'), findsOneWidget);
      expect(find.text('Again · ₦3,000'), findsOneWidget);
      expect(find.text('Bimbo’s Bakes'), findsOneWidget);
      expect(find.text('Red velvet, 3 tiers'), findsOneWidget);
      expect(find.text('Again · ₦45,000'), findsOneWidget);

      await tester.tap(find.byKey(const Key('home-again-cut')));
      await settle(tester);
      expect(find.byType(ReorderScreen), findsOneWidget);
    });

    testWidgets('buy again: "See all" opens the finished deals, and with nothing to repeat the section is not there', (tester) async {
      await pumpScreen(tester, const Scaffold(body: HomeBuyAgain()), extraRoutes: _pages, overrides: [
        guestModeProvider.overrideWith(() => _Guest(false)),
        buyAgainProvider.overrideWith((ref) async => [
              {'agreementId': 'rice', 'storeName': 'Halima Foods', 'title': 'Rice, 50kg', 'category': 'physical_goods', 'price': 82000},
            ]),
      ]);
      expect(find.text('Again · ₦82,000'), findsOneWidget);
      final container = ProviderScope.containerOf(tester.element(find.byType(HomeBuyAgain)));
      await tester.tap(find.byKey(const Key('home-buy-again-all')));
      await settle(tester);
      expect(find.text('deals page'), findsOneWidget);
      expect(container.read(agreementsViewModelProvider).selectedTabIndex, 1);

      await _clear(tester);
      await pumpScreen(tester, const Scaffold(body: HomeBuyAgain()), overrides: [
        guestModeProvider.overrideWith(() => _Guest(false)),
        buyAgainProvider.overrideWith((ref) async => const <Map<String, dynamic>>[]),
      ]);
      expect(find.byKey(const Key('home-buy-again')), findsNothing);

      // Someone with no finished purchases: the server is not asked at all.
      final repo = _Repo(const {'items': []});
      await _clear(tester);
      await pumpScreen(tester, const Scaffold(body: HomeBuyAgain()), overrides: [
        guestModeProvider.overrideWith(() => _Guest(false)),
        userProfileProvider.overrideWith(() => _User(_person(_nigerian))),
        userCompletedAgreementsProvider.overrideWith(() => _Finished(const [])),
        growthRepositoryProvider.overrideWithValue(repo),
      ]);
      expect(repo.calls, isEmpty);
      expect(find.byKey(const Key('home-buy-again')), findsNothing);
    });

    testWidgets('pay again: people from finished deals, then "New"; a tap opens a new deal with that person', (tester) async {
      final repo = _Repo({
        'people': [
          {'agreementId': 'cut', 'name': 'Bisi', 'initials': 'BL'},
          {'agreementId': 'cake', 'name': 'Ngozi', 'initials': 'NE'},
        ],
      });
      final finished = [
        _deal(id: 'cake', status: AgreementStatus.released, createdAt: _now.subtract(const Duration(days: 60))),
        _deal(id: 'cut', status: AgreementStatus.released, createdAt: _now.subtract(const Duration(days: 21))),
        _deal(id: 'mine-as-seller', status: AgreementStatus.released, buyer: false),
      ];
      final create = GoRoute(path: '/agreements/create_agreement/:type', builder: (_, state) => Scaffold(body: Text('new deal ${state.uri.query}')));
      await pumpScreen(tester, const Scaffold(body: HomePayAgain()), extraRoutes: [create, ..._pages], overrides: [
        guestModeProvider.overrideWith(() => _Guest(false)),
        userProfileProvider.overrideWith(() => _User(_person(_nigerian))),
        userCompletedAgreementsProvider.overrideWith(() => _Finished(finished)),
        growthRepositoryProvider.overrideWithValue(repo),
      ]);
      // The server decides who may be paid again; it is asked about the deals this person bought, newest first.
      expect(repo.calls.single.$1, 'payAgain');
      expect(repo.calls.single.$2, {'agreementIds': ['cut', 'cake']});
      expect(find.text('Pay again'), findsOneWidget);
      expect(find.text('Bisi'), findsOneWidget);
      expect(find.text('BL'), findsOneWidget);
      expect(find.text('Ngozi'), findsOneWidget);
      expect(find.text('New'), findsOneWidget);
      expect(find.textContaining('+234'), findsNothing);
      await tester.tap(find.byKey(const Key('home-pay-again-cut')));
      await settle(tester);
      expect(find.textContaining('new deal'), findsOneWidget);
      expect(find.textContaining('again=cut'), findsOneWidget);
      expect(find.textContaining('again-name=Bisi'), findsOneWidget);
    });

    testWidgets('pay again: nobody to pay again, no section; "See all" opens the finished deals', (tester) async {
      await pumpScreen(tester, const Scaffold(body: HomePayAgain()), extraRoutes: _pages, overrides: [
        guestModeProvider.overrideWith(() => _Guest(false)),
        payAgainProvider.overrideWith((ref) async => const <PayAgainPerson>[]),
      ]);
      expect(find.byKey(const Key('home-pay-again')), findsNothing);
      await _clear(tester);
      await pumpScreen(tester, const Scaffold(body: HomePayAgain()), extraRoutes: _pages, overrides: [
        guestModeProvider.overrideWith(() => _Guest(false)),
        payAgainProvider.overrideWith((ref) async => const [(agreementId: 'd1', name: 'Bisi', initials: 'BL')]),
      ]);
      final container = ProviderScope.containerOf(tester.element(find.byType(HomePayAgain)));
      await tester.tap(find.byKey(const Key('home-pay-again-all')));
      await settle(tester);
      expect(find.text('deals page'), findsOneWidget);
      expect(container.read(agreementsViewModelProvider).selectedTabIndex, 1);
    });

    testWidgets('coming up: the next two dated things on open deals, soonest first', (tester) async {
      final deals = [
        _deal(id: 'later', status: AgreementStatus.funded, due: _now.add(const Duration(days: 6))),
        _deal(id: 'check', status: AgreementStatus.readyForRelease, checkEnds: _now.add(const Duration(hours: 22))),
        _deal(id: 'soon', status: AgreementStatus.funded, due: _now.add(const Duration(days: 3))),
      ];
      await pumpScreen(tester, const Scaffold(body: HomeComingUp()), extraRoutes: _pages, overrides: [
        guestModeProvider.overrideWith(() => _Guest(false)),
        userProfileProvider.overrideWith(() => _User(_person(_nigerian))),
        userOngoingAgreementsProvider.overrideWith(() => _Open(deals)),
      ]);
      expect(find.text('Coming up'), findsOneWidget);
      expect(find.text('All reminders'), findsOneWidget);
      expect(find.byKey(const Key('home-coming-check')), findsOneWidget);
      expect(find.byKey(const Key('home-coming-soon')), findsOneWidget);
      expect(find.byKey(const Key('home-coming-later')), findsNothing);
      // Real accounts have no dated suggestions yet: only the preview shows one.
      expect(find.byKey(const Key('home-coming-suggestion')), findsNothing);
      expect(find.text(tr.buy2RemCheck('iPhone 13, 128 GB, Midnight')), findsOneWidget);
      await tester.tap(find.byKey(const Key('home-coming-check')));
      await settle(tester);
      expect(find.text('deal page check'), findsOneWidget);
    });

    testWidgets('coming up: nothing dated means no section; the preview adds one suggestion', (tester) async {
      await pumpScreen(tester, const Scaffold(body: HomeComingUp()), overrides: [
        guestModeProvider.overrideWith(() => _Guest(false)),
        userProfileProvider.overrideWith(() => _User(_person(_nigerian))),
        userOngoingAgreementsProvider.overrideWith(() => _Open([_deal(status: AgreementStatus.awaitingFunding)])),
      ]);
      expect(find.byKey(const Key('home-coming-up')), findsNothing);

      await _clear(tester);
      await pumpScreen(tester, const Scaffold(body: HomeComingUp()), overrides: [
        guestModeProvider.overrideWith(() => _Guest(true)),
        userProfileProvider.overrideWith(() => _User(_person(_nigerian))),
        userOngoingAgreementsProvider.overrideWith(() => _Open(const [])),
      ]);
      expect(find.byKey(const Key('home-coming-suggestion')), findsOneWidget);
    });
  });
}

/// A shop order that can be ordered again, in the server's shape (shared/reorder.ts).
abstract final class SampleDataReorder {
  static const Map<String, dynamic> sample = {
    'reorderable': true, 'available': true, 'listingId': 'l1', 'handle': 'adaeze-phones', 'storeName': 'Adaeze Phones', 'trust': 80,
    'title': 'iPhone 13, 128 GB', 'lastPrice': 450000, 'price': 450000, 'delivery': <String>[], 'pickup': true, 'courierReady': false,
  };
}
