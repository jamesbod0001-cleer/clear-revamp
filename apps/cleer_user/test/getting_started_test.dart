import 'dart:async';

import 'package:cleer/domain/providers/network/network_provider.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/domain/use_cases/auth/auth_use_case.dart';
import 'package:cleer/ui/auth/add_email_address/widgets/add_email_address_screen.dart';
import 'package:cleer/ui/auth/auth_state.dart';
import 'package:cleer/ui/auth/verify_phone_number/widgets/otp_help_row.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/kyc/widgets/verify_identity_screen.dart';
import 'package:cleer/ui/splash/widgets/splash_screen.dart';
import 'package:cleer/ui/trust/trust_screens.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'screenshots/harness.dart';

/// The getting-started screens against the design: what each one says, and that every tap does what it shows.

class _Starting extends AuthUseCase {
  @override
  FutureOr<AuthState> build() => const AuthState.unknown();
}

class _SignedIn extends AuthUseCase {
  @override
  FutureOr<AuthState> build() => const AuthState.signedIn(identity: null, isRegistrationComplete: false);
}

class _Profile extends UserProfile {
  @override
  FutureOr<User?> build() => const User(
      id: 'u1', identityId: 'i1', phoneNumber: '+2348035551234', firstName: 'Tunde', lastName: 'Bakare', flutterwaveCustomerId: 'c1');
}

final _online = connectionStatusProvider.overrideWith((ref) => Stream.value(AppConnectionStatus.connected));

/// Sample sign-ups: the number as typed, and the masked form the sign-in service hands back.
const _mtnNumber = '+2348031234567';
const _gloNumber = '+2348051234567';
const _unknownRangeNumber = '+2348041234567';
const _ukNumber = '+447700900123';
const _destination = '+234***4567';

/// What the code screen's resend row was asked to do.
class _Sends {
  int texts = 0, whatsApps = 0, calls = 0, numberChanges = 0;
}

Future<_Sends> _pumpResendRow(
  WidgetTester tester, {
  int seconds = 45,
  bool whatsApp = true,
  bool call = false,
  bool texted = true,
  String phoneNumber = _mtnNumber,
}) async {
  final sends = _Sends();
  await pumpScreen(
    tester,
    Scaffold(
      body: Padding(
        padding: const EdgeInsets.all(18),
        child: OtpHelpRow(
          seconds: seconds,
          requiresSmsConsent: false,
          onResendSms: () async => sends.texts++,
          onSendWhatsApp: whatsApp ? () async => sends.whatsApps++ : null,
          onCallMe: call ? () async => sends.calls++ : null,
          lateCodeDestination: texted ? _destination : null,
          phoneNumber: texted ? phoneNumber : null,
          onChangeNumber: () => sends.numberChanges++,
        ),
      ),
    ),
  );
  return sends;
}

Future<void> _openLateCode(WidgetTester tester) async {
  await tester.tap(find.byKey(const Key('otp-code-not-arriving')));
  await settle(tester);
  expect(find.text(tr.otpLateTitle), findsOneWidget);
}

void main() {
  group('opening screen', () {
    testWidgets('shows the mark, the name, the promise and who handles payments', (tester) async {
      await pumpScreen(tester, const SplashScreen(), overrides: [authUseCaseProvider.overrideWith(_Starting.new)]);
      expect(find.byKey(const Key('splash-wordmark')), findsOneWidget);
      expect(find.text('Cleer'), findsOneWidget);
      expect(find.text('Payment held safely until delivery'), findsOneWidget);
      expect(find.text('Payments by Flutterwave'), findsOneWidget);
      expect(find.byType(Image), findsOneWidget);
      // Still checking the sign-in, so nothing to act on yet.
      expect(find.text(tr.tryAgain), findsNothing);
      // The design draws no spinner here.
      expect(find.byType(CircularProgressIndicator), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('fits a short phone without overflowing', (tester) async {
      await pumpScreen(tester, const SplashScreen(), size: const Size(320, 568), overrides: [authUseCaseProvider.overrideWith(_Starting.new)]);
      expect(find.text('Payments by Flutterwave'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('where your money is', () {
    testWidgets('explains the hold, then the four steps under one heading', (tester) async {
      await pumpScreen(tester, const WhereMoneyIsScreen());
      expect(find.text('Held safely through Flutterwave'), findsOneWidget);
      expect(find.textContaining('and held until the deal is done.'), findsOneWidget);
      expect(find.text('What happens to it'), findsOneWidget);
      for (var step = 1; step <= 4; step++) {
        expect(find.descendant(of: find.byKey(Key('where-money-step-$step')), matching: find.text('$step')), findsOneWidget);
      }
      expect(find.text('Locked when you pay'), findsOneWidget);
      expect(find.text('Held if there’s a problem'), findsOneWidget);
      expect(find.text(tr.trustMoneyNeverOutside), findsOneWidget);
      // Fees & deadlines is opened from Profile, not from here.
      expect(find.text(tr.trustFeesDeadlines), findsNothing);
      expect(tester.takeException(), isNull);
    });
  });

  group('code not arriving', () {
    test('the wait reads as minutes and seconds', () {
      expect(otpCountdown(45), '0:45');
      expect(otpCountdown(9), '0:09');
      expect(otpCountdown(0), '0:00');
      expect(otpCountdown(75), '1:15');
    });

    testWidgets('the code screen shows the wait, WhatsApp and the link together', (tester) async {
      await _pumpResendRow(tester);
      expect(find.textContaining('Resend code in'), findsOneWidget);
      expect(find.text('Send via WhatsApp'), findsOneWidget);
      expect(find.text('Code not arriving?'), findsOneWidget);
      expect(find.text(tr.signupResendCode), findsNothing);
    });

    testWidgets('a code sent by email has no "code not arriving" link', (tester) async {
      await _pumpResendRow(tester, texted: false);
      expect(find.text('Code not arriving?'), findsNothing);
    });

    testWidgets('sending on WhatsApp from the code screen says so and waits before another', (tester) async {
      final sends = await _pumpResendRow(tester);
      await tester.tap(find.byKey(const Key('otp-whatsapp')));
      await settle(tester);
      expect(sends.whatsApps, 1);
      expect(find.text('Sent on WhatsApp'), findsOneWidget);
      await tester.tap(find.byKey(const Key('otp-whatsapp')), warnIfMissed: false);
      await settle(tester);
      expect(sends.whatsApps, 1, reason: 'no second send while the first is still on its way');
    });

    testWidgets('opens with every way to get the code and both notes', (tester) async {
      await _pumpResendRow(tester, call: true);
      await _openLateCode(tester);
      expect(find.text('Texts can be slow on some networks. Pick another way: the newest code is the one that works.'), findsOneWidget);
      expect(find.text('Text me again'), findsOneWidget);
      // The network is read from the number, and the number is shown with its middle hidden.
      expect(find.textContaining('MTN · 0803 ••• 4567 · wait 0:'), findsOneWidget);
      expect(find.text('Send it on WhatsApp'), findsOneWidget);
      expect(find.text('To the same number'), findsOneWidget);
      expect(find.text('Call me and read it out'), findsOneWidget);
      expect(find.text('To the same number, in English'), findsOneWidget);
      expect(
        find.text('Do Not Disturb (DND) can block our texts. On MTN, text ALLOW to ${CleerRules.dndShortcode} to let them through. It can take up to a day, so pick another way above for now.'),
        findsOneWidget,
      );
      expect(find.text('Never share this code. Cleer staff will not ask for it.'), findsOneWidget);
      expect(find.text('Change phone number'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('each network gets its own words for lifting DND', (tester) async {
      await _pumpResendRow(tester, phoneNumber: _gloNumber);
      await _openLateCode(tester);
      expect(find.textContaining('Glo · 0805 ••• 4567'), findsOneWidget);
      expect(find.textContaining('On Glo, text CANCEL to 2442'), findsOneWidget);
      expect(find.textContaining('ALLOW'), findsNothing);
    });

    testWidgets('a Nigerian number on a range we do not know gets the regulator\'s keyword and no network name', (tester) async {
      await _pumpResendRow(tester, phoneNumber: _unknownRangeNumber);
      await _openLateCode(tester);
      expect(find.textContaining('0804 ••• 4567 · wait 0:'), findsOneWidget);
      expect(find.textContaining(' · 0804'), findsNothing, reason: 'no network in front of the number');
      expect(find.textContaining('Text ${CleerRules.dndAllowKeyword} to 2442 on your line'), findsOneWidget);
    });

    testWidgets('call me places one call and returns to the code screen', (tester) async {
      final sends = await _pumpResendRow(tester, call: true);
      await _openLateCode(tester);
      await tester.tap(find.byKey(const Key('late-code-call')));
      await settle(tester);
      expect(sends.calls, 1);
      expect(sends.texts + sends.whatsApps, 0);
      expect(find.text(tr.otpLateTitle), findsNothing);
      expect(find.textContaining('Resend code in'), findsOneWidget, reason: 'the wait starts again');
    });

    testWidgets('where calls are not switched on, the row is not offered', (tester) async {
      await _pumpResendRow(tester);
      await _openLateCode(tester);
      expect(find.byKey(const Key('late-code-call')), findsNothing);
      expect(find.text('Call me and read it out'), findsNothing);
    });

    testWidgets('another text cannot go out until the wait is over', (tester) async {
      final sends = await _pumpResendRow(tester, seconds: 3);
      await _openLateCode(tester);
      await tester.tap(find.byKey(const Key('late-code-text')), warnIfMissed: false);
      await settle(tester);
      expect(sends.texts, 0);
      expect(find.text(tr.otpLateTitle), findsOneWidget, reason: 'still on the screen');

      await tester.pump(const Duration(seconds: 3));
      await settle(tester);
      // The wait is gone from the line under "Text me again".
      expect(find.text('MTN · 0803 ••• 4567'), findsOneWidget);
      await tester.tap(find.byKey(const Key('late-code-text')));
      await settle(tester);
      expect(sends.texts, 1);
      expect(find.text(tr.otpLateTitle), findsNothing, reason: 'back on the code screen to enter the new code');
      expect(find.textContaining('Resend code in'), findsOneWidget, reason: 'the wait starts again');
    });

    testWidgets('WhatsApp sends once and returns to the code screen', (tester) async {
      final sends = await _pumpResendRow(tester);
      await _openLateCode(tester);
      await tester.tap(find.byKey(const Key('late-code-whatsapp')));
      await settle(tester);
      expect(sends.whatsApps, 1);
      expect(sends.texts, 0);
      expect(find.text(tr.otpLateTitle), findsNothing);
      expect(find.text('Sent on WhatsApp'), findsOneWidget);
    });

    testWidgets('change phone number closes the screen and goes back to the number', (tester) async {
      final sends = await _pumpResendRow(tester);
      await _openLateCode(tester);
      await tester.tap(find.byKey(const Key('late-code-change-number')));
      await settle(tester);
      expect(sends.numberChanges, 1);
      expect(find.text(tr.otpLateTitle), findsNothing);
      expect(sends.texts + sends.whatsApps, 0);
    });

    testWidgets('with no other way to offer, the DND note does not point to one', (tester) async {
      await _pumpResendRow(tester, whatsApp: false);
      await _openLateCode(tester);
      expect(find.text('Send it on WhatsApp'), findsNothing);
      expect(find.textContaining('pick another way above'), findsNothing);
      expect(find.text('Do Not Disturb (DND) can block our texts. On MTN, text ALLOW to 2442 to let them through. It can take up to a day.'), findsOneWidget);
    });

    testWidgets('a number outside Nigeria is shown as it was masked and is not told about DND', (tester) async {
      await _pumpResendRow(tester, phoneNumber: _ukNumber);
      await _openLateCode(tester);
      expect(find.textContaining('$_destination · wait 0:'), findsOneWidget);
      expect(find.byKey(const Key('late-code-dnd')), findsNothing);
      expect(find.text('Never share this code. Cleer staff will not ask for it.'), findsOneWidget);
    });
  });

  group('add your email', () {
    testWidgets('says why, promises privacy, and only sends a code to a real address', (tester) async {
      await pumpScreen(
        tester,
        const AddEmailAddressScreen(),
        overrides: [_online],
        extraRoutes: const [],
      );
      expect(find.text('Add your email'), findsOneWidget);
      expect(
        find.text('We send receipts and statements there, and it’s a second way back into your account if you lose your number.'),
        findsOneWidget,
      );
      expect(find.text('We never show your email to the other person in a deal.'), findsOneWidget);
      expect(find.text('Skip for now'), findsOneWidget);

      FilledButton sendCode() => tester.widget<FilledButton>(find.ancestor(of: find.text('Send code'), matching: find.byType(FilledButton)));
      expect(sendCode().onPressed, isNull, reason: 'nothing typed yet');
      await tester.enterText(find.byType(TextField).first, 'tunde@');
      await settle(tester);
      expect(sendCode().onPressed, isNull, reason: 'not an email address yet');
      await tester.enterText(find.byType(TextField).first, 'tunde@example.com');
      await settle(tester);
      expect(sendCode().onPressed, isNotNull);
      expect(tester.takeException(), isNull);
    });
  });

  group('selfie did not match', () {
    final overrides = [
      authUseCaseProvider.overrideWith(_SignedIn.new),
      userProfileProvider.overrideWith(_Profile.new),
      _online,
      accountLimitProvider.overrideWith((ref) async => const AccountLimit(tier: KycTier.phone, limit: 50000, used: 0, remaining: 50000)),
    ];

    testWidgets('says what to fix and that nothing on the account changed', (tester) async {
      await pumpScreen(
        tester,
        const VerifyIdentityScreen(signup: true, initialResult: IdentityResult(status: IdentityStatus.failed, reason: 'FACE_MISMATCH', attemptsLeft: 2)),
        overrides: overrides,
      );
      expect(find.text('We couldn’t match your selfie'), findsOneWidget);
      expect(find.text('Can you see your whole face clearly? If the photo is dark, blurry or cropped, tap Try again.'), findsOneWidget);
      expect(find.text('Nothing changed on your account. Your limit stays the same and money already held is safe.'), findsOneWidget);
      expect(find.text('Try again'), findsOneWidget);
      expect(find.text('Contact support'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('another kind of block does not carry the selfie reassurance', (tester) async {
      await pumpScreen(
        tester,
        const VerifyIdentityScreen(signup: true, initialResult: IdentityResult(status: IdentityStatus.manualReview, reason: 'NAME_MISMATCH')),
        overrides: overrides,
      );
      expect(find.byKey(const Key('id-nothing-changed')), findsNothing);
    });
  });
}
