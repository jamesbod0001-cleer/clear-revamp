import 'package:amplify_flutter/amplify_flutter.dart';
import 'package:cleer_api/src/exceptions/backend_exception.dart';

final _ruleCode = RegExp(r'^[A-Z][A-Z0-9]*(?:_[A-Za-z0-9]+)+$');

mixin ApiErrorChecker {
  T? validateResponse<T>(GraphQLResponse<T> response) {
    if (response.hasErrors && response.data == null) {
      // A server rule refuses with its code as the whole message (LOCKED_FIELD_firstName, UPDATE_REQUIRED).
      // Keep it as the code so the app can say why; anything else stays an uncoded backend error.
      final reason = response.errors.first.message.trim();
      throw BackendException(
        response.errors.toString(),
        code: _ruleCode.hasMatch(reason) ? reason : null,
      );
    }
    return response.data;
  }

  // Use this when you want to FORCE a non-null result
  T validateRequiredResponse<T>(
    GraphQLResponse<T> response, {
    String? errorMessage,
  }) {
    final data = validateResponse(response);
    if (data == null) {
      throw BackendException(
        errorMessage ?? 'Required data was not found',
        code: 'NotFound',
      );
    }
    return data;
  }
}
