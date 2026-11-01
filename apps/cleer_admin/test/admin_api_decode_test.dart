import 'dart:convert';
import 'package:amplify_flutter/amplify_flutter.dart';
import 'package:cleer_admin/data/admin_api.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  final session = {'id': 'staff', 'name': 'Testing Staff', 'email': 'staff@example.com', 'role': 'SUPER_ADMIN', 'permissions': ['access.request']};
  for (final layers in [0, 1, 2]) {
    test('admin API decodes staff response with $layers AWSJSON string layers', () async {
      dynamic value = session;
      for (var i = 0; i < layers; i++) { value = jsonEncode(value); }
      final api = AdminApi(queryRequest: (request) async => GraphQLResponse<String>(data: jsonEncode({'adminQuery': value}), errors: const []));
      final result = await api.query('me');
      expect(Map<String, dynamic>.from(result), session);
    });
  }
  test('encoded list views retain their list shape', () async {
    final api = AdminApi(queryRequest: (_) async => GraphQLResponse<String>(data: jsonEncode({'adminQuery': jsonEncode(jsonEncode([{'id': 'dispute'}]))}), errors: const []));
    expect(await api.query('disputes'), [{'id': 'dispute'}]);
  });
  test('nested action data is decoded without discarding the result', () async {
    final api = AdminApi(mutateRequest: (_) async => GraphQLResponse<String>(data: jsonEncode({'adminAction': {'ok': true, 'message': 'Confirmed', 'data': jsonEncode(jsonEncode({'expiresAt': '2026-11-01T23:00:00Z'}))}}), errors: const []));
    final result = await api.action('session.elevate', {});
    expect(result.ok, isTrue);
    expect(result.data['expiresAt'], '2026-11-01T23:00:00Z');
  });
  test('malformed or excessively nested responses fail with a readable error', () {
    expect(() => AdminApi.decodeValue('{invalid'), throwsA(isA<AdminError>()));
    dynamic value = session;
    for (var i = 0; i < 6; i++) { value = jsonEncode(value); }
    expect(() => AdminApi.decodeValue(value), throwsA(isA<AdminError>()));
  });
  test('GraphQL errors are preserved instead of parsed as staff records', () async {
    final api = AdminApi(queryRequest: (_) async => const GraphQLResponse<String>(errors: [GraphQLResponseError(message: 'FORBIDDEN|Staff access denied')]));
    await expectLater(api.query('me'), throwsA(isA<AdminError>().having((e) => e.code, 'code', 'FORBIDDEN')));
  });
}
