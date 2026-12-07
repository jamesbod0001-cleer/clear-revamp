import 'package:cleer/domain/providers/guest/sample_data.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/domain/use_cases/agreement/agreement_use_case.dart';
import 'package:cleer/ui/agreements/create_agreement/state/create_agreement_state.dart';
import 'package:cleer_api/cleer_api.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:result_dart/result_dart.dart';

class _User extends UserProfile {
  @override
  Future<User?> build() async => SampleData.guestUser.copyWith(id: 'buyer');
}

class _Agreements implements AgreementRepository {
  DataFailure? failure;
  final ids = <String>[];
  @override
  Future<ResultDart<Agreement, DataFailure>> createAndPublishAgreement(Agreement a,
      {required Map<String, dynamic> options, List<({String name, double amount, DateTime releaseDate})> milestones = const []}) async {
    ids.add(a.id!);
    if (failure != null) return Failure(failure!);
    return Success(a.copyWith(status: AgreementStatus.awaitingRecipient));
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Unused implements FlutterwaveRepository, PayoutDestinationRepository, MilestoneRepository, GrowthRepository {
  @override
  dynamic noSuchMethod(Invocation i) => throw StateError('No separate calls expected: ${i.memberName}');
}

void main() {
  final form = CreateAgreementFormData(
    initiatorRole: InitiatorRole.sender,
    amount: '9000',
    category: AgreementCategory.physicalGoods,
    disbursementType: DisbursementType.oneTime,
    releaseDate: DateTime(2030),
    description: 'Phone',
    feeBearer: 'SPLIT',
  );

  test('the id of a create attempt is kept only while the first send may have reached the server', () async {
    final agreements = _Agreements();
    final c = ProviderContainer(overrides: [
      userProfileProvider.overrideWith(_User.new),
      agreementRepositoryProvider.overrideWithValue(agreements),
      milestoneRepositoryProvider.overrideWithValue(_Unused()),
      growthRepositoryProvider.overrideWithValue(_Unused()),
      flutterwaveRepositoryProvider.overrideWithValue(_Unused()),
      payoutDestinationRepositoryProvider.overrideWithValue(_Unused()),
    ]);
    addTearDown(c.dispose);
    await c.read(userProfileProvider.future);
    final useCase = c.read(agreementUseCaseProvider.notifier);

    // A timeout: the server may have created it, so the retry carries the same id.
    agreements.failure = const DataFailure.unknown(message: 'Connection timed out. Please check your internet.');
    await useCase.initiateAgreement(form);
    await useCase.initiateAgreement(form);
    expect(agreements.ids[1], agreements.ids[0]);

    // Still being created on the server: same id again.
    agreements.failure = const DataFailure.unknown(code: 'CREATE_IN_PROGRESS', message: 'This agreement is still being created.');
    await useCase.initiateAgreement(form);
    expect(agreements.ids[2], agreements.ids[0]);

    // The server refused: nothing exists under that id, so the next try starts clean.
    agreements.failure = const DataFailure.unknown(code: 'CREATE_FAILED', message: 'We couldn’t save the milestones. Please try again.');
    await useCase.initiateAgreement(form);
    expect(agreements.ids[3], agreements.ids[0]);
    agreements.failure = null;
    await useCase.initiateAgreement(form);
    expect(agreements.ids[4], isNot(agreements.ids[0]));

    // After a success the same details are a new agreement.
    await useCase.initiateAgreement(form);
    expect(agreements.ids[5], isNot(agreements.ids[4]));
  });

  test('only a refusal from the server ends an attempt', () {
    expect(keepsCreateAttempt(const DataFailure.unknown(message: 'Connection timed out. Please check your internet.')), true);
    expect(keepsCreateAttempt(const DataFailure.unknown(code: 'NetworkException', message: 'offline')), true);
    expect(keepsCreateAttempt(const DataFailure.unknown(code: 'BackendException', message: 'Execution timed out.')), true);
    expect(keepsCreateAttempt(const DataFailure.unauthorizedException()), true);
    expect(keepsCreateAttempt(const DataFailure.unknown(code: 'CREATE_IN_PROGRESS')), true);
    expect(keepsCreateAttempt(const DataFailure.unknown(code: 'ALREADY_CREATED')), false);
    expect(keepsCreateAttempt(const DataFailure.unknown(code: 'INVALID_INVITED_PHONE')), false);
    expect(createAttemptLifetime, lessThanOrEqualTo(const Duration(minutes: 5)));
  });
}
