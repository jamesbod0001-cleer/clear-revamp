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
  final onSiteJob = CreateAgreementFormData(
    initiatorRole: InitiatorRole.sender,
    amount: '9000',
    category: AgreementCategory.servicesWork,
    disbursementType: DisbursementType.milestones,
    description: 'Website',
    feeBearer: 'SPLIT',
    invitedPhone: '0803 000 0000',
    serviceLocation: ServiceLocation.onSiteInNigeria,
    // Typed with the leading 0 people write; the server gets the +234 form.
    trustedPerson: const TrustedPersonDraft(name: 'Folasade Bakare', phone: '08030000001', relationship: 'PARENT'),
    milestones: [
      MilestoneDraft(id: 'm1', name: 'Design', amount: 4000, releaseDate: DateTime(2030)),
      MilestoneDraft(id: 'm2', name: 'Build', amount: 5000, releaseDate: DateTime(2030, 2)),
    ],
  );

  Future<ResultDart<Agreement, DataFailure>> create([CreateAgreementFormData? form]) async {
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
    return c.read(agreementUseCaseProvider.notifier).initiateAgreement(form ?? onSiteJob);
  }

  setUp(() => agreements = _Agreements());

  test('an agreement, its options and milestones are sent in one server call', () async {
    final result = await create();
    expect(result.getOrThrow().status, AgreementStatus.awaitingRecipient);
    expect(agreements.calls, 1);
    expect(agreements.options, {
      'isPerishable': false,
      'feeBearer': 'SPLIT',
      'invitedPhone': '+2348030000000',
      'serviceLocation': 'onSiteInNigeria',
      'trustedPerson': {
        'name': 'Folasade Bakare',
        'phone': '+2348030000001',
        'relationship': 'PARENT',
      },
    });
    expect(agreements.milestones!.map((m) => (m.name, m.amount)), [('Design', 4000.0), ('Build', 5000.0)]);
  });

  test('only the chosen category\'s destination is sent, and a receiver without a number is not', () async {
    await create(onSiteJob.copyWith(
      category: AgreementCategory.physicalGoods,
      disbursementType: DisbursementType.oneTime,
      releaseDate: DateTime(2030),
      goodsDestination: GoodsDestination.deliveredInNigeria,
      // Left over from before the buyer switched category and destination.
      serviceLocation: ServiceLocation.remotely,
      trustedPerson: const TrustedPersonDraft(name: 'Ada', phone: ''),
    ));
    expect(agreements.options, {
      'isPerishable': false,
      'feeBearer': 'SPLIT',
      'invitedPhone': '+2348030000000',
      'goodsDestination': 'deliveredInNigeria',
    });
  });

  test('a staged deal with no stages entered cannot move on to review', () {
    final staged = CreateAgreementFormData(initiatorRole: InitiatorRole.sender, disbursementType: DisbursementType.milestones, releaseDate: DateTime(2030));
    expect(releasePlanComplete(staged), false);
    expect(releasePlanComplete(staged.copyWith(milestones: [MilestoneDraft(id: 'm1', name: 'Roof', amount: 5000, releaseDate: DateTime(2030))])), true);
    final oneTime = CreateAgreementFormData(initiatorRole: InitiatorRole.sender, disbursementType: DisbursementType.oneTime);
    expect(releasePlanComplete(oneTime), false);
    expect(releasePlanComplete(oneTime.copyWith(releaseDate: DateTime(2030))), true);
    // Only the staged deal sends Continue to the stage editor; a one-time deal waits for its date field.
    expect(stagesStillNeeded(staged), true);
    expect(stagesStillNeeded(staged.copyWith(milestones: [MilestoneDraft(id: 'm1', name: 'Roof', amount: 5000, releaseDate: DateTime(2030))])), false);
    expect(stagesStillNeeded(oneTime), false);
  });

  test('typed Nigerian numbers lose a leading 0 or 234 and nothing else', () {
    expect(nigerianLocalDigits('0802 345 6789'), '8023456789');
    expect(nigerianLocalDigits('2348023456789'), '8023456789');
    expect(nigerianLocalDigits('+234 802 345 6789'), '8023456789');
    expect(nigerianLocalDigits('8023456789'), '8023456789');
    expect(nigerianLocalDigits('80234'), '80234');
  });

  test('a refused create is reported instead of showing "Agreement created"', () async {
    agreements.fail = true;
    expect((await create()).isError(), true);
  });
}
