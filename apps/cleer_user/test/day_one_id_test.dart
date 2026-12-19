import 'dart:async';

import 'package:cleer/domain/providers/network/network_provider.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/domain/use_cases/auth/auth_use_case.dart';
import 'package:cleer/ui/auth/auth_state.dart';
import 'package:cleer/ui/core/localization/user_error.dart';
import 'package:cleer/ui/kyc/kyc_text.dart';
import 'package:cleer/ui/kyc/widgets/legacy_nin_banner.dart';
import 'package:cleer/ui/kyc/widgets/limit_gate.dart';
import 'package:cleer/ui/kyc/widgets/verify_identity_screen.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/misc.dart';

import 'screenshots/harness.dart';

/// Production gives a phone-only account no allowance: ID is verified before the first transaction. The testing
/// deploy keeps an allowance. The app is told which by the server's own figures and never quotes one of its own.

class _SignedIn extends AuthUseCase {
  @override
  FutureOr<AuthState> build() => const AuthState.signedIn(identity: null, isRegistrationComplete: false);
}

class _Profile extends UserProfile {
  @override
  FutureOr<User?> build() => const User(
      id: 'u1', identityId: 'i1', phoneNumber: '+2348035551234', firstName: 'Tunde', lastName: 'Bakare', flutterwaveCustomerId: 'c1');
}

/// What get-account-limit answers for a new phone-only account in production and on the testing deploy.
const _production = AccountLimit(tier: KycTier.phone, limit: 0, used: 0, remaining: 0, nextTier: KycTier.nin, nextLimit: 1000000);
const _testing = AccountLimit(tier: KycTier.phone, limit: 50000, used: 0, remaining: 50000, nextTier: KycTier.nin, nextLimit: 1000000);

List<Override> _account(AccountLimit limit) => [
      authUseCaseProvider.overrideWith(_SignedIn.new),
      userProfileProvider.overrideWith(_Profile.new),
      connectionStatusProvider.overrideWith((ref) => Stream.value(AppConnectionStatus.connected)),
      accountLimitProvider.overrideWith((ref) async => limit),
    ];

void main() {
  group('what the account may do', () {
    test('a phone-only account in production can transact nothing until it is verified', () {
      expect(_production.idRequired, isTrue);
      expect(_production.mustVerifyId, isTrue);
      for (final amount in [100.0, 2500.0, 49999.0]) {
        expect(_production.allows(amount), isFalse, reason: '$amount');
      }
      expect(_production.usedFraction, 1);
    });

    test('the testing allowance still works, up to its own figure', () {
      expect(_testing.idRequired, isFalse);
      expect(_testing.mustVerifyId, isFalse);
      expect(_testing.allows(2500), isTrue);
      expect(_testing.allows(50000), isFalse);
      const used = AccountLimit(tier: KycTier.phone, limit: 50000, used: 50000, remaining: 0);
      expect(used.mustVerifyId, isTrue);
      expect(used.idRequired, isFalse, reason: 'it used an allowance up; it was not refused one');
    });

    test('a verified account is never asked again, whatever the deploy', () {
      const verified = AccountLimit(tier: KycTier.nin, limit: 1000000, used: 0, remaining: 1000000);
      expect(verified.idRequired, isFalse);
      expect(verified.mustVerifyId, isFalse);
      expect(verified.allows(2500), isTrue);
    });
  });

  group('the sheet that stops a payment', () {
    testWidgets('in production it asks for ID and compares no amounts', (tester) async {
      await pumpScreen(tester, const Scaffold(body: LimitReachedSheet(limit: _production, amount: 2500)));
      expect(tester.widget<Text>(find.byKey(const Key('limit-sheet-title'))).data, 'Verify your ID to start');
      expect(
        tester.widget<Text>(find.byKey(const Key('limit-sheet-body'))).data,
        'Cleer checks who you are before any money moves. It takes about 2 minutes. After that you can pay or be paid up to ₦50,000 a day.',
      );
      expect(find.textContaining('₦0'), findsNothing);
      expect(find.textContaining('₦50,000'), findsNothing);
      expect(tester.widget<FilledButton>(find.widgetWithText(FilledButton, 'Verify NIN · 2 minutes')).onPressed, isNotNull);
      expect(find.text('Not now'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('on the testing deploy it quotes the allowance the server gave', (tester) async {
      const nearly = AccountLimit(tier: KycTier.phone, limit: 50000, used: 48000, remaining: 2000, nextTier: KycTier.nin, nextLimit: 1000000);
      await pumpScreen(tester, const Scaffold(body: LimitReachedSheet(limit: nearly, amount: 2500)));
      expect(tester.widget<Text>(find.byKey(const Key('limit-sheet-title'))).data, 'Verify your NIN to continue');
      expect(
        tester.widget<Text>(find.byKey(const Key('limit-sheet-body'))).data,
        '₦2,500 is more than your remaining ₦2,000. Unverified accounts can transact below ₦50,000 a day. '
        'Verification is required before reaching ₦50,000. Verifying raises it to ₦1,000,000.',
      );
      expect(tester.takeException(), isNull);
    });

    testWidgets('the allowance in the sentence is the server’s, not a figure kept in the app', (tester) async {
      const other = AccountLimit(tier: KycTier.phone, limit: 30000, used: 29000, remaining: 1000, nextTier: KycTier.nin, nextLimit: 800000);
      await pumpScreen(tester, const Scaffold(body: LimitReachedSheet(limit: other, amount: 2500)));
      final body = tester.widget<Text>(find.byKey(const Key('limit-sheet-body'))).data!;
      expect(body, contains('below ₦30,000 a day'));
      expect(body, contains('raises it to ₦800,000'));
      expect(body, isNot(contains('50,000')));
    });
  });

  group('what the server says when it refuses', () {
    test('the ID-required refusal is shown in the app’s words, with no limit quoted', () {
      // The sentence limits.ts sends (ID_REQUIRED_TEXT).
      final text = userErrorText(DataFailure.unknown(
          code: 'LIMIT_EXCEEDED', message: 'Verify your NIN or BVN before your first transaction. It takes about 2 minutes.'));
      expect(text, 'Verify your ID to start. Cleer checks who you are before any money moves. It takes about 2 minutes.');
      expect(refusedBeforePayment(DataFailure.unknown(code: 'LIMIT_EXCEEDED', message: 'x')), isTrue);
    });

    test('an ordinary limit refusal still quotes its amounts', () {
      final text = userErrorText(DataFailure.unknown(
          code: 'LIMIT_EXCEEDED', message: 'Your account can pay or be paid ₦50,000 a day and has ₦2,000 left today. Verify your NIN to continue.'));
      expect(text, 'Your account can pay or be paid ₦50,000 a day and has ₦2,000 left today. Verify your NIN to continue.');
    });
  });

  group('the reminder on Home and Profile', () {
    testWidgets('a new account in production is told to verify before it starts', (tester) async {
      await pumpScreen(tester, const Scaffold(body: LegacyNinBanner(firstTime: true)));
      expect(find.text('Verify your ID to start'), findsOneWidget);
      expect(find.text('Cleer checks who you are before any money moves. It takes about 2 minutes.'), findsOneWidget);
      expect(find.text('Verify your NIN to keep using Cleer'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('an older account that used its allowance keeps its own message', (tester) async {
      await pumpScreen(tester, const Scaffold(body: LegacyNinBanner()));
      expect(find.text('Verify your NIN to keep using Cleer'), findsOneWidget);
      expect(find.text('Verify your ID to start'), findsNothing);
    });
  });

  group('Verify ID', () {
    testWidgets('in production the page shows nothing can move on a phone number alone', (tester) async {
      await pumpScreen(tester, const VerifyIdentityScreen(), overrides: _account(_production));
      final ladder = find.byKey(const Key('id-limit-ladder'));
      for (final line in ['Now · phone only', '₦0', 'After NIN or BVN', '₦1,000,000', 'Registered business (CAC)', '₦20,000,000']) {
        expect(find.descendant(of: ladder, matching: find.text(line)), findsOneWidget, reason: line);
      }
      expect(find.text('₦50,000'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('on the testing deploy it shows the allowance the server gave', (tester) async {
      await pumpScreen(tester, const VerifyIdentityScreen(), overrides: _account(_testing));
      final ladder = find.byKey(const Key('id-limit-ladder'));
      expect(find.descendant(of: ladder, matching: find.text('₦50,000')), findsOneWidget);
      expect(find.descendant(of: ladder, matching: find.text('₦0')), findsNothing);
    });

    test('the level descriptions carry no amount of their own', () {
      expect(tierRequirement(KycTier.phone), 'Phone number confirmed');
      expect(tierRequirement(KycTier.nin), 'NIN or BVN + selfie');
      for (final spec in TierSpec.all) {
        expect(spec.requirement, isNot(contains('₦')), reason: spec.title);
      }
      expect(TierSpec.all.map((t) => t.limit), [CleerRules.limitPhone, CleerRules.limitId, CleerRules.limitBusiness]);
    });
  });
}
