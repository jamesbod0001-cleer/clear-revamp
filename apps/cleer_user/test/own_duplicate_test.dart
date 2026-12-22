import 'dart:async';

import 'package:cleer/domain/providers/account_recovery_provider.dart';
import 'package:cleer/domain/providers/network/network_provider.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/domain/use_cases/auth/auth_use_case.dart';
import 'package:cleer/ui/auth/auth_state.dart';
import 'package:cleer/ui/auth/verify_phone_number/widgets/recycled_number_screen.dart';
import 'package:cleer/ui/kyc/widgets/verify_identity_screen.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/misc.dart' show Override;
import 'package:result_dart/result_dart.dart';

import 'screenshots/harness.dart';

/// "You already have a Cleer account" and what follows it.
///
/// Sample person: Ngozi opened her account in March 2026 on 0803 555 0519 and verified it with her NIN. She has
/// since moved to 0812 555 7788, signed up again there, and her selfie has just matched the same NIN.

var _signOuts = 0;

class _SignedIn extends AuthUseCase {
  @override
  FutureOr<AuthState> build() => const AuthState.signedIn(identity: null, isRegistrationComplete: true);
  @override
  Future<ResultDart<void, AuthFailure>> signOut() async {
    _signOuts++;
    return Success.unit();
  }
}

class _Ngozi extends UserProfile {
  @override
  FutureOr<User?> build() => const User(
      id: 'ngozi-new', identityId: 'i2', phoneNumber: '+2348125557788', firstName: 'Ngozi', lastName: 'Okafor', flutterwaveCustomerId: 'c2');
}

/// The same person signed up from abroad, on a US number.
class _NgoziAbroad extends UserProfile {
  @override
  FutureOr<User?> build() => const User(
      id: 'ngozi-us', identityId: 'i3', phoneNumber: '+17135550142', firstName: 'Ngozi', lastName: 'Okafor', flutterwaveCustomerId: 'c3');
}

/// What verifyIdentity answers once her selfie has matched the NIN her older account holds.
final _answer = IdentityResult.fromJson(const {
  'status': 'FAILED', 'reason': 'NIN_IN_USE', 'attemptsLeft': 2,
  'otherAccountPhone': '+234 80• ••• 0519', 'otherAccountSince': '2026-03-04T09:00:00.000Z', 'otherAccountSameNumber': false,
});

List<Override> _app({required bool recoveryOn, Future<Map<String, dynamic>> Function(String password)? recover, bool abroad = false}) => [
      authUseCaseProvider.overrideWith(_SignedIn.new),
      userProfileProvider.overrideWith(abroad ? _NgoziAbroad.new : _Ngozi.new),
      connectionStatusProvider.overrideWith((ref) => Stream.value(AppConnectionStatus.connected)),
      accountLimitProvider.overrideWith((ref) async => const AccountLimit(tier: KycTier.phone, limit: 0, used: 0, remaining: 0)),
      paymentConfigurationProvider.overrideWith((ref) async => {'numberRecoveryEnabled': recoveryOn}),
      if (recover != null) accountRecoveryProvider.overrideWithValue(recover),
    ];

final _pages = [
  GoRoute(path: '/login', builder: (_, __) => const Scaffold(body: Text('log in page')), routes: [
    GoRoute(path: 'forgot_password', builder: (_, __) => const Scaffold(body: Text('forgot password page'))),
  ]),
];

void main() {
  setUp(() => _signOuts = 0);

  test('the server’s answer carries the other account only when it sent one', () {
    expect(_answer.ownsOtherAccount, isTrue);
    expect(_answer.otherAccountPhone, '+234 80• ••• 0519');
    expect(_answer.otherAccountSince!.toUtc(), DateTime.utc(2026, 3, 4, 9));
    expect(_answer.otherAccountSameNumber, isFalse);
    // The ordinary "in use" answer, for anyone whose selfie did not prove they hold the ID.
    final plain = IdentityResult.fromJson(const {'status': 'FAILED', 'reason': 'NIN_IN_USE', 'attemptsLeft': 2});
    expect(plain.ownsOtherAccount, isFalse);
    expect(plain.otherAccountSince, isNull);
  });

  group('you already have a Cleer account', () {
    testWidgets('shows the other account’s masked number and when it opened, as designed', (tester) async {
      await pumpScreen(tester, VerifyIdentityScreen(initialResult: _answer), overrides: _app(recoveryOn: true), extraRoutes: _pages);
      expect(find.text('You already have a Cleer account'), findsOneWidget);
      expect(
        find.text('This identity is verified on another account ending ••0519. One person, one account: it keeps trust scores honest.'),
        findsOneWidget,
      );
      final facts = find.byKey(const Key('id-dup-facts'));
      for (final line in ['Other account', '+234 80• ••• 0519', 'Opened', 'March 2026']) {
        expect(find.descendant(of: facts, matching: find.text(line)), findsOneWidget, reason: line);
      }
      expect(find.text('Nothing on either account is lost.'), findsOneWidget);
      expect(find.text('Log in to that account'), findsOneWidget);
      expect(find.text('I no longer have that number'), findsOneWidget);
      // Nothing that would let someone else work out the full number.
      expect(find.textContaining('8035550519'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('someone who was not shown to hold the ID gets the plain page, with no account details', (tester) async {
      await pumpScreen(
        tester,
        const VerifyIdentityScreen(initialResult: IdentityResult(status: IdentityStatus.failed, reason: 'NIN_IN_USE', attemptsLeft: 2)),
        overrides: _app(recoveryOn: true),
      );
      expect(find.byKey(const Key('id-dup-facts')), findsNothing);
      expect(find.text('You already have a Cleer account'), findsNothing);
      expect(find.textContaining('0519'), findsNothing);
    });

    testWidgets('"Log in to that account" signs out of this one and opens log in', (tester) async {
      await pumpScreen(tester, VerifyIdentityScreen(initialResult: _answer), overrides: _app(recoveryOn: true), extraRoutes: _pages);
      await tester.tap(find.byKey(const Key('id-dup-login')));
      await settle(tester);
      expect(_signOuts, 1);
      expect(find.text('log in page'), findsOneWidget);
    });

    /// Opens the prompt from [button], types [password] and confirms.
    Future<void> chooseAndMove(WidgetTester tester, Key button, String password) async {
      await tester.tap(find.byKey(button));
      await settle(tester);
      await tester.enterText(find.descendant(of: find.byKey(const Key('id-recover-password')), matching: find.byType(EditableText)), password);
      await settle(tester);
      await tester.tap(find.byKey(const Key('id-recover-yes')));
      await settle(tester);
    }

    testWidgets('"I no longer have that number" moves the account here with a password she chooses, then she logs in', (tester) async {
      final passwords = <String>[];
      await pumpScreen(
        tester,
        VerifyIdentityScreen(initialResult: _answer),
        size: const Size(390, 1000),
        overrides: _app(recoveryOn: true, recover: (password) async {
          passwords.add(password);
          return {'ok': true, 'phone': '+2348125557788', 'maskedPhone': '+234 81• ••• 7788', 'passwordSet': true};
        }),
        extraRoutes: _pages,
      );
      await tester.tap(find.byKey(const Key('id-dup-lost-number')));
      await settle(tester);
      expect(find.text('Move your account to this number?'), findsOneWidget);
      expect(
        find.text('Your other account will sign in with +234 812 555 7788 from now on, with all its deals and money. '
            'This new account is closed. Choose a new password for it.'),
        findsOneWidget,
      );
      FilledButton move() => tester.widget<FilledButton>(find.byKey(const Key('id-recover-yes')));
      expect(move().onPressed, isNull, reason: 'no password chosen yet');
      await tester.enterText(find.descendant(of: find.byKey(const Key('id-recover-password')), matching: find.byType(EditableText)), 'weak');
      await settle(tester);
      expect(move().onPressed, isNull, reason: 'the password rules are the same as at sign-up');
      // Backing out changes nothing.
      await tester.tap(find.text('Cancel'));
      await settle(tester);
      expect(passwords, isEmpty);
      expect(find.text('You already have a Cleer account'), findsOneWidget);

      await chooseAndMove(tester, const Key('id-dup-lost-number'), 'Market-day-2026');
      expect(passwords, ['Market-day-2026']);
      expect(find.text('Your account is on this number now'), findsOneWidget);
      // No code is sent anywhere: she logs in with the password she just chose.
      expect(find.text('It signs in with +234 81• ••• 7788 and the password you just chose.'), findsOneWidget);
      expect(find.text('To keep your money safe, anything you release in the next 24 hours is sent after that.'), findsOneWidget);
      expect(find.text('Set a new password'), findsNothing);

      await tester.tap(find.byKey(const Key('id-recovered-continue')));
      await settle(tester);
      expect(_signOuts, 1);
      expect(find.text('log in page'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('if the account moved but the password could not be set, she resets it with a code instead', (tester) async {
      await pumpScreen(
        tester,
        VerifyIdentityScreen(initialResult: _answer),
        size: const Size(390, 1000),
        overrides: _app(recoveryOn: true, recover: (password) async => {'ok': true, 'maskedPhone': '+234 81• ••• 7788', 'passwordSet': false}),
        extraRoutes: _pages,
      );
      await chooseAndMove(tester, const Key('id-dup-lost-number'), 'Market-day-2026');
      expect(find.text('It signs in with +234 81• ••• 7788. Set a new password to get in.'), findsOneWidget);
      await tester.tap(find.text('Set a new password'));
      await settle(tester);
      expect(find.text('forgot password page'), findsOneWidget);
    });

    testWidgets('when the server cannot move it, its reason is shown and the page stays', (tester) async {
      await pumpScreen(
        tester,
        VerifyIdentityScreen(initialResult: _answer),
        size: const Size(390, 1000),
        overrides: _app(recoveryOn: true, recover: (password) async => throw DataFailure.unknown(
            code: 'RECOVERY_NEEDS_SUPPORT', message: 'We can’t do this here. Contact Cleer Support and we’ll help you get your account back.')),
        extraRoutes: _pages,
      );
      await chooseAndMove(tester, const Key('id-dup-lost-number'), 'Market-day-2026');
      expect(find.text('We can’t do this here. Contact Cleer Support and we’ll help you get your account back.'), findsOneWidget);
      expect(find.text('You already have a Cleer account'), findsOneWidget);
      expect(find.text('Your account is on this number now'), findsNothing);
      expect(_signOuts, 0);
    });

    testWidgets('abroad: the same page and the same step, with the number shown as it is written there', (tester) async {
      // Ngozi now lives in Houston and signed up again on her US number.
      final passwords = <String>[];
      await pumpScreen(
        tester,
        VerifyIdentityScreen(initialResult: _answer),
        size: const Size(390, 1000),
        overrides: _app(abroad: true, recoveryOn: true, recover: (password) async {
          passwords.add(password);
          return {'ok': true, 'maskedPhone': '+17 ••• ••• 0142', 'passwordSet': true};
        }),
        extraRoutes: _pages,
      );
      await tester.tap(find.byKey(const Key('id-dup-lost-number')));
      await settle(tester);
      expect(find.textContaining('will sign in with +17135550142 from now on'), findsOneWidget);
      await tester.tap(find.text('Cancel'));
      await settle(tester);
      await chooseAndMove(tester, const Key('id-dup-lost-number'), 'Market-day-2026');
      expect(passwords, ['Market-day-2026']);
      expect(find.text('It signs in with +17 ••• ••• 0142 and the password you just chose.'), findsOneWidget);
    });

    testWidgets('on the same number there is no other number to have lost: logging in recovers the account', (tester) async {
      var moved = 0;
      final same = IdentityResult.fromJson(const {
        'status': 'FAILED', 'reason': 'NIN_IN_USE',
        'otherAccountPhone': '+234 81• ••• 7788', 'otherAccountSince': '2026-03-04T09:00:00.000Z', 'otherAccountSameNumber': true,
      });
      await pumpScreen(
        tester,
        VerifyIdentityScreen(initialResult: same),
        size: const Size(390, 1000),
        overrides: _app(recoveryOn: true, recover: (password) async {
          moved++;
          return {'ok': true, 'maskedPhone': '+234 81• ••• 7788', 'passwordSet': true};
        }),
        extraRoutes: _pages,
      );
      expect(find.byKey(const Key('id-dup-lost-number')), findsNothing);
      await chooseAndMove(tester, const Key('id-dup-login'), 'Market-day-2026');
      expect(moved, 1);
      expect(find.text('Your account is on this number now'), findsOneWidget);
    });
  });

  group('this number was used on Cleer before', () {
    Future<List<bool?>> open(WidgetTester tester) async {
      final answers = <bool?>[];
      await pumpScreen(
        tester,
        Scaffold(
          body: Builder(
            builder: (context) => Center(
              child: TextButton(
                onPressed: () async => answers.add(await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => const RecycledNumberScreen()))),
                child: const Text('open'),
              ),
            ),
          ),
        ),
      );
      await tester.tap(find.text('open'));
      await settle(tester);
      return answers;
    }

    testWidgets('says what happens, and nothing about the last owner', (tester) async {
      await open(tester);
      expect(find.text('This number was used on Cleer before'), findsOneWidget);
      expect(
        find.text('If you have used Cleer with this number before, this is your own account: tap “That was my account” and log in. Start fresh only if the network gave you this number recently. To protect the last owner we don’t show you their account, deals or money.'),
        findsOneWidget,
      );
      expect(find.text('Start fresh on this number'), findsOneWidget);
      final steps = [
        ('You get a new account', 'It is empty: none of the old account’s deals, money or history come with it.'),
        ('Verify with your own NIN or BVN', 'And a selfie.'),
        ('The old account is moved off this number', 'Its owner is told at once and can recover it with their ID.'),
      ];
      for (final (i, (title, body)) in steps.indexed) {
        final step = find.byKey(Key('recycled-step-${i + 1}'));
        expect(find.descendant(of: step, matching: find.text(title)), findsOneWidget, reason: title);
        expect(find.descendant(of: step, matching: find.text(body)), findsOneWidget, reason: body);
      }
      expect(find.text('Verify and start fresh'), findsOneWidget);
      expect(find.text('That was my account'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('each button gives its own answer', (tester) async {
      final answers = await open(tester);
      await tester.tap(find.byKey(const Key('recycled-start-fresh')));
      await settle(tester);
      expect(answers, [true]);
      await tester.tap(find.text('open'));
      await settle(tester);
      await tester.tap(find.byKey(const Key('recycled-my-account')));
      await settle(tester);
      expect(answers, [true, false]);
    });
  });
}
