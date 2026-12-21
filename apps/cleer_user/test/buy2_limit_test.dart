import 'package:cleer/domain/policies/limit_overage.dart';
import 'package:cleer/domain/providers/v7/cancel_providers.dart' show acceptBuyerInvitation;
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/ui/core/format/naira.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/kyc/widgets/limit_mid_screen.dart';
import 'package:cleer_api/cleer_api.dart' show growthRepositoryProvider;
import 'package:cleer_core/cleer_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:result_dart/result_dart.dart';

import 'screenshots/harness.dart';

const _nin = AccountLimit(tier: KycTier.nin, limit: 1000000, used: 700000, remaining: 300000, nextTier: KycTier.business, nextLimit: 20000000);

/// The seller's limit as getAccountLimit returns it (not preview data): ₦40,000 of ₦50,000 used today.
final _phoneToday = AccountLimit.fromJson(const {'tier': 'PHONE', 'limit': 50000, 'used': 40000, 'remaining': 10000, 'nextTier': 'NIN', 'nextLimit': 50000});

class _Growth extends Fake implements GrowthRepository {
  final calls = <(String, Map<String, dynamic>)>[];
  @override
  Future<ResultDart<Object, DataFailure>> action(String action, [Map<String, dynamic> payload = const {}]) async {
    calls.add((action, payload));
    return const Success(<String, dynamic>{'accepted': true, 'agreementId': 'a1'});
  }
}

void main() {
  test('the part over the limit, as limits.ts works it out', () {
    final o = limitOverage(_nin, 450000);
    expect((o.fits, o.overBy, o.canSplit), (300000.0, 150000.0, true));
    expect(limitOverage(_nin, 300000).over, isFalse);
    const phone = AccountLimit(tier: KycTier.phone, limit: 50000, used: 20000, remaining: 30000, nextTier: KycTier.nin, nextLimit: 1000000);
    expect((limitOverage(phone, 45000).fits, limitOverage(phone, 45000).overBy), (29999.0, 15001.0));
    const full = AccountLimit(tier: KycTier.nin, limit: 1000000, used: 1000000, remaining: 0);
    expect(limitOverage(full, 10000).canSplit, isFalse);
    expect(limitOverage(const AccountLimit(tier: KycTier.nin, limit: 1, used: 0, remaining: 1000.5), 2000).fits, 1000);
  });

  testWidgets('the seller sees the limit, what is over, and the ways forward', (tester) async {
    await pumpScreen(
      tester,
      const LimitMidScreen(limit: _nin, amount: 450000, dealCode: '7KQ2M'),
      size: const Size(390, 1300),
      extraRoutes: [GoRoute(path: '/profile/verify_business', builder: (_, _) => const Text('verify business'))],
    );
    expect(find.text('#7KQ2M'), findsOneWidget);
    expect(find.text(tr.buy2LimitHeading), findsOneWidget);
    expect(find.text(naira(1000000)), findsOneWidget);
    expect(find.text(naira(700000)), findsOneWidget);
    expect(find.text(naira(450000)), findsOneWidget);
    expect(find.text(naira(150000)), findsOneWidget);
    expect(find.text(tr.buy2LimitAddCac), findsOneWidget);
    expect(find.text(tr.buy2LimitRaisesTo(naira(20000000))), findsOneWidget);
    expect(find.text(tr.buy2LimitSplitSub(naira(300000), naira(150000))), findsOneWidget);
    expect(find.text(tr.buy2LimitSplit), findsWidgets);
    await tester.tap(find.byKey(const Key('limit-mid-raise')));
    await tester.pumpAndSettle();
    expect(find.text('verify business'), findsOneWidget);
  });

  testWidgets('with nothing left, there is no split to offer', (tester) async {
    await pumpScreen(tester, const LimitMidScreen(limit: AccountLimit(tier: KycTier.business, limit: 20000000, used: 20000000, remaining: 0), amount: 50000), size: const Size(390, 1300));
    expect(find.byKey(const Key('limit-mid-option-split')), findsNothing);
    expect(find.text(tr.buy2LimitTopTier), findsOneWidget);
    expect(find.text(tr.contactSupport), findsOneWidget);
  });

  testWidgets('a seller within the limit goes straight on; over it, Edge-Limit-Mid opens', (tester) async {
    late WidgetRef r;
    late BuildContext c;
    await pumpScreen(
      tester,
      Consumer(builder: (context, ref, _) {
        r = ref;
        c = context;
        return const SizedBox();
      }),
      overrides: [accountLimitProvider.overrideWith((ref) async => _nin)],
    );
    expect(await tester.runAsync(() => ensureSellerWithinLimit(c, r, 300000)), isTrue);
    final over = ensureSellerWithinLimit(c, r, 450000, dealCode: '7KQ2M');
    await tester.pumpAndSettle();
    expect(find.byType(LimitMidScreen), findsOneWidget);
    Navigator.of(tester.element(find.byType(LimitMidScreen))).pop();
    await tester.pumpAndSettle();
    expect(await over, isFalse);
  });

  testWidgets('accept anyway says the whole payout is held, and only for a deal paid in one go', (tester) async {
    late WidgetRef r;
    late BuildContext c;
    await pumpScreen(
      tester,
      Consumer(builder: (context, ref, _) {
        r = ref;
        c = context;
        return const SizedBox();
      }),
      size: const Size(390, 1400),
      overrides: [accountLimitProvider.overrideWith((ref) async => _phoneToday)],
    );
    // Staged deals pay out stage by stage: no accept anyway.
    final staged = ensureSellerWithinLimit(c, r, 30000, dealCode: '7KQ2M', staged: true);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('limit-mid-option-anyway')), findsNothing);
    Navigator.of(tester.element(find.byType(LimitMidScreen))).pop();
    await tester.pumpAndSettle();
    expect(await staged, isFalse);

    final anyway = ensureSellerWithinLimit(c, r, 30000, dealCode: '7KQ2M');
    await tester.pumpAndSettle();
    expect(find.text(naira(20001)), findsOneWidget);
    expect(find.text(tr.buy2LimitAnyway), findsOneWidget);
    // It never promises part of the payout: the whole ₦30,000 waits until the ₦20,001 over fits a day's limit.
    expect(find.text(tr.buy2LimitAnywaySub(naira(20001), naira(30000))), findsOneWidget);
    await tester.ensureVisible(find.byKey(const Key('limit-mid-option-anyway')));
    await tester.tap(find.byKey(const Key('limit-mid-option-anyway')));
    await tester.pumpAndSettle();
    expect(find.byType(LimitMidScreen), findsNothing);
    expect(await anyway, isTrue);
    expect(r.read(acceptOverLimitProvider('7KQ2M')), isTrue);

    // Checking again within the limit clears the choice.
    expect(await tester.runAsync(() => ensureSellerWithinLimit(c, r, 5000, dealCode: '7KQ2M')), isTrue);
    expect(r.read(acceptOverLimitProvider('7KQ2M')), isFalse);
  });

  test('where ID is required first, or more than a day’s limit is over, accept anyway is not offered', () {
    const idFirst = AccountLimit(tier: KycTier.phone, limit: 0, used: 0, remaining: 0, nextTier: KycTier.nin, nextLimit: 50000);
    expect(canAcceptOverLimit(idFirst, limitOverage(idFirst, 1000), staged: false), isFalse);
    expect(canAcceptOverLimit(_phoneToday, limitOverage(_phoneToday, 100000), staged: false), isFalse);
    expect(canAcceptOverLimit(_phoneToday, limitOverage(_phoneToday, 30000), staged: false), isTrue);
    expect(canAcceptOverLimit(_phoneToday, limitOverage(_phoneToday, 30000), staged: true), isFalse);
  });

  test('the acceptance asks the server for accept anyway only when chosen', () async {
    final repo = _Growth();
    final container = ProviderContainer(overrides: [growthRepositoryProvider.overrideWithValue(repo)]);
    addTearDown(container.dispose);
    const payout = PayoutDestination(accountNumber: '0123456789', bankCode: '058', bankName: 'GTBank', accountName: 'Ada Okafor');
    final plain = FutureProvider((ref) => acceptBuyerInvitation(ref, 'ABCD-EFGH-JKLM', payout));
    final anyway = FutureProvider((ref) => acceptBuyerInvitation(ref, 'ABCD-EFGH-JKLM', payout, acceptOverLimit: true));
    await container.read(plain.future);
    await container.read(anyway.future);
    expect(repo.calls.first.$2.containsKey('acceptOverLimit'), isFalse);
    expect(repo.calls.last.$2['acceptOverLimit'], isTrue);
  });
}
