import 'package:cleer/domain/policies/find_request.dart';
import 'package:cleer/domain/policies/find_sort.dart';
import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/providers/guest/sample_buy2.dart';
import 'package:cleer/domain/use_cases/auth/auth_use_case.dart';
import 'package:cleer/ui/auth/auth_state.dart';
import 'package:cleer/ui/core/format/naira.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/storefront/find/find_ask_screen.dart';
import 'package:cleer/ui/storefront/find/find_edit_screen.dart';
import 'package:cleer/ui/storefront/voice/ava_session.dart' show AvaResult;
import 'package:cleer/ui/storefront/widgets/nearby_storefronts_screen.dart' show NearbyStorefrontsScreen, lowestTotalOf;
import 'package:cleer/ui/storefront/find/find_widgets.dart' show findTotalLine;
import 'package:cleer/ui/storefront/widgets/product_requests.dart';
import 'package:cleer_api/cleer_api.dart' show growthRepositoryProvider;
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:result_dart/result_dart.dart';

import 'screenshots/harness.dart';

class _GuestOn extends GuestMode {
  @override
  bool build() => true;
}

class _SignedOut extends AuthUseCase {
  @override
  AuthState build() => const AuthState.signedOut();
}

class _Repo extends Fake implements GrowthRepository {
  final calls = <(String, Map<String, dynamic>)>[];
  @override
  Future<ResultDart<Object, DataFailure>> action(String action, [Map<String, dynamic> payload = const {}]) async {
    calls.add((action, payload));
    if (action == 'wantedAcceptOffer') return const Success({'agreementId': 'deal-9'});
    return const Success(<String, dynamic>{});
  }
}

Future<void> _searchGuest(WidgetTester tester, String what) async {
  await tester.enterText(find.byType(TextField).first, what);
  await tester.tap(find.text('Search'));
  await tester.pumpAndSettle();
  await tester.enterText(find.byType(TextField).last, 'Alaba Market');
  await tester.pumpAndSettle();
  await tester.tap(find.text('Use “Alaba Market”'));
  await tester.pumpAndSettle(const Duration(seconds: 2));
}

void main() {
  group('find rules', () {
    test('a service: call-out in the total, parts said, and a job priced after a look has no total', () {
      final chidi = findCost(SampleBuy2.services()[0])!;
      expect(chidi.callOut, 0);
      expect(chidi.partsIncluded, isTrue);
      expect(chidi.estimate, isFalse);
      final tap = findCost(const {'price': 9000, 'category': 'service_work', 'callOutFee': 1500})!;
      expect(tap.total, 9000 + 1500 + PaymentBreakdown.of(item: 10500).buyerFee);
      final kunle = findCost(SampleBuy2.services()[2])!;
      expect(kunle.estimate, isTrue);
      expect(findTotalLine(kunle), 'From ₦15,000');
    });

    test('lowest total: only among totals fully known, and only when one is lower', () {
      final rice = SampleBuy2.products();
      // Halima (₦84,500 + fee) and Musa (₦82,500 + fee) both have their rider's fee; Emeka's courier and Bisi's
      // collection are not compared. Musa's is lower.
      expect(lowestTotalOf(rice)?['handle'], 'musa-grains');
      expect(lowestTotalOf([rice[0]]), isNull, reason: 'one result is not "lowest"');
    });

    test('the cost is the price, the shop’s own rider fee where set, and the payment fee; a courier is never guessed', () {
      final now = DateTime(2026, 12, 8);
      final halima = SampleBuy2.products()[0];
      final c = findCost(halima, now: now)!;
      // Halima's own rider delivers today for ₦2,500: it is in the total, and the payment fee is worked out as at checkout.
      final fee = PaymentBreakdown.of(item: 82000, delivery: 2500).buyerFee;
      expect(c.price, 82000);
      expect(c.deliveryFee, 2500);
      expect(c.deliveryDays, 0);
      expect(c.fee, fee);
      expect(c.total, 82000 + 2500 + fee);
      expect(c.delivery, FindDelivery.ownRider);
      // Emeka: courier only, priced at checkout.
      expect(findDelivery(SampleBuy2.products()[1]), FindDelivery.courier);
      expect(findDelivery(SampleBuy2.products()[2]), FindDelivery.pickupOnly);
      expect(findDelivery(SampleBuy2.products()[3]), FindDelivery.ownRider);
      expect(findDelivery({'delivery': ['RIDER']}), FindDelivery.seller, reason: 'a rider with no fee set is arranged with the seller');
      expect(findDelivery(SampleBuy2.services()[0]), FindDelivery.service);
      expect(findDelivery({'delivery': ['COURIER'], 'courierReady': false}), FindDelivery.seller);
      expect(findDelivery(const {}), FindDelivery.unknown);
      // A sale price counts only while the sale runs.
      final sale = {'price': 10000, 'salePrice': 8000, 'saleEndsAt': now.add(const Duration(days: 1)).toIso8601String()};
      expect(findCost(sale, now: now)!.price, 8000);
      expect(findCost(sale, now: now.add(const Duration(days: 2)))!.price, 10000);
      expect(findCost(const {'price': 0}), isNull);
    });

    test('a request goes to the wire and back unchanged', () {
      final job = FindRequest(
        kind: FindKind.service, item: 'Fix a sink', where: 'Ikeja', budget: 25000,
        includes: JobIncludes.labourOnly, when: JobWhen.date, date: DateTime(2026, 12, 20),
      );
      expect(job.spec, {'includes': 'LABOUR_ONLY', 'when': 'DATE', 'date': '2026-12-20'});
      final back = FindRequest.fromWire(item: job.item, area: 'Ikeja', budget: 25000, kind: 'SERVICE', spec: job.spec);
      expect(back.isService, isTrue);
      expect(back.includes, JobIncludes.labourOnly);
      expect(back.when, JobWhen.date);
      expect(back.date, DateTime(2026, 12, 20));
      expect(back.overBudget(26000), isTrue);
      expect(back.overBudget(25000), isFalse);

      const rice = FindRequest(item: 'Rice', type: ' Long grain ');
      expect(rice.spec, {'type': 'Long grain'});
      expect(rice.overBudget(1e9), isFalse);
      expect(FindRequest.fromWire(item: 'Rice', kind: 'PRODUCT', spec: rice.spec).type, 'Long grain');
      // A date without a day falls back to "as soon as possible".
      expect(const FindRequest(kind: FindKind.service, when: JobWhen.date).spec['when'], 'SOON');
    });

    test('Soonest puts the provider with the earliest open time first, those without last', () {
      final sorted = sortFindResults(SampleBuy2.services().reversed.toList(), FindSort.soonest);
      expect([for (final s in sorted) s['handle']], ['chidi-plumbing', 'tola-fix-it', 'kunle-works']);
    });
  });

  testWidgets('Nearby: the best deal shows what the buyer pays in total and what we are looking for', (tester) async {
    await pumpScreen(tester, const NearbyStorefrontsScreen(), size: const Size(390, 2200), overrides: [guestModeProvider.overrideWith(_GuestOn.new), authUseCaseProvider.overrideWith(_SignedOut.new)]);
    await tester.pumpAndSettle();
    expect(find.byKey(const ValueKey('find-kind')), findsOneWidget);
    await _searchGuest(tester, 'Rice, 50kg bag');
    expect(find.byKey(const ValueKey('find-looking-for')), findsOneWidget);
    expect(find.byKey(const ValueKey('find-best-deal')), findsOneWidget);
    expect(find.text(tr.buy2BestDealForYou), findsOneWidget);
    // The server says which results are the exact thing and which are the same thing in another size. The best
    // deal says so in its strip; on the rows below only a close match is marked.
    expect(find.descendant(of: find.byKey(const ValueKey('find-best-deal')), matching: find.text('Exact match')), findsOneWidget);
    expect(find.text('Exact match'), findsOneWidget);
    expect(find.text('Sellers who have this exact item in stock come first. Similar items are shown below them.'), findsOneWidget);
    final total = 82000 + 2500 + PaymentBreakdown.of(item: 82000, delivery: 2500).buyerFee;
    expect(find.text('Delivery · rider, today'), findsOneWidget);
    expect(find.text('Delivers today'), findsWidgets);
    expect(find.byKey(const ValueKey('find-cost')), findsOneWidget);
    expect(find.textContaining(naira(total)), findsWidgets);
    await tester.scrollUntilVisible(find.byKey(const ValueKey('find-seller-pl-rice-2')), 300, scrollable: find.byType(Scrollable).first);
    // The "Other matches" line sits above the second result, below the fold in a lazy list.
    expect(find.text('Totals include delivery and fee'), findsOneWidget);
    expect(find.byKey(const ValueKey('find-total')), findsWidgets);
    expect(find.text('Other exact and close matches'), findsOneWidget);
    // Further down, the 25kg × 2 bags result is the only one marked on its row.
    await tester.scrollUntilVisible(find.byKey(const ValueKey('find-seller-pl-rice-4')), 300, scrollable: find.byType(Scrollable).first);
    await tester.pumpAndSettle();
    expect(find.descendant(of: find.byKey(const ValueKey('find-seller-pl-rice-4')), matching: find.byKey(const ValueKey('find-close-match'))), findsOneWidget);
    expect(find.text('Close match'), findsOneWidget);
    await tester.scrollUntilVisible(find.byKey(const ValueKey('find-ask-sellers')), 300, scrollable: find.byType(Scrollable).first);
    expect(find.byKey(const ValueKey('find-ask-sellers')), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Nearby: the clear button follows the search box without redrawing the page', (tester) async {
    await pumpScreen(tester, const NearbyStorefrontsScreen(), size: const Size(390, 2200), overrides: [guestModeProvider.overrideWith(_GuestOn.new), authUseCaseProvider.overrideWith(_SignedOut.new)]);
    await tester.pumpAndSettle();
    final clear = find.byWidgetPredicate((w) => w is PhosphorIcon && w.icon == PhosphorIconsFill.xCircle);
    expect(clear, findsNothing);
    await tester.enterText(find.byType(TextField).first, 'Rice');
    await tester.pump();
    expect(clear, findsOneWidget);
    await tester.tap(clear);
    await tester.pump();
    expect(clear, findsNothing);
    expect(tester.widget<TextField>(find.byType(TextField).first).controller!.text, isEmpty);
  });

  testWidgets('Nearby-Service: the toggle searches providers and offers to sort by soonest', (tester) async {
    await pumpScreen(tester, const NearbyStorefrontsScreen(), size: const Size(390, 2200), overrides: [guestModeProvider.overrideWith(_GuestOn.new), authUseCaseProvider.overrideWith(_SignedOut.new)]);
    await tester.pumpAndSettle();
    await tester.tap(find.descendant(of: find.byKey(const ValueKey('find-kind')), matching: find.text(tr.buy2KindService)));
    await tester.pumpAndSettle();
    expect(find.text(tr.nearbyTitle), findsWidgets);
    await _searchGuest(tester, 'Fix a leaking kitchen sink');
    expect(find.text('Chidi Plumbing'), findsOneWidget);
    // A provider's finished work is counted as jobs, as the board has it.
    expect(find.text('About 3 km away · 31 jobs · ★ 4.8'), findsOneWidget);
    expect(find.text(tr.buy2SortSoonest), findsOneWidget);
    expect(find.text(tr.buy2BookSafely), findsWidgets);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Find-Edit-Service gives back the job as changed', (tester) async {
    FindRequest? got;
    await pumpScreen(
      tester,
      Builder(builder: (context) => Scaffold(body: TextButton(
        onPressed: () async => got = await FindEditScreen.open(context, const FindRequest(kind: FindKind.service, item: 'Fix a sink', where: 'Ikeja'), const [5, 10, 25]),
        child: const Text('open'),
      ))),
      size: const Size(390, 1400),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('find-edit-type')), findsNothing);
    await tester.tap(find.byKey(const Key('find-edit-includes-labourOnly')));
    await tester.tap(find.byKey(const Key('find-edit-when-week')));
    expect(find.byKey(const Key('find-edit-km-10')), findsNothing);
    await tester.enterText(find.byKey(const Key('find-edit-budget')), '20000');
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('find-edit-show')));
    await tester.pumpAndSettle();
    expect(got, isNotNull);
    expect(got!.isService, isTrue);
    expect(got!.includes, JobIncludes.labourOnly);
    expect(got!.when, JobWhen.thisWeek);
    expect(got!.budget, 20000);
  });

  testWidgets('Find-Edit: the mic fills the form from what was said, and nothing is searched until Show results', (tester) async {
    FindRequest? got;
    final asked = <bool>[];
    Future<AvaResult?> heard(BuildContext context, {required bool hasArea}) async {
      asked.add(hasArea);
      return const AvaResult(
        product: '50kg bag of rice',
        details: {'type': 'Long grain', 'budget': '90k'},
        place: (name: 'Ikeja', state: 'Lagos', label: 'Ikeja, Lagos', latitude: 6.6018, longitude: 3.3515),
      );
    }

    await pumpScreen(
      tester,
      Builder(builder: (context) => Scaffold(body: TextButton(
        onPressed: () async => got = await Navigator.of(context).push<FindRequest>(
          MaterialPageRoute(builder: (_) => FindEditScreen(initial: const FindRequest(item: 'Rice'), radii: const [5, 10, 25], listen: heard)),
        ),
        child: const Text('open'),
      ))),
      size: const Size(390, 1400),
    );
    await tester.tap(find.text('open'));
    await tester.pumpAndSettle();
    expect(find.text('What are you looking for?'), findsOneWidget);
    expect(find.text('Type it or say it. Speak in English, Pidgin, Yorùbá, Hausa or Igbo.'), findsOneWidget);
    await tester.tap(find.byKey(const Key('find-edit-mic')));
    await tester.pumpAndSettle();
    // No area was typed yet, so the assistant is told to ask for one.
    expect(asked, [false]);
    expect(tester.widget<TextField>(find.byKey(const Key('find-edit-item'))).controller!.text, '50kg bag of rice');
    expect(tester.widget<TextField>(find.byKey(const Key('find-edit-type'))).controller!.text, 'Long grain');
    expect(tester.widget<TextField>(find.byKey(const Key('find-edit-where'))).controller!.text, 'Ikeja');
    expect(tester.widget<TextField>(find.byKey(const Key('find-edit-budget'))).controller!.text, '90000');
    expect(got, isNull, reason: 'the buyer checks the form first');
    await tester.tap(find.byKey(const Key('find-edit-show')));
    await tester.pumpAndSettle();
    expect(got!.item, '50kg bag of rice');
    expect(got!.type, 'Long grain');
    expect(got!.where, 'Ikeja');
    expect(got!.budget, 90000);
  });

  testWidgets('Find-Edit: closing the mic without saying anything leaves the form as it was', (tester) async {
    await pumpScreen(
      tester,
      FindEditScreen(
        initial: const FindRequest(kind: FindKind.service, item: 'Fix a sink', where: 'Ikeja', budget: 25000),
        radii: const [5, 10, 25],
        listen: (context, {required hasArea}) async => null,
      ),
      size: const Size(390, 1400),
    );
    expect(find.text('What do you need done?'), findsOneWidget);
    expect(find.text('Type it or say it. Speak in English, Pidgin, Yorùbá, Hausa or Igbo.'), findsOneWidget);
    await tester.tap(find.byKey(const Key('find-edit-mic')));
    await tester.pumpAndSettle();
    expect(tester.widget<TextField>(find.byKey(const Key('find-edit-item'))).controller!.text, 'Fix a sink');
    expect(tester.widget<TextField>(find.byKey(const Key('find-edit-budget'))).controller!.text, '25000');
    expect(tester.takeException(), isNull);
  });

  testWidgets('Find-Ask shows who replied out of the shops told, and the preview asks to sign up to buy', (tester) async {
    await pumpScreen(tester, const FindAskScreen(requestId: 'req-rice'), size: const Size(390, 1400), overrides: [guestModeProvider.overrideWith(_GuestOn.new), authUseCaseProvider.overrideWith(_SignedOut.new)]);
    await tester.pumpAndSettle();
    expect(find.text(tr.buy2RepliesCount(2, 6)), findsOneWidget);
    expect(find.byKey(const Key('find-reply-o1')), findsOneWidget);
    expect(find.text('${tr.buy2Trust(86)} · ${tr.buy2ReplyDelivers}'), findsOneWidget);
    expect(find.text('${tr.buy2Trust(74)} · ${tr.buy2ReplyPickupIn('Ikeja')}'), findsOneWidget);
    expect(find.text(naira(86500)), findsOneWidget);
  });

  testWidgets('Find-Quotes shows when each provider can come', (tester) async {
    await pumpScreen(tester, const FindAskScreen(requestId: 'req-sink'), size: const Size(390, 1400), overrides: [guestModeProvider.overrideWith(_GuestOn.new), authUseCaseProvider.overrideWith(_SignedOut.new)]);
    await tester.pumpAndSettle();
    expect(find.text(tr.buy2QuotesTitle), findsWidgets);
    expect(find.text(tr.buy2QuotesCount(2, 5)), findsOneWidget);
    expect(find.text('${tr.buy2Trust(81)} · ${tr.buy2QuoteCanCome('Today, 4:00 PM')}'), findsOneWidget);
    expect(find.text(tr.buy2BookSafely), findsNWidgets(2));
  });

  testWidgets('taking a reply makes the deal at that price and opens it', (tester) async {
    final repo = _Repo();
    final rice = ProductRequestView.fromJson(SampleBuy2.requests().first);
    await pumpScreen(
      tester,
      const FindAskScreen(requestId: 'req-rice'),
      size: const Size(390, 1400),
      overrides: [
        growthRepositoryProvider.overrideWithValue(repo),
        productRequestsProvider.overrideWith((ref) async => [rice]),
        authUseCaseProvider.overrideWith(_SignedOut.new),
      ],
      extraRoutes: [GoRoute(path: '/agreements/details/:id', builder: (_, s) => Text('deal ${s.pathParameters['id']}'))],
    );
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('find-reply-take-o1')));
    await tester.pumpAndSettle();
    expect(repo.calls.single.$1, 'wantedAcceptOffer');
    expect(repo.calls.single.$2, {'id': 'req-rice', 'offerId': 'o1'});
    expect(find.text('deal deal-9'), findsOneWidget);
  });
}
