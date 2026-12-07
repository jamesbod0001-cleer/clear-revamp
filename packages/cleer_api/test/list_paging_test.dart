import 'package:amplify_flutter/amplify_flutter.dart';
import 'package:cleer_api/src/models/ModelProvider.dart' as m;
import 'package:cleer_api/src/repositories/api/milestone/amplify_milestone_repository_impl.dart';
import 'package:cleer_api/src/repositories/api/payout_destination/amplify_payout_destination_repository_impl.dart';
import 'package:cleer_api/src/services/api/amplify_milestone_service_client.dart';
import 'package:cleer_api/src/services/api/amplify_payout_destination_service_client.dart';
import 'package:flutter_test/flutter_test.dart';

m.User user(String id) => m.User(
  id: id,
  identityId: id,
  phoneNumber: '+2348000000000',
  firstName: 'Test',
  lastName: 'Customer',
  flutterwaveCustomerId: 'test',
);

PaginatedResult<T> page<T extends Model>(
  List<T> items,
  String? nextToken,
  ModelType<T> type,
) => PaginatedResult<T>(items, 1000, nextToken, null, type, null);

class FakeMilestones extends AmplifyMilestoneServiceClient {
  FakeMilestones() : super(amplifyAPI: APICategory());
  final tokens = <String?>[];

  @override
  Future<PaginatedResult<m.Milestone>> queryMilestonesByAgreement(
    String agreementId, {
    String? nextToken,
  }) async {
    tokens.add(nextToken);
    m.Milestone stage(String id, int order) => m.Milestone(
      id: id,
      name: id,
      amount: 1000,
      order: order,
      status: m.MilestoneStatus.PENDING,
      expectedReleaseDate: TemporalDate(DateTime.utc(2027, 1, 1)),
    );
    return switch (nextToken) {
      null => page([], 'p2', m.Milestone.classType),
      'p2' => page([stage('one', 1)], 'p3', m.Milestone.classType),
      _ => page([stage('two', 2)], null, m.Milestone.classType),
    };
  }
}

class FakeBanks extends AmplifyPayoutDestinationServiceClient {
  FakeBanks() : super(amplifyAPI: APICategory());
  final tokens = <String?>[];

  @override
  Future<PaginatedResult<m.PayoutDestination>> queryPayoutDestinationsByUser(
    String userId, {
    String? nextToken,
  }) async {
    tokens.add(nextToken);
    final bank = m.PayoutDestination(
      accountNumber: '0000000000',
      bankCode: 'TEST',
      currency: 'NGN',
      bankName: 'Test',
      accountName: 'Test Customer',
      user: user(userId),
    );
    return nextToken == null
        ? page([], 'p2', m.PayoutDestination.classType)
        : page([bank], null, m.PayoutDestination.classType);
  }
}

void main() {
  test('milestones on later pages of the scan are returned', () async {
    final fake = FakeMilestones();
    final repo = AmplifyMilestoneRepositoryImpl(
      amplifyMilestoneServiceClient: fake,
    );
    final result = await repo.getMilestonesByAgreement('a1');
    expect(result.getOrThrow().map((e) => e.id), ['one', 'two']);
    expect(fake.tokens, [null, 'p2', 'p3']);
  });

  test('a saved bank account on a later page of the scan is returned', () async {
    final fake = FakeBanks();
    final repo = AmplifyPayoutDestinationRepositoryImpl(
      amplifyPayoutDestinationServiceClient: fake,
    );
    final result = await repo.getPayoutDestinationsByUser('u1');
    expect(result.getOrThrow().single.accountNumber, '0000000000');
    expect(fake.tokens, [null, 'p2']);
  });
}
