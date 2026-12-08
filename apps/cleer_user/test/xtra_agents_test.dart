import 'package:cleer/domain/policies/agent_programme.dart';
import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/providers/referral/referral_provider.dart';
import 'package:cleer/ui/agents/agent_screens.dart';
import 'package:cleer/ui/referrals/widgets/referrals_screen.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'screenshots/harness.dart';

class _GuestOn extends GuestMode {
  @override
  bool build() => true;
}

final _guest = [guestModeProvider.overrideWith(_GuestOn.new)];
const _phone = Size(390, 1800);

void main() {
  final now = DateTime(2026, 12, 8, 12);

  group('agent programme rules', () {
    test('the agent can only mark their own steps; identity, bank and the test deal are the seller’s', () {
      final steps = agentSetupSteps({});
      final mine = steps.where((s) => s.agentMayMark).map((s) => s.key).toSet();
      expect(mine, {AgentStepKey.prices, AgentStepKey.poster});
      expect(nextAgentStep(steps)!.key, AgentStepKey.consent, reason: 'nothing starts before the seller’s yes');
      expect(nextAgentStep(agentSetupSteps(AgentStepKey.values.toSet())), isNull);
    });

    test('the seller’s yes ends by itself, or when they stop it', () {
      final a = AgentAccess(grantedAt: now);
      expect(a.activeAt(now.add(CleerRules.agentAccess - const Duration(minutes: 1))), isTrue);
      expect(a.activeAt(now.add(CleerRules.agentAccess)), isFalse);
      expect(AgentAccess(grantedAt: now, stoppedAt: now).activeAt(now), isFalse);
    });

    test('follow-ups: no deal first, then no photos, then a first dispute', () {
      final list = agentFollowUps([
        AgentSeller(name: 'dispute', setUpAt: now, deals: 2, disputes: 1),
        AgentSeller(name: 'photos', setUpAt: now.subtract(const Duration(days: 2)), deals: 1, hasPhotos: false),
        AgentSeller(name: 'quiet', setUpAt: now.subtract(Duration(days: CleerRules.agentFollowUpDays + 2))),
        AgentSeller(name: 'new', setUpAt: now.subtract(const Duration(days: 1))),
        AgentSeller(name: 'fine', setUpAt: now.subtract(const Duration(days: 20)), deals: 5),
      ], now);
      expect(list.map((f) => f.seller.name), ['quiet', 'photos', 'dispute']);
    });

    test('the check numbers change with each step and are four digits', () {
      final a = agentCheckCode('seed', now);
      expect(a, matches(RegExp(r'^\d{4}$')));
      expect(agentCheckCode('seed', now.add(const Duration(seconds: 1))), anyOf(a, isNot(a)));
      final codes = {for (var i = 0; i < 6; i++) agentCheckCode('seed', now.add(CleerRules.agentCodeStep * i))};
      expect(codes.length, greaterThan(1));
      expect(agentCodeSecondsLeft(now), inInclusiveRange(1, CleerRules.agentCodeStep.inSeconds));
    });

    test('invite-code joiners stand in for the sellers an agent helped', () {
      final sellers = agentSellersFromReferrals([
        Referral(name: 'A', status: ReferralStatus.joined, joinedAt: now.subtract(const Duration(days: 2))),
        Referral(name: 'B', status: ReferralStatus.qualified, joinedAt: now.subtract(const Duration(days: 3))),
        const Referral(name: 'C', status: ReferralStatus.invited),
        const Referral(name: 'D', status: ReferralStatus.rejected),
      ], now);
      expect(sellers.map((s) => s.name), ['A', 'B']);
      expect(agentWeek(sellers, now), (setUp: 2, firstDeal: 1));
    });
  });

  testWidgets('Agent home in preview: the week, today and three tools', (tester) async {
    await pumpScreen(tester, const AgentHomeScreen(), size: _phone, overrides: _guest);
    expect(find.text('Cleer agent · Chidi'), findsOneWidget);
    expect(find.text('14'), findsOneWidget);
    expect(find.text('9'), findsOneWidget);
    expect(find.text('Sunny Cuts Barber'), findsOneWidget);
    expect(find.text('Set up a new seller'), findsOneWidget);
    expect(find.text('Show my agent ID'), findsOneWidget);
    expect(find.byKey(const Key('agent-not-open')), findsNothing);
  });

  testWidgets('Agent home for a real user: invite numbers and an honest not-open note', (tester) async {
    await pumpScreen(tester, const AgentHomeScreen(), size: _phone, overrides: [
      referralSummaryProvider.overrideWith((ref) async => ReferralSummary(code: 'ABC', earned: 0, pending: 0, referrals: [
            Referral(name: 'Ada', status: ReferralStatus.joined, joinedAt: DateTime.now().subtract(const Duration(days: 1))),
          ])),
    ]);
    expect(find.byKey(const Key('agent-not-open')), findsOneWidget);
    expect(find.text('Sunny Cuts Barber'), findsNothing);
    await tester.tap(find.text('Set up a new seller'));
    await tester.pumpAndSettle();
    expect(find.byType(AgentSetupScreen), findsNothing, reason: 'set-up visits need the programme’s backend');
  });

  testWidgets('Set-up: seller steps can’t be marked by the agent', (tester) async {
    await pumpScreen(tester, const AgentSetupScreen(), size: _phone, overrides: _guest);
    expect(find.text('4 of 7 done'), findsOneWidget);
    // Next is the bank, a seller step: the button only says to hand the phone back and does nothing.
    expect(find.text('Hand the phone back to the seller'), findsOneWidget);
    await tester.tap(find.byKey(const Key('agent-step-primary')));
    await tester.pump();
    expect(find.text('4 of 7 done'), findsOneWidget);
    expect(find.text('The seller types it. You must not.'), findsOneWidget);
  });

  testWidgets('Consent: nothing is chosen until the seller taps, and they can stop it', (tester) async {
    await pumpScreen(tester, const AgentConsentScreen(), size: _phone, overrides: _guest);
    expect(find.text('Chidi from Cleer wants to help you set up'), findsOneWidget);
    expect(find.byType(Checkbox), findsNothing);
    expect(find.byType(Switch), findsNothing);
    expect(find.byKey(const Key('consent-given')), findsNothing);
    expect(find.text('This help ends by itself in 2 hours, or when you tap Stop.'), findsOneWidget);
    await tester.tap(find.byKey(const Key('consent-yes')));
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('consent-given')), findsOneWidget);
    await tester.tap(find.byKey(const Key('consent-stop')));
    await tester.pumpAndSettle();
    expect(find.text('Stopped. Chidi can no longer help on your account.'), findsOneWidget);
  });

  testWidgets('Consent: No shares nothing', (tester) async {
    await pumpScreen(tester, const AgentConsentScreen(), size: _phone, overrides: _guest);
    await tester.tap(find.text('No, I’ll do it myself'));
    await tester.pumpAndSettle();
    expect(find.text('OK. Nothing was shared.'), findsOneWidget);
  });

  testWidgets('Badge shows four check numbers and the warning', (tester) async {
    await pumpScreen(tester, const AgentBadgeScreen(), size: _phone, overrides: _guest);
    final code = tester.widget<Text>(find.byKey(const Key('agent-code'))).data!;
    expect(code, matches(RegExp(r'^\d{4}$')));
    expect(find.textContaining('A real agent never asks for money'), findsOneWidget);
    await tester.pumpWidget(const SizedBox());
  });

  testWidgets('Follow-ups in preview, most urgent first', (tester) async {
    await pumpScreen(tester, const AgentFollowUpsScreen(), size: _phone, overrides: _guest);
    expect(find.text('No deal in 9 days'), findsOneWidget);
    expect(find.text('No photos yet'), findsOneWidget);
    expect(find.text('First dispute'), findsOneWidget);
    double y(String name) => tester.getTopLeft(find.byKey(Key('follow-$name'))).dy;
    expect(y('Emeka Phones') < y('Mama Tee Fabrics'), isTrue);
    expect(y('Mama Tee Fabrics') < y('Sunny Cuts'), isTrue);
    expect(find.text('Call'), findsNWidgets(3));
  });

  testWidgets('Invite friends opens the agent tools', (tester) async {
    await pumpScreen(tester, const ReferralsScreen(), size: const Size(390, 2000), overrides: [
      referralSummaryProvider.overrideWith((ref) async => const ReferralSummary(code: 'ABC', earned: 0, pending: 0, referrals: [])),
    ]);
    await tester.ensureVisible(find.byKey(const Key('agent-entry')));
    await tester.tap(find.byKey(const Key('agent-entry')));
    await tester.pumpAndSettle();
    expect(find.byType(AgentHomeScreen), findsOneWidget);
    expect(find.byKey(const Key('agent-not-open')), findsOneWidget);
  });
}
