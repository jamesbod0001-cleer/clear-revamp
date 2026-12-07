import 'package:amplify_flutter/amplify_flutter.dart';
import 'package:cleer_api/src/models/ModelProvider.dart' as m;
import 'package:cleer_api/src/repositories/api/agreement/amplify_agreement_repository_impl.dart';
import 'package:cleer_api/src/services/api/amplify_agreement_service_client.dart';
import 'package:flutter_test/flutter_test.dart';

m.Agreement closed(String id) => m.Agreement(
  id: id,
  shortCode: id,
  amount: 5000,
  currency: 'NGN',
  category: 'physical_goods',
  description: 'Test',
  disbursementType: m.AgreementDisbursementType.ONE_TIME,
  initiatorRole: m.AgreementInitiatorRole.SENDER,
  status: m.AgreementStatus.RELEASED,
);

GraphQLRequest<PaginatedResult<m.Agreement>> next(String token) =>
    GraphQLRequest<PaginatedResult<m.Agreement>>(
      document: 'query Q { x }',
      variables: {'nextToken': token},
    );

class Fake extends AmplifyAgreementServiceClient {
  Fake() : super(amplifyAPI: APICategory());
  final tokens = <Object?>[];

  @override
  Future<Map<String, dynamic>> agreementContext(List<String> ids) async => {};

  @override
  Future<PaginatedResult<m.Agreement>> queryUserAgreementsByStatus({
    required m.AgreementStatus status,
    bool closed = false,
    int limit = 20,
    GraphQLRequest<PaginatedResult<m.Agreement>>? nextRequest,
  }) async {
    final token = nextRequest?.variables['nextToken'];
    tokens.add(token);
    PaginatedResult<m.Agreement> page(List<m.Agreement> items, String? after) =>
        PaginatedResult(
          items,
          limit,
          after,
          null,
          m.Agreement.classType,
          after == null ? null : next(after),
        );
    return switch (token) {
      null => page([], 'p2'),
      'p2' => page([_row('one')], 'p3'),
      _ => page([_row('two')], null),
    };
  }

  m.Agreement _row(String id) => closed(id);
}

void main() {
  test('completed agreements beyond an empty first page are loaded', () async {
    final fake = Fake();
    final repo = AmplifyAgreementRepositoryImpl(
      amplifyAgreementServiceClient: fake,
    );
    final list = (await repo.getUserCompletedAgreements()).getOrThrow();
    expect(list.items.map((a) => a.id), ['one', 'two']);
    expect(list.hasNextPage, isFalse);
    expect(fake.tokens, [null, 'p2', 'p3']);
  });
}
