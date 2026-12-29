import 'dart:async';

import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/providers/guest/sample_data.dart';
import 'package:cleer/domain/providers/network/network_provider.dart';
import 'package:cleer/domain/providers/notification_settings_provider.dart';
import 'package:cleer/domain/providers/payout_destination/payout_destination_provider.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/domain/services/biometric_service.dart';
import 'package:cleer/domain/services/money_check.dart';
import 'package:cleer/domain/use_cases/auth/auth_use_case.dart';
import 'package:cleer/ui/auth/auth_state.dart';
import 'package:cleer/ui/common/money_move_gate.dart';
import 'package:cleer/ui/payment_orchestrator/state/payment_orchestrator_state.dart';
import 'package:cleer/ui/payment_orchestrator/view_model/payment_orchestrator_view_model.dart';
import 'package:cleer/ui/payment_orchestrator/widgets/payment_orchestrator_view.dart';
import 'package:cleer/ui/profile/account_security/widgets/shared_phone_screen.dart';
import 'package:cleer/ui/profile/payout_destination/view_model/payout_destination_view_model.dart';
import 'package:cleer/ui/profile/payout_destination/widgets/remove_bank_account_bottom_sheet.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:hooks_riverpod/misc.dart' show Override;
import 'package:local_auth/local_auth.dart';

import 'screenshots/harness.dart';

/// The second check on a shared phone: when "Ask again before money moves" is on, paying and changing a payout
/// bank first ask for the phone's fingerprint or face, or the account password. Sample account: Ada, whose
/// password is [_password]; anyone else holding the phone does not pass.

const _password = 'Correct-horse-9';

/// The phone's fingerprint reader. [passes] is whether the finger on it is the owner's.
class _Fingerprint extends BiometricService {
  _Fingerprint({this.available = true, this.passes = true}) : super(LocalAuthentication(), const FlutterSecureStorage());
  final bool available;
  bool passes;
  final reasons = <String>[];
  @override
  Future<bool> isAvailable() async => available;
  @override
  Future<bool> unlock({String reason = 'Unlock Cleer'}) async {
    reasons.add(reason);
    return passes;
  }
}

/// The phone's own switch, as left by whoever set the phone up.
class _Ask extends AskBeforeMoney {
  _Ask(this.on);
  final bool on;
  @override
  Future<bool> build() async => on;
  @override
  Future<void> set(bool value) async => state = AsyncData(value);
}

/// What the server answers for a password: only Ada's own is accepted.
final _passwordsTried = <String>[];
Future<void> _checkPassword(String password, String? code) async {
  _passwordsTried.add(password);
  if (password != _password) throw DataFailure.unknown(code: 'REAUTH_FAILED', message: 'Your password or verification code wasn’t accepted.');
}

List<Override> _phone({required bool askAgain, required _Fingerprint fingerprint}) => [
      askBeforeMoneyProvider.overrideWith(() => _Ask(askAgain)),
      biometricServiceProvider.overrideWith((ref) => fingerprint),
      passwordCheckProvider.overrideWithValue(_checkPassword),
    ];

const _behind = Scaffold(body: Center(child: Text('the payment page')));
Widget _gate() => const MoneyMoveGate(reason: 'Confirm it’s you to pay', child: _behind);

// A ₦2,500 wig with a ₦2,000 courier, waiting to be paid for.
final _deal = SampleData.ongoingAgreements.first.copyWith(
  status: AgreementStatus.awaitingFunding, amount: 4500, deliveryFee: 2000, description: 'Human hair wig, 18 inch', feeBearer: 'SENDER');

class _Checkout extends PaymentOrchestratorViewModel {
  @override
  Future<PaymentOrchestratorState> build(String agreementId) async =>
      PaymentOrchestratorState(agreement: _deal, currentStep: PaymentOrchestratorStep.choosePaymentMethod);
}

final _old = PayoutDestination(accountNumber: '0123456789', bankCode: '044', bankName: 'Access Bank', accountName: 'Ada Okafor', createdAt: DateTime(2026, 1, 1));

class _Banks extends UserPayoutDestinations {
  @override
  FutureOr<List<PayoutDestination>> build() => [_old];
}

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

void main() {
  TestWidgetsFlutterBinding.ensureInitialized();
  setUp(() {
    FlutterSecureStorage.setMockInitialValues({});
    _passwordsTried.clear();
  });

  group('the switch', () {
    test('is off until switched on, and is remembered on the phone', () async {
      final first = ProviderContainer();
      addTearDown(first.dispose);
      expect(await first.read(askBeforeMoneyProvider.future), false);
      await first.read(askBeforeMoneyProvider.notifier).set(true);
      expect(first.read(askBeforeMoneyProvider).value, true);

      // The app closed and opened again on the same phone.
      final later = ProviderContainer();
      addTearDown(later.dispose);
      expect(await later.read(askBeforeMoneyProvider.future), true);
      await later.read(askBeforeMoneyProvider.notifier).set(false);
      final again = ProviderContainer();
      addTearDown(again.dispose);
      expect(await again.read(askBeforeMoneyProvider.future), false);
    });
  });

  group('before paying', () {
    testWidgets('a phone that is not set to ask goes straight to the payment page', (tester) async {
      final finger = _Fingerprint();
      await pumpScreen(tester, _gate(), overrides: _phone(askAgain: false, fingerprint: finger));
      expect(find.text('the payment page'), findsOneWidget);
      expect(find.byKey(const Key('money-check')), findsNothing);
      expect(finger.reasons, isEmpty);
    });

    testWidgets('a phone set to ask shows nothing of the payment until the owner’s fingerprint passes', (tester) async {
      final finger = _Fingerprint();
      await pumpScreen(tester, _gate(), overrides: _phone(askAgain: true, fingerprint: finger));
      expect(find.text('the payment page'), findsNothing);
      expect(find.text('Confirm it’s you'), findsOneWidget);
      expect(find.text('This phone asks again before money moves.'), findsOneWidget);
      expect(finger.reasons, isEmpty, reason: 'the phone is only asked when the button is tapped');

      await tester.tap(find.byKey(const Key('money-check-confirm')));
      await settle(tester);
      expect(finger.reasons, ['Confirm it’s you to pay']);
      expect(find.text('the payment page'), findsOneWidget);
      expect(_passwordsTried, isEmpty);
      expect(tester.takeException(), isNull);
    });

    testWidgets('someone else’s finger is not enough: the password is asked for, and a wrong one is refused', (tester) async {
      final finger = _Fingerprint(passes: false);
      await pumpScreen(tester, _gate(), overrides: _phone(askAgain: true, fingerprint: finger));
      await tester.tap(find.byKey(const Key('money-check-confirm')));
      await settle(tester);
      expect(find.byKey(const Key('money-check-password')), findsOneWidget);
      expect(find.text('Enter your Cleer password to continue. Nothing moves until you do.'), findsOneWidget);
      FilledButton confirm() => tester.widget<FilledButton>(find.byKey(const Key('money-check-password-confirm')));
      expect(confirm().onPressed, isNull, reason: 'nothing typed yet');

      await tester.enterText(find.byKey(const Key('money-check-password-field')), 'a-guess');
      await settle(tester);
      await tester.tap(find.byKey(const Key('money-check-password-confirm')));
      await settle(tester);
      expect(_passwordsTried, ['a-guess']);
      expect(tester.widget<Text>(find.byKey(const Key('money-check-error'))).data, 'Your password or verification code wasn’t accepted.');
      expect(find.text('the payment page'), findsNothing);

      // Giving up leaves the payment page closed.
      await tester.tap(find.text('Cancel'));
      await settle(tester);
      expect(find.text('the payment page'), findsNothing);
      expect(find.byKey(const Key('money-check')), findsOneWidget);
    });

    testWidgets('a phone with no fingerprint or face asks for the password, and the right one opens the page', (tester) async {
      final finger = _Fingerprint(available: false);
      await pumpScreen(tester, _gate(), overrides: _phone(askAgain: true, fingerprint: finger));
      await tester.tap(find.byKey(const Key('money-check-confirm')));
      await settle(tester);
      expect(finger.reasons, isEmpty);
      await tester.enterText(find.byKey(const Key('money-check-password-field')), _password);
      await settle(tester);
      await tester.tap(find.byKey(const Key('money-check-password-confirm')));
      await settle(tester);
      expect(_passwordsTried, [_password]);
      expect(find.text('the payment page'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the real payment page stays shut behind the check, then opens on the deal', (tester) async {
      final finger = _Fingerprint();
      await pumpScreen(tester, PaymentOrchestratorView(agreement: _deal), size: const Size(390, 1400), overrides: [
        ..._phone(askAgain: true, fingerprint: finger),
        paymentOrchestratorViewModelProvider(_deal.id!).overrideWith(_Checkout.new),
        paymentConfigurationProvider.overrideWith((ref) async => {'paymentEnvironment': 'sandbox', 'paymentMethods': ['BANK_TRANSFER', 'USSD']}),
      ]);
      expect(find.byKey(const Key('money-check')), findsOneWidget);
      expect(find.byKey(const ValueKey('pay-header')), findsNothing);
      await tester.tap(find.byKey(const Key('money-check-confirm')));
      await settle(tester);
      expect(find.byKey(const ValueKey('pay-header')), findsOneWidget);
      expect(find.text('Amount to pay'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });
  });

  group('before changing a bank', () {
    Future<List<PayoutDestination>> open(WidgetTester tester, {required bool askAgain, required _Fingerprint finger}) async {
      final removed = <PayoutDestination>[];
      await pumpScreen(
        tester,
        Scaffold(body: Builder(builder: (context) => Center(child: TextButton(onPressed: () => RemoveBankAccountBottomSheet.show(context, _old), child: const Text('open'))))),
        size: const Size(390, 1200),
        overrides: [
          ..._phone(askAgain: askAgain, fingerprint: finger),
          userPayoutDestinationsProvider.overrideWith(_Banks.new),
          payoutAccountRemoveProvider.overrideWithValue((account, moveTo, secret) async {
            removed.add(account);
            return {'removed': true};
          }),
        ],
      );
      await tester.tap(find.text('open'));
      await settle(tester);
      await tester.tap(find.text('Remove Account'));
      await settle(tester);
      return removed;
    }

    testWidgets('on a phone set to ask, the account is only removed once the owner is checked', (tester) async {
      final finger = _Fingerprint();
      final removed = await open(tester, askAgain: true, finger: finger);
      expect(finger.reasons, ['Confirm it’s you to change a bank account']);
      expect(removed.map((a) => a.accountNumber), ['0123456789']);
    });

    testWidgets('someone who fails the check changes nothing', (tester) async {
      final finger = _Fingerprint(passes: false);
      final removed = await open(tester, askAgain: true, finger: finger);
      final prompt = find.byKey(const Key('money-check-password'));
      expect(prompt, findsOneWidget);
      // The sheet behind has a Cancel of its own; this is the one on the password prompt.
      await tester.tap(find.descendant(of: prompt, matching: find.text('Cancel')));
      await settle(tester);
      expect(removed, isEmpty);
      expect(find.text('Remove Bank Account?'), findsOneWidget, reason: 'the sheet is still there to try again');
    });

    testWidgets('a phone that is not set to ask removes it as before', (tester) async {
      final finger = _Fingerprint();
      final removed = await open(tester, askAgain: false, finger: finger);
      expect(finger.reasons, isEmpty);
      expect(removed, hasLength(1));
    });
  });

  group('switching it on and off', () {
    List<Override> page(_Fingerprint finger, {required bool askAgain}) => [
          ..._phone(askAgain: askAgain, fingerprint: finger),
          authUseCaseProvider.overrideWith(_Auth.new),
          connectionStatusProvider.overrideWith((ref) => Stream.value(AppConnectionStatus.connected)),
          guestModeProvider.overrideWith(_GuestOff.new),
          userProfileProvider.overrideWith(_Me.new),
          biometricEnabledProvider.overrideWith((ref) async => false),
          notificationSettingsProvider.overrideWith(
            (ref) async => NotificationSettings(const {'push': true, 'email': false, 'sms': false}, const {'push': true, 'email': true, 'sms': true}),
          ),
        ];
    Switch askSwitch(WidgetTester tester) => tester.widget<Switch>(find.byKey(const Key('shared-ask-again')));

    testWidgets('turning it on checks the person first', (tester) async {
      final finger = _Fingerprint();
      await pumpScreen(tester, const SharedPhoneScreen(), overrides: page(finger, askAgain: false));
      expect(find.text('Fingerprint, face or password before paying or changing a bank'), findsOneWidget);
      expect(askSwitch(tester).value, false);
      await tester.tap(find.byKey(const Key('shared-ask-again')));
      await settle(tester);
      expect(finger.reasons, ['Confirm it’s you to turn this on']);
      expect(askSwitch(tester).value, true);
    });

    testWidgets('only the account holder can turn it off', (tester) async {
      final finger = _Fingerprint(passes: false);
      await pumpScreen(tester, const SharedPhoneScreen(), overrides: page(finger, askAgain: true));
      expect(askSwitch(tester).value, true);
      await tester.tap(find.byKey(const Key('shared-ask-again')));
      await settle(tester);
      expect(finger.reasons, ['Confirm it’s you to turn this off']);
      // The finger was not the owner's, so the password is asked for; without it the switch stays on.
      await tester.enterText(find.byKey(const Key('money-check-password-field')), 'a-guess');
      await settle(tester);
      await tester.tap(find.byKey(const Key('money-check-password-confirm')));
      await settle(tester);
      await tester.tap(find.text('Cancel'));
      await settle(tester);
      expect(askSwitch(tester).value, true);

      // The owner, with the password.
      await tester.tap(find.byKey(const Key('shared-ask-again')));
      await settle(tester);
      await tester.enterText(find.byKey(const Key('money-check-password-field')), _password);
      await settle(tester);
      await tester.tap(find.byKey(const Key('money-check-password-confirm')));
      await settle(tester);
      expect(askSwitch(tester).value, false);
      expect(tester.takeException(), isNull);
    });
  });
}
