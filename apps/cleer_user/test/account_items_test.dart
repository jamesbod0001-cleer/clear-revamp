import 'dart:async';

import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/providers/guest/sample_data.dart';
import 'package:cleer/domain/providers/network/network_provider.dart';
import 'package:cleer/domain/use_cases/auth/auth_use_case.dart';
import 'package:cleer/ui/auth/auth_state.dart';
import 'package:cleer/domain/providers/payout_destination/payout_destination_provider.dart';
import 'package:cleer/domain/providers/referral/referral_provider.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/domain/providers/payment_link/payment_link_provider.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/core/localization/user_error.dart';
import 'package:cleer/ui/kyc/kyc_text.dart';
import 'package:cleer/ui/levels/widgets/levels_screen.dart';
import 'package:cleer/ui/profile/account_security/widgets/account_security_screen.dart';
import 'package:cleer/ui/profile/profile/widgets/profile_screen.dart';
import 'package:cleer/ui/referrals/widgets/referrals_screen.dart';
import 'package:cleer/ui/wallet/widgets/wallet_screen.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_core/models/v5/v5_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/misc.dart' show Override;

import 'screenshots/harness.dart';

class _Auth extends AuthUseCase {
  @override
  FutureOr<AuthState> build() => const AuthState.signedOut();
}

class _GuestOff extends GuestMode {
  @override
  bool build() => false;
}

class _Me extends UserProfile {
  @override
  User build() => SampleData.guestUser;
}

final _old = PayoutDestination(accountNumber: '1111111111', bankCode: '044', bankName: 'Access Bank', accountName: 'Ada Okafor', createdAt: DateTime(2025, 1, 1));
final _newest = PayoutDestination(accountNumber: '2222224821', bankCode: '058', bankName: 'GTBank', accountName: 'Ada Okafor', createdAt: DateTime(2026, 6, 1));

class _Banks extends UserPayoutDestinations {
  @override
  FutureOr<List<PayoutDestination>> build() => [_old, _newest];
}

class _Links extends UserPaymentLinks {
  @override
  Future<List<PaymentLink>> build() async => const [];
}

const _noDeals = StorefrontEligibility(eligible: false, ninVerified: false, completedCount: 0, trustScore: 50, lostDisputes: 0, missing: []);

List<Override> _signedIn({StorefrontEligibility eligibility = _noDeals}) => [
      authUseCaseProvider.overrideWith(_Auth.new),
      connectionStatusProvider.overrideWith((ref) => Stream.value(AppConnectionStatus.connected)),
      guestModeProvider.overrideWith(_GuestOff.new),
      userProfileProvider.overrideWith(_Me.new),
      storefrontEligibilityProvider.overrideWith((ref) async => eligibility),
      accountLimitProvider.overrideWith((ref) async => SampleData.accountLimit),
      referralSummaryProvider.overrideWith((ref) async => const ReferralSummary(code: 'ADA1', earned: 0, pending: 0, referrals: [])),
      userPaymentLinksProvider.overrideWith(_Links.new),
      userPayoutDestinationsProvider.overrideWith(_Banks.new),
    ];

void main() {
  testWidgets('Profile → tap your name card opens Account & Security; the Security list has no extra Personal details row', (tester) async {
    await pumpScreen(tester, const ProfileScreen(), size: const Size(390, 2600), overrides: _signedIn(), extraRoutes: [
      GoRoute(path: '/profile/account_security', builder: (_, __) => const AccountSecurityScreen()),
    ]);
    expect(find.text('Personal details'), findsNothing, reason: 'not in the prototype');
    expect(find.text('Name, phone, email and photo'), findsNothing);
    await tester.tap(find.byKey(const ValueKey('profile-personal-details')));
    await settle(tester);
    expect(find.byType(AccountSecurityScreen), findsOneWidget);
    expect(find.text(SampleData.guestUser.firstName), findsWidgets);
    expect(find.text('Tap to Change Image'), findsOneWidget);
    await snap(tester, 'personal-details');
  });

  testWidgets('a new user with no completed deals has no level on Profile, Levels and Home alike; one completed deal is Bronze', (tester) async {
    await pumpScreen(tester, const ProfileScreen(), size: const Size(390, 2600), overrides: _signedIn());
    await openProfileGroups(tester);
    expect(find.text('No level yet · 1 transaction to Bronze'), findsOneWidget, reason: 'Profile Cleer Levels line');
    expect(find.text(tr.theMoreYouTradeSafely), findsNothing);
    expect(cleerLevelOf(_noDeals, KycTier.phone), isNull, reason: 'Home and the Levels route use this');
    expect(cleerLevelFor(completed: 0, lostDisputes: 0, tier: KycTier.business), isNull);
    expect(cleerLevelFor(completed: 1, lostDisputes: 0, tier: KycTier.phone), CleerLevel.bronze);
    expect(cleerLevelFor(completed: 25, lostDisputes: 0, tier: KycTier.phone), CleerLevel.silver);
    await snap(tester, 'profile-new-user-levels-security');
  });

  testWidgets('Levels shows no level yet for a new user, with Bronze needing 1+ completed transaction as the next step', (tester) async {
    await pumpScreen(tester, const LevelsScreen(current: null, completed: 0), size: const Size(390, 1600));
    expect(find.text('No level yet'), findsOneWidget);
    expect(find.text('Complete your first transaction to reach Bronze'), findsOneWidget);
    expect(find.text('1+ completed transaction'), findsOneWidget);
    expect(find.text('Where everyone starts'), findsNothing);
    expect(find.text(tr.youReHere), findsNothing);
    final bronze = find.ancestor(of: find.text('1+ completed transaction'), matching: find.byType(Container)).first;
    expect(find.descendant(of: bronze, matching: find.text(tr.toGo('1'))), findsOneWidget);
    await snap(tester, 'levels-no-level-yet');
  });

  testWidgets('Levels marks Bronze “You’re here” after the first completed transaction', (tester) async {
    await pumpScreen(tester, const LevelsScreen(current: CleerLevel.bronze, completed: 1), size: const Size(390, 1600));
    final bronze = find.ancestor(of: find.text('1+ completed transaction'), matching: find.byType(Container)).first;
    expect(find.descendant(of: bronze, matching: find.text(tr.youReHere)), findsOneWidget);
    expect(find.text('Bronze'), findsWidgets);
  });

  testWidgets('Refer & earn counts every friend who joined, including those already paid or qualified', (tester) async {
    await pumpScreen(tester, const ReferralsScreen(), size: const Size(390, 1400), overrides: [
      referralSummaryProvider.overrideWith((ref) async => const ReferralSummary(code: 'ADA1', earned: 2000, pending: 1000, referrals: [
            Referral(name: 'Tolu Ade', status: ReferralStatus.paid, qualifyingAmount: 15000),
            Referral(name: 'Musa Bello', status: ReferralStatus.qualified),
            Referral(name: 'Chi Obi', status: ReferralStatus.joined),
            Referral(name: 'Kemi Ade', status: ReferralStatus.invited),
          ])),
    ]);
    expect(tester.widget<Text>(find.byKey(const ValueKey('ref-joined'))).data, startsWith('3 friends joined'));
    expect(find.text('4 people'), findsOneWidget);
  });

  testWidgets('wallet page names the newest payout bank, as Profile does', (tester) async {
    await pumpScreen(tester, const WalletComingSoonScreen(), size: const Size(390, 1400), overrides: _signedIn());
    await tester.pump(const Duration(milliseconds: 300));
    expect(find.text('Your payout bank: GTBank ••4821'), findsOneWidget);
    expect(latestPayoutDestination([_old, _newest]), _newest);
  });

  test('identity reasons and tiers come from app strings, not cleer_core English', () {
    expect(identityReasonText('NIN_NOT_FOUND'), contains('*346#'));
    expect(identityReasonText('SOMETHING_NEW'), tr.idReasonOther);
    expect(tierTitle(KycTier.nin), 'NIN verified');
  });

  test('the server’s account-limit refusal is shown in app words with its amounts', () {
    final text = userErrorText(DataFailure.unknown(code: 'LIMIT_EXCEEDED',
        message: 'Your account can pay or be paid ₦10,000 a day and has ₦2,500 left today. Verify your NIN to continue.'));
    expect(text, 'Your account can pay or be paid ₦10,000 a day and has ₦2,500 left today. Verify your NIN to continue.');
    expect(accountActionErrorText(DataFailure.unknown(code: 'OPEN_AGREEMENTS', message: 'Finish or cancel your 2 open agreements first.')), 'Finish or cancel your open deals first.');
  });
}
