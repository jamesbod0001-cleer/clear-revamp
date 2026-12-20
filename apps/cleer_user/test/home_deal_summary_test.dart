import 'package:cleer/domain/policies/home_deal_summary.dart';
import 'package:cleer/domain/providers/guest/sample_data.dart';
import 'package:cleer/ui/core/format/naira.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/home/home/widgets/escrow_summary_card.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'screenshots/harness.dart';

void main() {
  final me = SampleData.guestUser.id;
  final deal = SampleData.ongoingAgreements.first;

  group('Home deal summary', () {
    test('money the user paid and money held for them as a seller are separate figures', () {
      final summary = summariseHomeDeals(SampleData.ongoingAgreements, me);
      // Paid by the guest and held: the phone (ready to check), the website (in progress) and the disputed bundle.
      expect(summary.paidByYou, 1150000 + 340000 + 62500);
      expect(summary.paidDealCount, 3);
      // Held for the guest as the seller: the fans.
      expect(summary.comingToYou, 180000);
    });

    test('money the buyer has released is no longer in their protected total, but still counts as coming to the seller', () {
      final released = deal.copyWith(id: 'r1', status: AgreementStatus.processingRelease, amount: 3000);
      final asBuyer = summariseHomeDeals([released.copyWith(senderId: me, recipientId: 'someone-else')], me);
      expect(asBuyer.paidByYou, 0);
      expect(asBuyer.paidDealCount, 0);
      final asSeller = summariseHomeDeals([released.copyWith(senderId: 'someone-else', recipientId: me)], me);
      expect(asSeller.comingToYou, 3000);
    });

    test('a deal that is only agreed holds no money on either side', () {
      final summary = summariseHomeDeals([
        deal.copyWith(id: 'p1', status: AgreementStatus.awaitingRecipient, amount: 2000),
        deal.copyWith(id: 'p2', status: AgreementStatus.awaitingFunding, amount: 3000),
      ], me);
      expect(summary.paidByYou, 0);
      expect(summary.paidDealCount, 0);
      expect(summary.comingToYou, 0);
      expect(summary.stageCount(HomeDealStage.agreed), 2);
      expect(summary.openDealCount, 2);
    });

    test('open deals are counted once each, under the stage they are in', () {
      final summary = summariseHomeDeals(SampleData.ongoingAgreements, me);
      expect(summary.stageCount(HomeDealStage.agreed), 2);
      expect(summary.stageCount(HomeDealStage.held), 2);
      expect(summary.stageCount(HomeDealStage.toCheck), 1);
      expect(summary.stageCount(HomeDealStage.dispute), 1);
      expect(summary.openDealCount, SampleData.ongoingAgreements.length);
    });

    test('finished and called-off deals are not open and hold nothing', () {
      final summary = summariseHomeDeals(SampleData.completedAgreements, me);
      expect(summary.openDealCount, 0);
      expect(summary.paidByYou, 0);
      expect(summary.comingToYou, 0);
      expect(homeDealStage(AgreementStatus.released), isNull);
      expect(homeDealStage(AgreementStatus.cancelled), isNull);
      expect(homeDealStage(AgreementStatus.rejected), isNull);
      expect(homeDealStage(AgreementStatus.draft), isNull);
    });

    test('a staged deal counts only what is still held, on the right side', () {
      final bought = deal.copyWith(id: 'm1', status: AgreementStatus.inProgress, amount: 60000);
      final sold = deal.copyWith(
          id: 'm2', status: AgreementStatus.inProgress, amount: 90000, sender: SampleData.bisi, recipient: SampleData.guestUser);
      final held = {'m1': 20000.0, 'm2': 30000.0};
      final summary = summariseHomeDeals([bought, sold], me, heldAmount: (a) => held[a.id] ?? a.amount);
      expect(summary.paidByYou, 20000);
      expect(summary.comingToYou, 30000);
    });

    test('the seller is recognised by id alone, when the deal carries no profile for them', () {
      final sold = deal.copyWith(
          id: 's1', status: AgreementStatus.funded, amount: 5000, sender: null, recipient: null, senderId: 'someone-else', recipientId: me);
      final summary = summariseHomeDeals([sold], me);
      expect(summary.comingToYou, 5000);
      expect(summary.paidByYou, 0);
    });

    test('before the profile is known, held money still shows rather than dropping to zero', () {
      final summary = summariseHomeDeals(SampleData.ongoingAgreements, null);
      expect(summary.paidByYou, 1150000 + 340000 + 62500 + 180000);
      expect(summary.comingToYou, 0);
    });
  });

  group('Home summary card', () {
    testWidgets('shows what was paid, what is coming, the stages and the limit used, and each one opens its place', (tester) async {
      final summary = summariseHomeDeals(SampleData.ongoingAgreements, me);
      final taps = <String>[];
      await pumpScreen(tester, Scaffold(body: EscrowSummaryCard(
        currentlyProtectedAmount: summary.paidByYou, trustScore: 82, needsActionCount: 1, awaitingOtherPartyCount: 3,
        levelName: 'Silver',
        paidDealCount: summary.paidDealCount,
        comingToYouAmount: summary.comingToYou, onComingToYouTap: () => taps.add('coming'),
        stageCounts: summary.stages, onStageTap: (stage) => taps.add(stage.name), onAllDealsTap: () => taps.add('all'),
        limitUsedFraction: .708, limitUsedLabel: tr.limitUsedOf(naira(708000), naira(1000000)), onLimitTap: () => taps.add('limit'),
      )));
      await tester.pumpAndSettle();

      expect(find.text(naira(summary.paidByYou)), findsOneWidget);
      expect(find.text(tr.homePaidForDeals(3)), findsOneWidget);
      expect(find.text(tr.homeComingToYou), findsOneWidget);
      expect(find.text(naira(180000)), findsOneWidget);
      expect(find.text(tr.homeOpenDealsByStage(6)), findsOneWidget);
      expect(find.text(tr.homeStageAgreed(2)), findsOneWidget);
      expect(find.text(tr.homeStageHeld(2)), findsOneWidget);
      expect(find.text(tr.homeStageToCheck(1)), findsOneWidget);
      expect(find.text(tr.homeStageDispute(1)), findsOneWidget);
      expect(find.text(tr.homeLimitUsed('71')), findsOneWidget);
      expect(tester.widget<LinearProgressIndicator>(find.byType(LinearProgressIndicator)).value, closeTo(.708, .0001));

      await tester.tap(find.byKey(const ValueKey('home-coming-to-you')));
      await tester.tap(find.byKey(const ValueKey('home-stage-dispute')));
      await tester.tap(find.byKey(const ValueKey('home-stage-held')));
      await tester.tap(find.byKey(const ValueKey('home-all-deals')));
      await tester.tap(find.byKey(const ValueKey('home-limit-used')));
      expect(taps, ['coming', 'dispute', 'held', 'all', 'limit']);
    });

    testWidgets('leaves out every line it has nothing true to say on', (tester) async {
      await pumpScreen(tester, const Scaffold(body: EscrowSummaryCard(
        currentlyProtectedAmount: 0, trustScore: null, needsActionCount: 0, awaitingOtherPartyCount: 0)));
      await tester.pumpAndSettle();
      expect(find.text(naira(0)), findsOneWidget);
      expect(find.text(tr.homeComingToYou), findsNothing);
      expect(find.text(tr.homeAllDeals), findsNothing);
      expect(find.byKey(const ValueKey('home-limit-used')), findsNothing);
      expect(find.byType(LinearProgressIndicator), findsNothing);
    });

    testWidgets('one deal reads as one deal, and a limit that is full shows as 100%', (tester) async {
      await pumpScreen(tester, const Scaffold(body: EscrowSummaryCard(
        currentlyProtectedAmount: 45000, trustScore: 60, needsActionCount: 0, awaitingOtherPartyCount: 1,
        paidDealCount: 1, stageCounts: {HomeDealStage.held: 1}, limitUsedFraction: 1.4)));
      await tester.pumpAndSettle();
      expect(find.text(tr.homePaidForDeals(1)), findsOneWidget);
      expect(find.text(tr.homeOpenDealsByStage(1)), findsOneWidget);
      // The other stages stay in the row, at zero, so it does not jump about as deals move.
      expect(find.text(tr.homeStageAgreed(0)), findsOneWidget);
      expect(find.text(tr.homeStageHeld(1)), findsOneWidget);
      expect(find.text(tr.homeLimitUsed('100')), findsOneWidget);
    });

    testWidgets('with amounts hidden every figure is dots, and the eye asks to show them', (tester) async {
      var taps = 0;
      await pumpScreen(tester, Scaffold(body: EscrowSummaryCard(
        currentlyProtectedAmount: 45000, trustScore: 60, needsActionCount: 0, awaitingOtherPartyCount: 1,
        paidDealCount: 1, comingToYouAmount: 180000, amountsHidden: true, onAmountsToggle: () => taps++)));
      await tester.pumpAndSettle();
      expect(find.text(naira(45000)), findsNothing);
      expect(find.text(naira(180000)), findsNothing);
      expect(find.text('₦ ••••'), findsNWidgets(2), reason: 'what you paid, and what is coming to you');
      // What is not an amount stays readable.
      expect(find.text(tr.homePaidForDeals(1)), findsOneWidget);
      expect(find.text(tr.homeComingToYou), findsOneWidget);
      await tester.tap(find.byKey(const ValueKey('home-amounts-eye')));
      expect(taps, 1);
      expect(find.byTooltip(tr.showAmounts), findsOneWidget);
    });

    testWidgets('once shown, the eye offers to hide them again; with the setting off there is no eye', (tester) async {
      await pumpScreen(tester, Scaffold(body: EscrowSummaryCard(
        currentlyProtectedAmount: 45000, trustScore: 60, needsActionCount: 0, awaitingOtherPartyCount: 1, onAmountsToggle: () {})));
      await tester.pumpAndSettle();
      expect(find.text(naira(45000)), findsOneWidget);
      expect(find.byTooltip(tr.hideAmounts), findsOneWidget);
      await pumpScreen(tester, const Scaffold(body: EscrowSummaryCard(
        currentlyProtectedAmount: 45000, trustScore: 60, needsActionCount: 0, awaitingOtherPartyCount: 1)));
      await tester.pumpAndSettle();
      expect(find.byKey(const ValueKey('home-amounts-eye')), findsNothing);
    });
  });
}
