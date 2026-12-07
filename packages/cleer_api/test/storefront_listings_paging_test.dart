import 'package:amplify_flutter/amplify_flutter.dart';
import 'package:cleer_api/src/services/api/amplify_v5_service_client.dart';
import 'package:flutter_test/flutter_test.dart';

class Fake extends AmplifyV5ServiceClient {
  Fake({this.firstToken}) : super(api: APICategory());
  final String? firstToken;
  final tokens = <String?>[];

  @override
  Future<Map<String, dynamic>?> storeWithListings(String field, String key, String value, APIAuthorizationType auth) async => {
    'id': 'shop',
    'handle': value,
    'listings': {
      'items': [{'id': 'old'}],
      'nextToken': firstToken,
    },
  };

  @override
  Future<Map<String, dynamic>> listingsPage(String storefrontId, APIAuthorizationType auth, String? nextToken) async {
    tokens.add(nextToken);
    expect(storefrontId, 'shop');
    return nextToken == null
        ? {'items': [{'id': 'newest'}, {'id': 'newer'}], 'nextToken': 'p2'}
        : {'items': [{'id': 'old'}], 'nextToken': null};
  }
}

List<String> ids(Map<String, dynamic>? store) => [for (final l in (store!['listings'] as Map)['items'] as List) (l as Map)['id'] as String];

void main() {
  test('a shop that fits in one answer needs no second read', () async {
    final fake = Fake();
    expect(ids(await fake.storefrontBy('storefrontByHandle', 'handle', 'ada')), ['old']);
    expect(fake.tokens, isEmpty);
  });

  test('a busy shop has every page of its live listings read', () async {
    final fake = Fake(firstToken: 'more');
    expect(ids(await fake.storefrontBy('storefrontByHandle', 'handle', 'ada')), ['newest', 'newer', 'old']);
    expect(fake.tokens, [null, 'p2']);
  });
}
