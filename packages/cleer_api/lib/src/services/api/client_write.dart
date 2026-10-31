import 'dart:convert';

import 'package:amplify_api/amplify_api.dart';
import 'package:amplify_flutter/amplify_flutter.dart';

/// Sends a change to the server's clientWrite gateway, which applies the money rules. Returns the row id.
Future<String> sendClientWrite(APICategory api, String action, Map<String, dynamic> input) async {
  final request = GraphQLRequest<String>(
    document: r'mutation W($action: String!, $input: AWSJSON!) { clientWrite(action: $action, input: $input) }',
    variables: {'action': action, 'input': jsonEncode(input)},
    authorizationMode: APIAuthorizationType.userPools,
  );
  final response = await api.mutate(request: request).response;
  if (response.hasErrors || response.data == null) {
    throw ApiOperationException(response.errors.firstOrNull?.message ?? 'Write failed');
  }
  final outer = jsonDecode(response.data!) as Map<String, dynamic>;
  var result = outer['clientWrite'];
  while (result is String) {
    result = jsonDecode(result);
  }
  return (result as Map)['id'] as String;
}
