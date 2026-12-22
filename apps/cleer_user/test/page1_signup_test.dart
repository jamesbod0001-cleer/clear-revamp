import 'dart:async';

import 'package:cleer/domain/providers/network/network_provider.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/domain/use_cases/auth/auth_use_case.dart';
import 'package:cleer/ui/auth/abroad/bank_check_screen.dart';
import 'package:cleer/ui/auth/auth_state.dart';
import 'package:cleer/ui/common/pickers.dart';
import 'package:cleer/ui/core/format/naira.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/kyc/widgets/verify_identity_screen.dart';
import 'package:cleer/ui/referrals/widgets/referral_landing_screen.dart';
import 'package:cleer_api/cleer_api.dart' show growthRepositoryProvider;
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_core/data/countries.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/misc.dart' show Override;
import 'package:result_dart/result_dart.dart';

import 'screenshots/harness.dart';

/// Four pages on the way in: the invite landing, the phone-country sheet, the bank check for someone signing up from
/// abroad, and "this ID is already on another account". Sample people and sample server answers stand in for the
/// backend; every amount shown is the one the server or the shared rules give.

class _SignedIn extends AuthUseCase {
  @override
  FutureOr<AuthState> build() => const AuthState.signedIn(identity: null, isRegistrationComplete: true);
}

class _Person extends UserProfile {
  _Person(this.phone);
  final String phone;
  @override
  FutureOr<User?> build() => User(id: 'me', identityId: 'i1', phoneNumber: phone, firstName: 'Ngozi', lastName: 'Okafor', flutterwaveCustomerId: 'c1');
}

/// A stand-in server: answers each action or lookup from [answers], in order when a list is given, and remembers
/// what it was asked.
class _Server extends Fake implements GrowthRepository {
  _Server(this.answers);
  final Map<String, Object> answers;
  final calls = <(String, Map<String, dynamic>)>[];
  final _asked = <String, int>{};

  Future<ResultDart<Object, DataFailure>> _answer(String name, Map<String, dynamic> payload) async {
    calls.add((name, payload));
    final a = answers[name];
    if (a == null) return const Failure(DataFailure.unknown(code: 'UNAVAILABLE', message: 'The service is not available.'));
    if (a is List) {
      final i = _asked.update(name, (n) => n + 1, ifAbsent: () => 0);
      return Success(a[i < a.length ? i : a.length - 1] as Object);
    }
    return Success(a);
  }

  @override
  Future<ResultDart<Object, DataFailure>> action(String action, [Map<String, dynamic> payload = const {}]) => _answer(action, payload);
  @override
  Future<ResultDart<Object, DataFailure>> publicLookup(String kind, Map<String, dynamic> params) => _answer(kind, params);
}

/// The pages the buttons lead to, each standing in for the real one.
final _pages = [
  for (final (path, label) in [
    ('/create_account', 'create account page'),
    ('/login', 'log in page'),
    ('/profile/help_support', 'support page'),
  ])
    GoRoute(path: path, builder: (_, __) => Scaffold(body: Text(label))),
];

Future<void> _clear(WidgetTester tester) => tester.pumpWidget(const SizedBox.shrink());

const _tunde = {'found': true, 'name': 'Tunde A.', 'verified': true, 'trust': 82, 'completed': 12};

/// What the server sends when a bank check starts.
Map<String, dynamic> _check({int amount = 50}) => {
      'id': 'bc1', 'reference': 'CLR-7K2M', 'amount': amount,
      'account': {'number': '7830014255', 'bank': 'Wema Bank', 'name': 'Cleer / Flutterwave'},
    };

void main() {
  group('invite landing', () {
    testWidgets('as designed: who invited you, how it works, and the two ways on', (tester) async {
      await pumpScreen(tester, const ReferralLandingScreen(code: 'TUNDE8K2'), extraRoutes: _pages, overrides: [
        referrerProvider('TUNDE8K2').overrideWith((ref) async => _tunde),
      ]);
      expect(find.text('Tunde invited you to Cleer'), findsOneWidget);
      expect(find.text('Buy and sell with anyone, safely. The payment is held safely until the buyer confirms delivery.'), findsOneWidget);
      final card = find.byKey(const Key('ref-land-referrer'));
      expect(find.descendant(of: card, matching: find.text('Tunde A.')), findsOneWidget);
      expect(find.descendant(of: card, matching: find.text('TA')), findsOneWidget);
      expect(find.descendant(of: card, matching: find.text('Trust 82 · 12 completed deals')), findsOneWidget);
      expect(find.byKey(const Key('ref-land-verified')), findsOneWidget);
      expect(find.text('How it works'), findsOneWidget);
      final steps = ['Buyer and seller agree a deal on Cleer.', 'The buyer pays into Cleer. The seller can see it’s paid.', 'The buyer confirms, and Cleer pays the seller.'];
      for (final (i, step) in steps.indexed) {
        expect(find.descendant(of: find.byKey(Key('ref-land-step-${i + 1}')), matching: find.text(step)), findsOneWidget, reason: step);
      }
      expect(find.text('Free to join. Cleer never asks you to pay to receive money.'), findsOneWidget);
      expect(find.text('Create a free account'), findsOneWidget);
      expect(find.text('I already have an account'), findsOneWidget);
      expect(tester.takeException(), isNull);
    });

    testWidgets('the two buttons open sign-up and log in', (tester) async {
      Future<void> open() async {
        await _clear(tester);
        await pumpScreen(tester, const ReferralLandingScreen(code: 'TUNDE8K2'), extraRoutes: _pages, overrides: [
          referrerProvider('TUNDE8K2').overrideWith((ref) async => _tunde),
        ]);
      }

      await open();
      await tester.tap(find.byKey(const Key('ref-land-create')));
      await settle(tester);
      expect(find.text('create account page'), findsOneWidget);
      await open();
      await tester.tap(find.byKey(const Key('ref-land-login')));
      await settle(tester);
      expect(find.text('log in page'), findsOneWidget);
    });

    testWidgets('the server is asked who the code belongs to, and only once', (tester) async {
      final server = _Server({'referrer': _tunde});
      await pumpScreen(tester, const ReferralLandingScreen(code: 'TUNDE8K2'), extraRoutes: _pages, overrides: [growthRepositoryProvider.overrideWithValue(server)]);
      expect(server.calls.single.$1, 'referrer');
      expect(server.calls.single.$2, {'code': 'TUNDE8K2'});
      expect(find.text('Tunde invited you to Cleer'), findsOneWidget);
    });

    testWidgets('a code that names nobody still invites, without naming anyone', (tester) async {
      final server = _Server({'referrer': const {'found': false}});
      await pumpScreen(tester, const ReferralLandingScreen(code: 'NOBODY99'), extraRoutes: _pages, overrides: [growthRepositoryProvider.overrideWithValue(server)]);
      expect(find.text('You’re invited to Cleer'), findsOneWidget);
      expect(find.byKey(const Key('ref-land-referrer')), findsNothing);
      expect(find.text('Create a free account'), findsOneWidget);
    });

    testWidgets('when the lookup can’t be reached the page still works', (tester) async {
      await pumpScreen(tester, const ReferralLandingScreen(code: 'TUNDE8K2'), extraRoutes: _pages, overrides: [growthRepositoryProvider.overrideWithValue(_Server({}))]);
      expect(find.text('You’re invited to Cleer'), findsOneWidget);
      expect(find.text('Create a free account'), findsOneWidget);
      expect(find.text('I already have an account'), findsOneWidget);
    });

    testWidgets('someone new is not given a score they have not earned', (tester) async {
      await pumpScreen(tester, const ReferralLandingScreen(code: 'ADA2X9'), extraRoutes: _pages, overrides: [
        referrerProvider('ADA2X9').overrideWith((ref) async => {'found': true, 'name': 'Ada O.', 'verified': false, 'trust': null, 'completed': 0}),
      ]);
      expect(find.text('Ada invited you to Cleer'), findsOneWidget);
      expect(tester.widget<Text>(find.byKey(const Key('ref-land-record'))).data, 'New account');
      expect(find.textContaining('Trust'), findsNothing);
      expect(find.byKey(const Key('ref-land-verified')), findsNothing);
    });

    testWidgets('one finished deal reads as one deal', (tester) async {
      await pumpScreen(tester, const ReferralLandingScreen(code: 'ADA2X9'), extraRoutes: _pages, overrides: [
        referrerProvider('ADA2X9').overrideWith((ref) async => {'found': true, 'name': 'Ada O.', 'verified': true, 'trust': 55, 'completed': 1}),
      ]);
      expect(find.text('Trust 55 · 1 completed deal'), findsOneWidget);
    });
  });

  group('phone number country', () {
    test('Nigeria first, then where people abroad most often are, then every country by name', () {
      final all = pickerCountries('', includeNigeria: true);
      expect(all.first.iso, 'NG');
      expect([for (final c in all.skip(1).take(popularCountryIsos.length)) c.iso], popularCountryIsos);
      expect(all.length, countries.length + 1);
      // Nobody is listed twice.
      expect({for (final c in all) c.iso}.length, all.length);
      // Signing up from abroad: Nigeria is not a choice.
      expect(pickerCountries('', includeNigeria: false).any((c) => c.iso == 'NG'), isFalse);
    });

    test('search by name, by code, or by the two letters', () {
      expect([for (final c in pickerCountries('ghana', includeNigeria: true)) c.name], ['Ghana']);
      expect([for (final c in pickerCountries('+44', includeNigeria: true)) c.iso], contains('GB'));
      expect([for (final c in pickerCountries('+1', includeNigeria: true)) c.name], containsAll(['United States', 'Canada']));
      expect(pickerCountries('+234', includeNigeria: true).first.iso, 'NG');
      expect(pickerCountries('nig', includeNigeria: true).first.iso, 'NG');
      expect(pickerCountries('nig', includeNigeria: false).any((c) => c.iso == 'NG'), isFalse);
      expect(pickerCountries('zzzz', includeNigeria: true), isEmpty);
    });

    test('the United Kingdom shows as UK, everyone else by their own two letters', () {
      expect(countryLetters(countryByIso('GB')), 'UK');
      expect(countryLetters(countryByIso('US')), 'US');
      expect(countryLetters(nigeriaCountry), 'NG');
    });

    Widget host({bool includeNigeria = true, String? selected, String? title}) => Scaffold(
          body: Builder(
            builder: (context) => _Picked(open: () => showCountryPicker(context, includeNigeria: includeNigeria, selectedIso: selected, title: title)),
          ),
        );

    testWidgets('the sheet as designed: title, search, and the country in use ticked', (tester) async {
      await pumpScreen(tester, host(selected: 'NG'), size: const Size(390, 1400));
      await tester.tap(find.text('choose'));
      await tester.pumpAndSettle();
      expect(find.text('Phone number country'), findsOneWidget);
      expect(find.text('Search country or code, e.g. Ghana or +1'), findsOneWidget);
      final nigeria = find.byKey(const Key('country-NG'));
      for (final part in ['NG', 'Nigeria', '+234']) {
        expect(find.descendant(of: nigeria, matching: find.text(part)), findsOneWidget, reason: part);
      }
      expect(find.descendant(of: nigeria, matching: find.byKey(const Key('country-selected'))), findsOneWidget);
      final uk = find.byKey(const Key('country-GB'));
      for (final part in ['UK', 'United Kingdom', '+44']) {
        expect(find.descendant(of: uk, matching: find.text(part)), findsOneWidget, reason: part);
      }
      expect(find.descendant(of: uk, matching: find.byKey(const Key('country-selected'))), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('searching narrows the list, and tapping a country chooses it', (tester) async {
      await pumpScreen(tester, host(), size: const Size(390, 1400));
      await tester.tap(find.text('choose'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('country-search')), 'ghana');
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('country-GH')), findsOneWidget);
      expect(find.byKey(const Key('country-NG')), findsNothing);
      await tester.tap(find.byKey(const Key('country-GH')));
      await tester.pumpAndSettle();
      expect(find.text('picked Ghana +233'), findsOneWidget);
    });

    testWidgets('nothing matching says so, and closing chooses nothing', (tester) async {
      await pumpScreen(tester, host(), size: const Size(390, 1400));
      await tester.tap(find.text('choose'));
      await tester.pumpAndSettle();
      await tester.enterText(find.byKey(const Key('country-search')), 'zzzz');
      await tester.pumpAndSettle();
      expect(find.text(tr.nothingMatchesThat), findsOneWidget);
      await tester.tap(find.byKey(const Key('country-close')));
      await tester.pumpAndSettle();
      expect(find.text('picked nothing'), findsOneWidget);
    });

    testWidgets('abroad sign-up does not offer Nigeria; an address picker says "Country"', (tester) async {
      await pumpScreen(tester, host(includeNigeria: false, selected: 'GB', title: tr.pickCountryTitle), size: const Size(390, 1400));
      await tester.tap(find.text('choose'));
      await tester.pumpAndSettle();
      expect(find.text('Country'), findsOneWidget);
      expect(find.text('Phone number country'), findsNothing);
      expect(find.byKey(const Key('country-NG')), findsNothing);
      expect(find.descendant(of: find.byKey(const Key('country-GB')), matching: find.byKey(const Key('country-selected'))), findsOneWidget);
    });
  });

  test('an account number reads in groups of four', () {
    expect(groupedDigits('7830014255'), '7830 0142 55');
    expect(groupedDigits('12345678'), '1234 5678');
    expect(groupedDigits('123'), '123');
    expect(groupedDigits(''), '');
  });

  group('bank check', () {
    List<Override> app(_Server server) => [
          growthRepositoryProvider.overrideWithValue(server),
          authUseCaseProvider.overrideWith(_SignedIn.new),
          userProfileProvider.overrideWith(() => _Person('+447911123456')),
        ];

    testWidgets('as designed, at the amount the server asks for', (tester) async {
      final server = _Server({'bankCheckStart': _check()});
      await pumpScreen(tester, BankCheckScreen(onDone: () {}), size: const Size(390, 1400), extraRoutes: _pages, overrides: app(server));
      // The page asks for the account to send to as it opens: there is no bank to choose first.
      expect(server.calls.single.$1, 'bankCheckStart');
      expect(server.calls.single.$2, isEmpty);
      expect(find.text('Prove the bank account is yours'), findsOneWidget);
      expect(
        find.text('Send ₦50 from a Nigerian bank account in your own name. We read the name on the transfer, add it as your payout bank, and refund the ₦50.'),
        findsOneWidget,
      );
      final details = find.byKey(const Key('bank-check-details'));
      for (final line in ['Bank', 'Wema Bank', 'Account number', '7830 0142 55', 'Account name', 'Cleer / Flutterwave', 'Narration', 'CLR-7K2M', 'Amount', '₦50']) {
        expect(find.descendant(of: details, matching: find.text(line)), findsOneWidget, reason: line);
      }
      expect(find.text('Type the narration exactly. It is how we find your transfer.'), findsOneWidget);
      expect(find.text('No Nigerian number needed. Your NIN or BVN and a Nigerian bank account in your name prove it’s you.'), findsOneWidget);
      expect(find.text('If the account is already linked to another Cleer account, it isn’t added and we refund your ₦50.'), findsOneWidget);
      expect(find.descendant(of: find.byKey(const Key('bank-check-primary')), matching: find.text('I’ve sent ₦50')), findsOneWidget);
      expect(find.text('Use another way'), findsOneWidget);
      // The figure is the rule's, and the page shows whatever the server says.
      expect(naira(CleerRules.bankCheckAmount), '₦50');
      expect(tester.takeException(), isNull);
    });

    testWidgets('the amount is never the page’s own: a different figure from the server shows everywhere', (tester) async {
      await pumpScreen(tester, BankCheckScreen(onDone: () {}), size: const Size(390, 1400), extraRoutes: _pages, overrides: app(_Server({'bankCheckStart': _check(amount: 100)})));
      expect(find.textContaining('₦50'), findsNothing);
      expect(find.textContaining('Send ₦100 from a Nigerian bank account'), findsOneWidget);
      expect(find.descendant(of: find.byKey(const Key('bank-check-details')), matching: find.text('₦100')), findsOneWidget);
      expect(find.descendant(of: find.byKey(const Key('bank-check-primary')), matching: find.text('I’ve sent ₦100')), findsOneWidget);
    });

    testWidgets('"I’ve sent" keeps asking until the transfer is seen, then the account is theirs', (tester) async {
      var done = 0;
      final server = _Server({
        'bankCheckStart': _check(),
        'bankCheckStatus': [
          const {'status': 'PENDING'},
          const {'status': 'MATCHED', 'senderAccountName': 'NGOZI OKAFOR', 'bankName': 'GTBank', 'last4': '4410'},
        ],
      });
      await pumpScreen(tester, BankCheckScreen(onDone: () => done++), size: const Size(390, 1400), extraRoutes: _pages, overrides: app(server));
      await tester.tap(find.byKey(const Key('bank-check-primary')));
      await tester.pump();
      expect(find.byKey(const Key('bank-check-waiting')), findsOneWidget);
      // First ask: not seen yet. Second ask: matched.
      await tester.pump(BankCheckScreen.pollEvery);
      await tester.pump();
      expect(find.byKey(const Key('bank-check-matched')), findsNothing);
      await tester.pump(BankCheckScreen.pollEvery);
      await tester.pump();
      expect(find.byKey(const Key('bank-check-matched')), findsOneWidget);
      expect(find.textContaining('GTBank ••4410 matches your verified name'), findsOneWidget);
      expect([for (final c in server.calls) c.$1], ['bankCheckStart', 'bankCheckStatus', 'bankCheckStatus']);
      expect(server.calls.last.$2, {'id': 'bc1'});
      // Nothing more is asked once it has matched.
      await tester.pump(BankCheckScreen.pollEvery * 3);
      expect(server.calls, hasLength(3));
      await tester.tap(find.byKey(const Key('bank-check-primary')));
      await tester.pump();
      expect(done, 1);
    });

    testWidgets('an account already on another Cleer account is refused, and says the money was refunded', (tester) async {
      final server = _Server({
        'bankCheckStart': _check(),
        'bankCheckStatus': const {'status': 'MISMATCH', 'reason': 'ACCOUNT_IN_USE', 'senderAccountName': 'NGOZI OKAFOR'},
      });
      await pumpScreen(tester, BankCheckScreen(onDone: () {}), size: const Size(390, 1400), extraRoutes: _pages, overrides: app(server));
      await tester.tap(find.byKey(const Key('bank-check-primary')));
      await tester.pump();
      await tester.pump(BankCheckScreen.pollEvery);
      await tester.pump();
      expect(find.byKey(const Key('bank-check-mismatch')), findsOneWidget);
      expect(find.textContaining('NGOZI OKAFOR is already linked to another Cleer account'), findsOneWidget);
      expect(find.textContaining('We’ve refunded your ₦50'), findsOneWidget);
      // Trying again starts a fresh check with its own narration.
      await tester.tap(find.byKey(const Key('bank-check-again')));
      await tester.pump();
      await tester.pump();
      expect([for (final c in server.calls) c.$1].where((n) => n == 'bankCheckStart'), hasLength(2));
      expect(find.byKey(const Key('bank-check-mismatch')), findsNothing);
    });

    testWidgets('an account in someone else’s name is refused too', (tester) async {
      final server = _Server({
        'bankCheckStart': _check(),
        'bankCheckStatus': const {'status': 'MISMATCH', 'senderAccountName': 'CHIDI EZE'},
      });
      await pumpScreen(tester, BankCheckScreen(onDone: () {}), size: const Size(390, 1400), extraRoutes: _pages, overrides: app(server));
      await tester.tap(find.byKey(const Key('bank-check-primary')));
      await tester.pump();
      await tester.pump(BankCheckScreen.pollEvery);
      await tester.pump();
      expect(find.textContaining('CHIDI EZE isn’t in your name'), findsOneWidget);
    });

    Future<void> answer(WidgetTester tester, _Server server) async {
      await pumpScreen(tester, BankCheckScreen(onDone: () {}), size: const Size(390, 1400), extraRoutes: _pages, overrides: app(server));
      await tester.tap(find.byKey(const Key('bank-check-primary')));
      await tester.pump();
      await tester.pump(BankCheckScreen.pollEvery);
      await tester.pump();
    }

    testWidgets('a close match is accepted and says why', (tester) async {
      await answer(tester, _Server({
        'bankCheckStart': _check(),
        'bankCheckStatus': const {'status': 'MATCHED', 'outcome': 'CLOSE_MATCH', 'senderAccountName': 'NGOZI OKAFOR', 'bankName': 'GTBank', 'last4': '4410'},
      }));
      expect(find.byKey(const Key('bank-check-matched')), findsOneWidget);
      expect(find.byKey(const Key('bank-check-close')), findsOneWidget);
    });

    testWidgets('a business account is refused', (tester) async {
      await answer(tester, _Server({
        'bankCheckStart': _check(),
        'bankCheckStatus': const {'status': 'MISMATCH', 'outcome': 'BUSINESS', 'senderAccountName': 'OKAFOR VENTURES LTD'},
      }));
      expect(find.text(tr.ckxBankBusiness('OKAFOR VENTURES LTD')), findsOneWidget);
    });

    testWidgets('a wrong amount says what came in and what went back, and starts a new check', (tester) async {
      final server = _Server({
        'bankCheckStart': _check(),
        'bankCheckStatus': const {'status': 'WRONG_AMOUNT', 'outcome': 'WRONG_AMOUNT', 'receivedAmount': 500, 'returned': 489.25},
      });
      await answer(tester, server);
      expect(find.text(tr.ckxBankWrongAmount('₦500', '₦489.25', '₦50')), findsOneWidget);
      await tester.tap(find.byKey(const Key('bank-check-new')));
      await tester.pump();
      await tester.pump();
      expect([for (final c in server.calls) c.$1].where((n) => n == 'bankCheckStart'), hasLength(2));
    });

    testWidgets('a new surname asks for proof; once sent it waits for a person', (tester) async {
      await answer(tester, _Server({
        'bankCheckStart': _check(),
        'bankCheckStatus': const {'status': 'REVIEW', 'outcome': 'SURNAME_CHANGED', 'senderAccountName': 'NGOZI BELLO', 'proofSent': false},
      }));
      expect(find.byKey(const Key('bank-check-surname')), findsOneWidget);
      expect(find.byKey(const Key('bank-check-upload-proof')), findsOneWidget);
      expect(find.descendant(of: find.byKey(const Key('bank-check-primary')), matching: find.text(tr.doThisLater)), findsOneWidget);
    });

    testWidgets('proof already sent: no second upload', (tester) async {
      await answer(tester, _Server({
        'bankCheckStart': _check(),
        'bankCheckStatus': const {'status': 'REVIEW', 'outcome': 'SURNAME_CHANGED', 'senderAccountName': 'NGOZI BELLO', 'proofSent': true},
      }));
      expect(find.byKey(const Key('bank-check-proof-sent')), findsOneWidget);
      expect(find.byKey(const Key('bank-check-upload-proof')), findsNothing);
    });

    testWidgets('a transfer not seen in time says not to send twice, and "Check again" asks again', (tester) async {
      final server = _Server({'bankCheckStart': _check(), 'bankCheckStatus': const {'status': 'PENDING'}});
      await pumpScreen(tester, BankCheckScreen(onDone: () {}), size: const Size(390, 1400), extraRoutes: _pages, overrides: app(server));
      await tester.tap(find.byKey(const Key('bank-check-primary')));
      await tester.pump();
      for (var i = 0; i < BankCheckScreen.pollTries; i++) {
        await tester.pump(BankCheckScreen.pollEvery);
      }
      await tester.pump();
      expect(find.byKey(const Key('bank-check-late')), findsOneWidget);
      expect(find.byKey(const Key('bank-check-error')), findsNothing);
      expect(find.descendant(of: find.byKey(const Key('bank-check-primary')), matching: find.text(tr.ckxCheckAgain)), findsOneWidget);
      final asked = server.calls.length;
      await tester.tap(find.byKey(const Key('bank-check-primary')));
      await tester.pump();
      await tester.pump(BankCheckScreen.pollEvery);
      expect(server.calls.length, greaterThan(asked));
      expect(server.calls.where((c) => c.$1 == 'bankCheckStart'), hasLength(1), reason: 'the same check, not a new one');
    });

    testWidgets('"Use another way" opens Cleer Support', (tester) async {
      await pumpScreen(tester, BankCheckScreen(onDone: () {}), size: const Size(390, 1400), extraRoutes: _pages, overrides: app(_Server({'bankCheckStart': _check()})));
      await tester.tap(find.byKey(const Key('bank-check-other-way')));
      await settle(tester);
      expect(find.text('support page'), findsOneWidget);
    });

    testWidgets('when the check can’t be started it says so, and it can be left for later', (tester) async {
      var done = 0;
      final server = _Server({});
      await pumpScreen(tester, BankCheckScreen(onDone: () => done++), size: const Size(390, 1400), extraRoutes: _pages, overrides: app(server));
      expect(find.byKey(const Key('bank-check-error')), findsOneWidget);
      expect(find.byKey(const Key('bank-check-details')), findsNothing);
      // With no account to send to, "I've sent" does nothing.
      await tester.tap(find.byKey(const Key('bank-check-primary')), warnIfMissed: false);
      await tester.pump();
      expect([for (final c in server.calls) c.$1], ['bankCheckStart']);
      await tester.tap(find.byKey(const Key('bank-check-later')));
      await tester.pump();
      expect(done, 1);
    });
  });

  group('this ID is already on another account', () {
    List<Override> app() => [
          authUseCaseProvider.overrideWith(_SignedIn.new),
          userProfileProvider.overrideWith(() => _Person('+2348125557788')),
          connectionStatusProvider.overrideWith((ref) => Stream.value(AppConnectionStatus.connected)),
          accountLimitProvider.overrideWith((ref) async => const AccountLimit(tier: KycTier.phone, limit: 0, used: 0, remaining: 0)),
          paymentConfigurationProvider.overrideWith((ref) async => {'numberRecoveryEnabled': false}),
        ];
    const ninUsed = IdentityResult(status: IdentityStatus.failed, reason: 'NIN_IN_USE', attemptsLeft: 2);
    const bvnUsed = IdentityResult(status: IdentityStatus.failed, reason: 'BVN_IN_USE', attemptsLeft: 2);

    testWidgets('as designed, saying only what Cleer does today', (tester) async {
      await pumpScreen(tester, const VerifyIdentityScreen(initialResult: ninUsed), overrides: app(), extraRoutes: _pages);
      expect(find.text('This NIN is already on another account'), findsOneWidget);
      expect(find.text('This NIN is already linked to another Cleer account. Contact support if this is you.'), findsOneWidget);
      expect(
        find.text('If someone used your NIN without asking, tell Cleer Support. A person checks both accounts and can freeze the other one. You may need a selfie and one more ID.'),
        findsOneWidget,
      );
      expect(find.text('This is my NIN, help me'), findsOneWidget);
      expect(find.text('Use my BVN instead'), findsOneWidget);
      // No promise that the other account is locked by itself, and nothing about whose account it is.
      expect(find.textContaining('we lock'), findsNothing);
      expect(find.textContaining('••'), findsNothing);
      expect(tester.takeException(), isNull);
    });

    testWidgets('"help me" opens Cleer Support', (tester) async {
      await pumpScreen(tester, const VerifyIdentityScreen(initialResult: ninUsed), overrides: app(), extraRoutes: _pages);
      await tester.tap(find.byKey(const Key('id-used-help')));
      await settle(tester);
      expect(find.text('support page'), findsOneWidget);
    });

    testWidgets('"Use my BVN instead" goes back to enter a BVN', (tester) async {
      await pumpScreen(tester, const VerifyIdentityScreen(initialResult: ninUsed), overrides: app(), extraRoutes: _pages);
      await tester.tap(find.byKey(const Key('id-used-other')));
      await settle(tester);
      expect(find.byKey(const Key('id-used-head')), findsNothing);
      expect(find.textContaining('BVN'), findsWidgets);
    });

    testWidgets('a BVN in use says BVN and offers the NIN', (tester) async {
      await pumpScreen(tester, const VerifyIdentityScreen(initialResult: bvnUsed), overrides: app(), extraRoutes: _pages);
      expect(find.text('This BVN is already on another account'), findsOneWidget);
      expect(find.text('This is my BVN, help me'), findsOneWidget);
      expect(find.text('Use my NIN instead'), findsOneWidget);
    });
  });
}

/// A button that opens the picker and then says what came back.
class _Picked extends StatefulWidget {
  const _Picked({required this.open});
  final Future<Country?> Function() open;
  @override
  State<_Picked> createState() => _PickedState();
}

class _PickedState extends State<_Picked> {
  String? result;
  @override
  Widget build(BuildContext context) => Column(children: [
        TextButton(
          onPressed: () async {
            final c = await widget.open();
            setState(() => result = c == null ? 'picked nothing' : 'picked ${c.name} ${c.dial}');
          },
          child: const Text('choose'),
        ),
        if (result != null) Text(result!),
      ]);
}
