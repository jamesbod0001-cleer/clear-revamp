import 'package:cleer/ui/core/localization/tr.dart';
import 'package:amplify_flutter/amplify_flutter.dart';
import 'package:cleer/domain/use_cases/auth/auth_use_case.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer/ui/auth/create_account/state/create_account_state.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'create_account_view_model.g.dart';

@riverpod
class CreateAccountViewModel extends _$CreateAccountViewModel {
  final _log = AmplifyLogger(tr.createaccountviewmodel);

  @override
  FutureOr<CreateAccountState> build() {
    return CreateAccountState(
      createAccountFormData: CreateAccountFormData.empty(),
    );
  }

  Future<void> signUp() async {
    _log.info('Attempting to create account');
    final formData = state.value!.createAccountFormData;
    final previous = state.value!;

    final cleanDigits = formData.phoneNumber.replaceAll(' ', '');
    final fullE164Number = '+234$cleanDigits';
    state = const AsyncValue.loading();
    state = await AsyncValue.guard(() async {
      final result = await ref
          .read(authUseCaseProvider.notifier)
          .signUp(
            SignUpParams(
              firstName: 'Pending', // Cognito requires names; authoritative names come from ID verification.
              lastName: 'Verification',
              phoneNumber: fullE164Number,
              email: formData.email,
            ),
          );
      return result.fold(
        (result) {
          _log.info('Successfully created account');
          return previous.copyWith(signUpDomainResult: result);
        },
        (failure) {
          _log.error('Error creating account', failure);
          throw failure;
        },
      );
    });
  }

  void onFormChanged(CreateAccountFormData formData) {
    if (state.hasValue) {
      _log.debug('Create account form changed: $formData');
      state = AsyncValue.data(
        state.value!.copyWith(createAccountFormData: formData),
      );
    }
  }

  void resetResult() {
    state = AsyncValue.data(state.value!.copyWith(signUpDomainResult: null));
  }
}

extension CreateAccountFormDataExtension on CreateAccountFormData {
  bool get isValid =>
      email.isValidEmailOptional &&
      phoneNumber.isValidPhone;
}
