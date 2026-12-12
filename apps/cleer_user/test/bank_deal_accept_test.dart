import 'dart:async';

import 'package:cleer/domain/providers/flutterwave/flutterwave_provider.dart';
import 'package:cleer/domain/providers/guest/sample_data.dart';
import 'package:cleer/domain/providers/payout_destination/payout_destination_provider.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/domain/providers/v7/cancel_providers.dart';
import 'package:cleer/ui/agreements/accept_agreement/state/accept_agreement_state.dart';
import 'package:cleer/ui/agreements/accept_agreement/view_model/accept_agreement_view_model.dart';
import 'package:cleer/ui/agreements/accept_agreement/widgets/accept_agreement_screen.dart';
import 'package:cleer/ui/agreements/accept_agreement/widgets/steps/agreement_details_step.dart';
import 'package:cleer_api/cleer_api.dart' show growthRepositoryProvider;
import 'package:cleer_core/cleer_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:result_dart/result_dart.dart';

import 'screenshots/details_test.dart' show guestOverrides;
import 'screenshots/harness.dart';

const _code = 'ABCD-EFGH-JKLM';
const _refusal = 'This deal pays only into the bank account the buyer named. Add that account as your payout bank, in your own name, and choose it to accept.';
const _named = NamedPayout(bankCode: '058', last4: '6789', accountName: 'ADA OKAFOR');
final _theirs = PayoutDestination(accountNumber: '0123456789', bankCode: '058', bankName: 'GTBank', accountName: 'Ada Okafor');
final _another = PayoutDestination(accountNumber: '2222226789', bankCode: '044', bankName: 'Access Bank', accountName: 'Ada Okafor');

final _preview = AgreementPreview(
    shortCode: _code, amount: 20000, currency: 'NGN', disbursementType: DisbursementType.oneTime,
    category: AgreementCategory.physicalGoods, description: 'Shoes', initiatorRole: InitiatorRole.sender,
    status: AgreementStatus.awaitingRecipient, initiator: const UserPreview(id: 'b1', firstName: 'Tolu', lastName: 'Ade'));

class _Refusing extends Fake implements GrowthRepository {
  _Refusing(this.code, this.message);
  final String code, message;
  @override
  Future<ResultDart<Object, DataFailure>> action(String action, [Map<String, dynamic> payload = const {}]) async =>
      Failure(DataFailure.unknown(code: code, message: message));
}

class _Loaded extends AcceptAgreementViewModel {
  @override
  FutureOr<AcceptAgreementState> build(String shortCode) => AcceptAgreementState(agreementPreview: _preview);
}

class _Profile extends UserProfile {
  @override
  FutureOr<User?> build() => SampleData.guestUser;
}

class _Banks extends UserPayoutDestinations {
  _Banks(this.saved);
  final List<PayoutDestination> saved;
  @override
  FutureOr<List<PayoutDestination>> build() => saved;
}

void main() {
  test('the named account is read from the server, and anything incomplete counts as an ordinary deal', () {
    final n = NamedPayout.fromJson({'locked': true, 'bankCode': '058', 'last4': '6789', 'accountName': 'ADA OKAFOR'})!;
    expect((n.bankCode, n.last4, n.accountName), ('058', '6789', 'ADA OKAFOR'));
    expect(NamedPayout.fromJson({'locked': false}), isNull);
    expect(NamedPayout.fromJson({'locked': true}), isNull, reason: 'locked to another number: no details');
    expect(NamedPayout.fromJson({'locked': true, 'bankCode': '058', 'last4': '89'}), isNull);
  });

  test('only the same bank and the same last four digits is the named account', () {
    expect(_named.matches(_theirs), isTrue);
    expect(_named.matches(_another), isFalse, reason: 'same last four digits at another bank');
    expect(_named.matches(_theirs.copyWith(accountNumber: '0123450000')), isFalse);
  });

  group('a refused acceptance', () {
    Future<ProviderContainer> refuse(String code, String message) async {
      final box = ProviderContainer(overrides: [
        growthRepositoryProvider.overrideWithValue(_Refusing(code, message)),
        acceptAgreementViewModelProvider(_code).overrideWith(_Loaded.new),
      ]);
      addTearDown(box.dispose);
      final sub = box.listen(acceptAgreementViewModelProvider(_code), (_, _) {});
      addTearDown(sub.close);
      await box.read(acceptAgreementViewModelProvider(_code).future);
      await box.read(acceptAgreementViewModelProvider(_code).notifier).acceptAgreementAsRecipient(payout: _another);
      return box;
    }

    test('goes back to the form with the reason on it, instead of a "Try again" page', () async {
      final box = await refuse('PAYOUT_MISMATCH', _refusal);
      final state = box.read(acceptAgreementViewModelProvider(_code));
      expect(state.hasError, isFalse);
      expect(state.value?.currentStep, AcceptAgreementStep.agreementDetails);
      expect(state.value?.problem, _refusal);
    });

    test('a link that is used up stays a full page: there is nothing on the form to fix', () async {
      final box = await refuse('LINK_ALREADY_USED', 'LINK_ALREADY_USED');
      expect(box.read(acceptAgreementViewModelProvider(_code)).hasError, isTrue);
    });
  });

  group('the named account card', () {
    Future<ValueNotifier<PayoutDestination?>> open(WidgetTester tester, List<PayoutDestination> saved) async {
      final chosen = ValueNotifier<PayoutDestination?>(null);
      addTearDown(chosen.dispose);
      await pumpScreen(tester, Scaffold(body: SingleChildScrollView(child: NamedPayoutCard(named: _named, saved: saved, selected: chosen))), overrides: [
        ...guestOverrides,
        getBanksProvider(CountryCode.NG).overrideWith((ref) async => const [Bank(id: '1', code: '058', name: 'GTBank')]),
      ]);
      await tester.pump();
      return chosen;
    }

    testWidgets('a seller who already saved that account has it chosen for them', (tester) async {
      final chosen = await open(tester, [_another, _theirs]);
      expect(find.text('GTBank ••••6789'), findsOneWidget);
      expect(find.text('ADA OKAFOR'), findsOneWidget);
      expect(find.byKey(const Key('namedPayoutSaved')), findsOneWidget);
      expect(chosen.value, _theirs);
    });

    testWidgets('a seller without it is asked to add it, and no other bank is chosen', (tester) async {
      final chosen = await open(tester, [_another]);
      expect(find.byKey(const Key('namedPayoutAdd')), findsOneWidget);
      expect(find.byKey(const Key('namedPayoutSaved')), findsNothing);
      expect(find.textContaining('Not your account? Decline'), findsOneWidget);
      expect(chosen.value, isNull);
    });
  });

  _wayOutTests();

  testWidgets('the accept page shows the named account in place of the bank picker, and the refusal on the form', (tester) async {
    await pumpScreen(tester, const AcceptAgreementScreen(shortCode: _code), size: const Size(390, 2200), overrides: [
      ...guestOverrides,
      userProfileProvider.overrideWith(_Profile.new),
      userPayoutDestinationsProvider.overrideWith(() => _Banks([_another])),
      namedPayoutProvider(_code).overrideWith((ref) async => _named),
      getBanksProvider(CountryCode.NG).overrideWith((ref) async => const [Bank(id: '1', code: '058', name: 'GTBank')]),
      acceptAgreementViewModelProvider(_code).overrideWith(() => _WithProblem()),
    ]);
    await tester.pump();
    expect(find.byKey(const Key('namedPayout')), findsOneWidget);
    expect(find.text('Choose your payout bank'), findsNothing);
    expect(find.byKey(const Key('acceptProblem')), findsOneWidget);
    expect(find.text(_refusal), findsOneWidget);
    expect(find.text('Try again'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}

void _wayOutTests() {
  testWidgets('a page-filling failure offers a way out as well as "Try again"', (tester) async {
    await pumpScreen(tester, const AcceptAgreementScreen(shortCode: _code), overrides: [
      ...guestOverrides,
      acceptAgreementViewModelProvider(_code).overrideWith(_Broken.new),
    ]);
    await tester.pump(const Duration(seconds: 5));
    expect(find.text('Try again'), findsOneWidget);
    expect(find.byKey(const Key('failureWayOut')), findsOneWidget);
    expect(find.text('Go to home'), findsOneWidget);
  });
}

class _WithProblem extends AcceptAgreementViewModel {
  @override
  FutureOr<AcceptAgreementState> build(String shortCode) => AcceptAgreementState(agreementPreview: _preview, problem: _refusal);
}

// A failure that fills the page always has a way out.
class _Broken extends AcceptAgreementViewModel {
  @override
  FutureOr<AcceptAgreementState> build(String shortCode) => throw const DataFailure.unknown(code: 'LOOKUP_FAILED');
}
