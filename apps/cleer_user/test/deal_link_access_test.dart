import 'dart:async';

import 'package:cleer/domain/providers/flutterwave/flutterwave_provider.dart';
import 'package:cleer/domain/providers/v7/cancel_providers.dart';
import 'package:cleer/domain/use_cases/auth/auth_use_case.dart';
import 'package:cleer/ui/agreements/accept_agreement/state/accept_agreement_state.dart';
import 'package:cleer/ui/agreements/accept_agreement/view_model/accept_agreement_view_model.dart';
import 'package:cleer/ui/agreements/accept_agreement/widgets/accept_agreement_screen.dart';
import 'package:cleer/ui/agreements/accept_agreement/widgets/link_locked_view.dart';
import 'package:cleer/ui/auth/auth_state.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'screenshots/details_test.dart' show guestOverrides;
import 'screenshots/harness.dart';

// Who may see a shared deal link (30 Dec 2026). The server refuses with a code and no deal details; the page says why
// and offers the one thing that helps (sign in, or add the account), never Accept or Decline.
const _code = 'C2SF-2LCN-2BJ4';

class _Refused extends AcceptAgreementViewModel {
  _Refused(this.message);
  final String message;
  @override
  FutureOr<AcceptAgreementState> build(String shortCode) => throw DataFailure.unknown(code: 'BackendException', message: message);
}

class _SignedIn extends AuthUseCase {
  @override
  FutureOr<AuthState> build() => const AuthState.signedIn(identity: null);
}

const _accepted = 'LINK_ALREADY_USED|This deal has already been accepted.';
const _notForYou = 'DEAL_NOT_FOR_YOU|This deal isn’t for you. It pays into OPay ••••9765. If that’s your account, add it as a payout bank in your own name, then open the link again.';
const _signIn = 'SIGN_IN_TO_CHECK|Someone wants to pay you through Cleer. Sign in to see if this deal is for you.';

/// The link page, refused with [message]; '/login' records where signing in comes back to.
Future<List<String>> _open(WidgetTester tester, String message, {bool signedIn = false, NamedPayout? named}) async {
  final logins = <String>[];
  await pumpScreen(tester, const AcceptAgreementScreen(shortCode: _code), overrides: [
    // Signed out is the guest set's own; signed in replaces its sign-in state.
    for (final o in guestOverrides.skip(signedIn ? 1 : 0)) o,
    if (signedIn) authUseCaseProvider.overrideWith(_SignedIn.new),
    acceptAgreementViewModelProvider(_code).overrideWith(() => _Refused(message)),
    namedPayoutProvider(_code).overrideWith((ref) async => named),
    getBanksProvider(CountryCode.NG).overrideWith((ref) async => const [Bank(id: '1', code: '999992', name: 'OPay')]),
  ], extraRoutes: [
    GoRoute(path: '/login', builder: (_, state) {
      logins.add(state.uri.queryParameters['redirect-to'] ?? '');
      return const Text('login');
    }),
  ]);
  await tester.pump();
  return logins;
}

void _noAcceptOrDecline() {
  expect(find.text('Decline'), findsNothing);
  expect(find.textContaining('Accept'), findsNothing);
  expect(find.text('Try again'), findsNothing);
}

void main() {
  test('the server’s refusals are read as the page states', () {
    expect(linkBlockReasonFrom(StateError(_accepted)), LinkBlockReason.used);
    expect(linkBlockReasonFrom(StateError(_notForYou)), LinkBlockReason.notForYou);
    expect(linkBlockReasonFrom(StateError(_signIn)), LinkBlockReason.signInToCheck);
    expect(linkBlockReasonFrom(const DataFailure.unknown(code: 'BackendException', message: _notForYou)), LinkBlockReason.notForYou);
  });

  testWidgets('an accepted deal, signed out: already accepted, and sign in if it is yours', (tester) async {
    final logins = await _open(tester, _accepted);
    expect(find.text('This deal has already been accepted'), findsOneWidget);
    expect(find.textContaining('If this is your deal, sign in to see it.'), findsOneWidget);
    _noAcceptOrDecline();
    await tester.tap(find.text('Sign in'));
    await tester.pumpAndSettle();
    expect(logins, ['/a/$_code']);
  });

  testWidgets('an accepted deal, signed in and not on it: already accepted, nothing to do', (tester) async {
    await _open(tester, _accepted, signedIn: true);
    expect(find.text('This deal has already been accepted'), findsOneWidget);
    expect(find.textContaining('sign in'), findsNothing);
    expect(find.text('Sign in'), findsNothing);
    expect(find.text('Report this link'), findsNothing, reason: 'an accepted deal is not a scam');
    _noAcceptOrDecline();
  });

  testWidgets('a bank-account deal, signed in, not their account: not for you, the bank and last four digits, add it', (tester) async {
    await _open(tester, _notForYou, signedIn: true, named: const NamedPayout(bankCode: '999992', last4: '9765', accountName: 'ADA EZE'));
    expect(find.text('This deal isn’t for you'), findsOneWidget);
    expect(find.text('It pays into OPay ••••9765. If that’s your account, add it as a payout bank in your own name, then open the link again.'), findsOneWidget);
    expect(find.textContaining('ADA EZE'), findsNothing, reason: 'the bank and last four digits only');
    expect(find.text('Add payout bank'), findsOneWidget);
    _noAcceptOrDecline();
  });

  testWidgets('a bank-account deal, signed in, account not readable: the same, without naming the account', (tester) async {
    await _open(tester, _notForYou, signedIn: true);
    expect(find.text('This deal isn’t for you'), findsOneWidget);
    expect(find.textContaining('It pays into a bank account that isn’t saved as yours on Cleer.'), findsOneWidget);
    expect(find.text('Add payout bank'), findsOneWidget);
    _noAcceptOrDecline();
  });

  testWidgets('a bank-account deal, signed out: someone wants to pay you, sign in to see if it is for you', (tester) async {
    final logins = await _open(tester, _signIn);
    expect(find.text('Someone wants to pay you through Cleer'), findsOneWidget);
    expect(find.text('Sign in to see if this deal is for you.'), findsOneWidget);
    expect(find.textContaining('9765'), findsNothing);
    _noAcceptOrDecline();
    await tester.tap(find.text('Sign in'));
    await tester.pumpAndSettle();
    expect(logins, ['/a/$_code']);
  });

  testWidgets('a number-locked link is unchanged', (tester) async {
    await _open(tester, 'LINK_LOCKED_TO_OTHER_NUMBER|This agreement is for a different phone number.', signedIn: true);
    expect(find.text('Report this link'), findsOneWidget);
    _noAcceptOrDecline();
  });
}
