import 'dart:convert';
import 'package:cleer_api/src/exceptions/backend_exception.dart';
import 'package:amplify_api/amplify_api.dart';
import 'package:amplify_flutter/amplify_flutter.dart';
import 'package:cleer_api/src/models/User.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:cleer_api/src/services/amplify_providers.dart';
import 'package:cleer_api/src/services/api/mixins/api_error_checker.dart';

part 'amplify_user_service_client.g.dart';

@Riverpod(keepAlive: true)
AmplifyUserServiceClient amplifyUserServiceClient(Ref ref) =>
    AmplifyUserServiceClient(amplifyAPI: ref.watch(amplifyAPIProvider));

class AmplifyUserServiceClient with ApiErrorChecker {
  final APICategory _amplifyAPI;

  AmplifyUserServiceClient({required APICategory amplifyAPI})
    : _amplifyAPI = amplifyAPI;

  Future<User> queryUser(String id) async {
    final request = ModelQueries.get(
      User.classType,
      UserModelIdentifier(id: id),
    );
    final response = await _amplifyAPI.query(request: request).response;
    return validateRequiredResponse(response);
  }

  Future<User> createUser(User user) async {
    final request = GraphQLRequest<String>(
      document:
          r'mutation SyncProfile($input: AWSJSON!) { clientWrite(action: "syncProfile", input: $input) }',
      variables: {
        'input': jsonEncode({'identityId': user.identityId}),
      },
      authorizationMode: APIAuthorizationType.userPools,
    );
    final response = await _amplifyAPI.mutate(request: request).response;
    // The phone or email is already on another account: say so, in the server's own sentence.
    final inUse = response.errors
        .map((e) => e.message)
        .where((m) => m.startsWith('CONTACT_IN_USE|'));
    if (inUse.isNotEmpty) throw BackendException(inUse.first.split('|').last);
    // Any other refusal the server wrote for the customer ("CODE|Sentence") is shown as written: "please retry"
    // hides a reason retrying cannot fix.
    final coded = response.errors.map((e) => e.message).where((m) => RegExp(r'^[A-Z][A-Z0-9_]*\|').hasMatch(m));
    if (coded.isNotEmpty) throw BackendException.fromServer(coded.first);
    if (response.errors.isNotEmpty || response.data == null)
      throw BackendException(
        'Unable to initialize your account. Please retry.',
      );
    dynamic value =
        (jsonDecode(response.data!) as Map<String, dynamic>)['clientWrite'];
    while (value is String) {
      value = jsonDecode(value);
    }
    return User.fromJson(Map<String, dynamic>.from(value as Map));
  }

  Future<User> updateUser(User user) async {
    final request = ModelMutations.update(
      user,
      authorizationMode: APIAuthorizationType.userPools,
    );
    final response = await _amplifyAPI.mutate(request: request).response;
    return validateRequiredResponse(response);
  }

  Stream<GraphQLResponse<User>> observeUserUpdates(String id) {
    final subscriptionRequest = ModelSubscriptions.onUpdate(
      User.classType,
      authorizationMode: APIAuthorizationType.userPools,
    );
    return _amplifyAPI.subscribe(subscriptionRequest);
  }
}
