import 'package:cleer/domain/providers/guest/sample_data.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/domain/use_cases/agreement/agreement_use_case.dart';
import 'package:cleer/ui/agreements/create_agreement/state/create_agreement_state.dart';
import 'package:cleer_api/cleer_api.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:result_dart/result_dart.dart';

final buyer = SampleData.guestUser.copyWith(id: 'buyer');

class _User extends UserProfile {
  @override
  Future<User?> build() async => buyer;
}

class _Agreements implements AgreementRepository {
  bool fail = false;
  int calls = 0;
  Map<String, dynamic>? options;
  List<({String name, double amount, DateTime releaseDate})>? milestones;
  @override
  Future<ResultDart<Agreement, DataFailure>> createAndPublishAgreement(Agreement a,
      {required Map<String, dynamic> options, List<({String name, double amount, DateTime releaseDate})> milestones = const []}) async {
    calls++;
    this.options = options;
    this.milestones = milestones;
    if (fail) return const Failure(DataFailure.unknown(message: 'MILESTONES_MUST_EQUAL_AMOUNT'));
    return Success(a.copyWith(id: 'ag1', status: AgreementStatus.awaitingRecipient));
  }

  @override
  dynamic noSuchMethod(Invocation i) => super.noSuchMethod(i);
}

class _Unused implements FlutterwaveRepository, PayoutDestinationRepository, MilestoneRepository, GrowthRepository {
  @override
  dynamic noSuchMethod(Invocation i) => throw StateError('No separate calls expected: ${i.memberName}');
}

void main() {
  late _Agreements agreements;
  Future<ResultDart<Agreement, DataFailure>> create() async {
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
    return c.read(agreementUseCaseProvider.notifier).initiateAgreement(CreateAgreementFormData(
      initiatorRole: InitiatorRole.sender,
      amount: '9000',
      category: AgreementCategory.servicesWork,
      disbursementType: DisbursementType.milestones,
      description: 'Website',
      feeBearer: 'SPLIT',
      invitedPhone: '0803 000 0000',
      milestones: [
        MilestoneDraft(id: 'm1', name: 'Design', amount: 4000, releaseDate: DateTime(2030)),
        MilestoneDraft(id: 'm2', name: 'Build', amount: 5000, releaseDate: DateTime(2030, 2)),
      ],
    ));
  }

  setUp(() => agreements = _Agreements());

  test('an agreement, its options and milestones are sent in one server call', () async {
    final result = await create();
    expect(result.getOrThrow().status, AgreementStatus.awaitingRecipient);
    expect(agreements.calls, 1);
    expect(agreements.options, {'isPerishable': false, 'feeBearer': 'SPLIT', 'invitedPhone': '+2348030000000'});
    expect(agreements.milestones!.map((m) => (m.name, m.amount)), [('Design', 4000.0), ('Build', 5000.0)]);
  });

  test('a refused create is reported instead of showing "Agreement created"', () async {
    agreements.fail = true;
    expect((await create()).isError(), true);
  });
}
