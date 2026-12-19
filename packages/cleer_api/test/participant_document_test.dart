// A person's deals are read from the two indexes that hold them (as seller, as buyer), not by reading every deal on
// Cleer and keeping theirs. The query is made by rewriting the existing list query, so it asks for the same fields.
import 'package:amplify_api/amplify_api.dart';
import 'package:amplify_flutter/amplify_flutter.dart';
import 'package:cleer_api/src/models/ModelProvider.dart';
import 'package:cleer_api/src/services/api/amplify_agreement_service_client.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  // Building a real query reads the list of models from the API plugin, so the test adds it (nothing is connected).
  setUpAll(() async {
    TestWidgetsFlutterBinding.ensureInitialized();
    try {
      await Amplify.addPlugin(AmplifyAPI(options: APIPluginOptions(modelProvider: ModelProvider.instance)));
    } on AmplifyAlreadyConfiguredException {
      // Another test in this run already set it up.
    }
  });

  const list = r'query listAgreements($filter: ModelAgreementFilterInput, $limit: Int, $nextToken: String) { listAgreements(filter: $filter, limit: $limit, nextToken: $nextToken) { items { id status } nextToken } }';

  test('the list query becomes an index query for the seller side and the buyer side', () {
    expect(participantDocument(list, asSeller: true),
        r'query listAgreements($who: ID!, $filter: ModelAgreementFilterInput, $limit: Int, $nextToken: String) { agreementsBySellerAndDate(recipientId: $who, sortDirection: DESC, filter: $filter, limit: $limit, nextToken: $nextToken) { items { id status } nextToken } }');
    expect(participantDocument(list, asSeller: false), contains(r'agreementsByBuyerAndDate(senderId: $who, sortDirection: DESC, filter: $filter, limit: $limit, nextToken: $nextToken)'));
    expect(participantDocument(list, asSeller: false), contains('items { id status } nextToken'), reason: 'the same fields are asked for');
  });

  test('the query the app really builds for open deals can be rewritten, keeping its fields', () {
    final real = ModelQueries.list(Agreement.classType, where: Agreement.STATUS.eq(AgreementStatus.FUNDED)).document;
    final mine = participantDocument(real, asSeller: false);
    expect(mine, isNotNull, reason: 'if this fails the app silently falls back to reading every deal');
    expect(mine, contains('agreementsByBuyerAndDate(senderId: \$who'));
    expect(mine!.contains('listAgreements(filter'), isFalse);
    String fields(String doc) => doc.substring(doc.indexOf('items {'));
    expect(fields(mine), fields(real));
  });

  test('a query in another shape is left alone, so the old way is used', () {
    expect(participantDocument('query Q { getAgreement(id: "1") { id } }', asSeller: true), isNull);
  });
}
