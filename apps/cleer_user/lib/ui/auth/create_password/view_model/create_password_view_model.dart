import 'package:cleer/ui/core/localization/tr.dart';
import 'package:amplify_flutter/amplify_flutter.dart';
import 'package:cleer/domain/use_cases/auth/auth_use_case.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'create_password_view_model.g.dart';

@riverpod
class CreatePasswordViewModel extends _$CreatePasswordViewModel {
  final _log = AmplifyLogger(tr.createpasswordviewmodel);

  @override
  FutureOr<void> build() {}

  Future<void> createPassword({
    required String phoneNumber,
    required String password,
    String? firstName, String? lastName,
  }) async {
    _log.info('Attempting to create password');
    state = const AsyncValue.loading();
    state = await AsyncValue.guard(() async {
      final result = await ref
          .read(authUseCaseProvider.notifier)
          .confirmSignUpAndSetPassword(
            phoneNumber: phoneNumber,
            password: password,
            firstName: firstName, lastName: lastName,
          );
      return await result.fold(
        (onSuccess) {
          _log.info('Password created successfully');
        },
        (onFailure) {
          _log.error(
            'Error creating password',
            onFailure,
          );
          throw onFailure;
        },
      );
    });
  }
}
