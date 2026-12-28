import 'dart:convert';

import 'package:amplify_api/amplify_api.dart';
import 'package:amplify_flutter/amplify_flutter.dart';
import 'package:cleer_api/src/exceptions/backend_exception.dart';

/// Sends a change to the server's clientWrite gateway, which applies the money rules.
Future<Map<String, dynamic>> sendClientWriteForResult(APICategory api, String action, Map<String, dynamic> input) async {
  final request = GraphQLRequest<String>(
    document: r'mutation W($action: String!, $input: AWSJSON!) { clientWrite(action: $action, input: $input) }',
    variables: {'action': action, 'input': jsonEncode(input)},
    authorizationMode: APIAuthorizationType.userPools,
  );
  final response = await api.mutate(request: request).response;
  if (response.hasErrors || response.data == null) {
    throw BackendException.fromServer(response.errors.firstOrNull?.message ?? 'Write failed');
  }
  dynamic result = (jsonDecode(response.data!) as Map<String, dynamic>)['clientWrite'];
  while (result is String) {
    result = jsonDecode(result);
  }
  return Map<String, dynamic>.from(result as Map);
}

/// Returns the id of the row that changed.
Future<String> sendClientWrite(APICategory api, String action, Map<String, dynamic> input) async =>
    (await sendClientWriteForResult(api, action, input))['id'] as String;

/// The selfie proof of an account's own ID (amplify/functions/shared/takeover-lock.ts): with the purpose UNLOCK it
/// lifts an account lock (proveByFace); with BANK_CHANGE it lets one payout bank change through from a phone the
/// server can't identify (proveForBankChange). The person gives the NIN or BVN the account is verified with and a
/// selfie already uploaded at [selfieKey]. Answers with status (VERIFIED or FAILED), reason and attemptsLeft, and
/// locked when the last try of the day locked the account. Nothing about the account's identity record is changed.
Future<Map<String, dynamic>> sendIdentityProof(APICategory api, {required String number, required String selfieKey, required String idType, String purpose = 'UNLOCK'}) async {
  final request = GraphQLRequest<String>(
    document: r'mutation P($nin: String!, $selfieKey: String!, $idType: String, $purpose: String) { verifyIdentity(nin: $nin, selfieKey: $selfieKey, idType: $idType, purpose: $purpose) { status reason attemptsLeft } }',
    variables: {'nin': number, 'selfieKey': selfieKey, 'idType': idType, 'purpose': purpose},
    authorizationMode: APIAuthorizationType.userPools,
  );
  final response = await api.mutate(request: request).response;
  if (response.hasErrors || response.data == null) {
    throw BackendException.fromServer(response.errors.firstOrNull?.message ?? 'Check failed');
  }
  return Map<String, dynamic>.from((jsonDecode(response.data!) as Map<String, dynamic>)['verifyIdentity'] as Map);
}
