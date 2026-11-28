import 'package:amplify_flutter/amplify_flutter.dart';
import 'package:cleer_api/src/services/api/amplify_user_service_client.dart';
import 'package:cleer_api/src/repositories/api/user/amplify_user_repository_impl.dart';
import 'package:cleer_api/src/mappers/user_mappers.dart';
import 'package:cleer_api/src/models/User.dart' as api;
import 'package:cleer_core/cleer_core.dart';
import 'package:flutter_test/flutter_test.dart';

const customer = User(id: 'customer', identityId: 'identity', phoneNumber: '+14695550123', firstName: 'Test', lastName: 'Customer', email: 'test@example.com', isEmailVerified: false, flutterwaveCustomerId: '');
class _Client extends AmplifyUserServiceClient {
  _Client() : super(amplifyAPI: Amplify.API);
  int syncs = 0;
  @override Future<api.User> createUser(api.User user) async {
    syncs++;
    return customer.copyWith(isEmailVerified: true).toAmplify();
  }
  @override Future<api.User> queryUser(String id) => throw StateError('A cached query cannot refresh Cognito verification');
  @override Future<api.User> updateUser(api.User user) => throw StateError('Clients cannot promote email verification');
}
void main() {
  test('existing profile requests authoritative contact sync instead of writing its verification flags', () async {
    final client = _Client();
    final repo = AmplifyUserRepositoryImpl(amplifyUserServiceClient: client);
    final result = await repo.getOrCreateUserProfile(customer);
    expect(result.getOrThrow().isEmailVerified, true);
    expect(client.syncs, 1);
  });
}
