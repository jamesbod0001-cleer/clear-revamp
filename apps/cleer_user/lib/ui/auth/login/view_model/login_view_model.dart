import 'package:cleer/ui/auth/login/utils/login_identifier.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:amplify_flutter/amplify_flutter.dart';
import 'package:cleer/domain/use_cases/auth/auth_use_case.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer/ui/auth/login/state/login_state.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'login_view_model.g.dart';

@riverpod
class LoginViewModel extends _$LoginViewModel {
  final _log = AmplifyLogger(tr.loginviewmodel);

  LoginState? _lastForm;
  LoginState get formState =>
      state.value ??
      _lastForm ??
      LoginState(loginFormData: LoginFormData.empty());

  @override
  FutureOr<LoginState> build() {
    return LoginState(loginFormData: LoginFormData.empty());
  }

  Future<void> login() async {
    if (state.isLoading || !formState.isFormValid) return;
    _log.info('Attempting to login');
    final formData = formState.loginFormData;
    final isEmailMode = formState.isEmailMode;

    final previous = formState;
    final identifier = normalizeLoginIdentifier(
      isEmailMode ? formData.email : formData.phoneNumber,
    );
    if (identifier == null) return;
    _lastForm = previous;
    state = const AsyncValue.loading();
    state = await AsyncValue.guard<LoginState>(() async {
      final result = await ref
          .read(authUseCaseProvider.notifier)
          .signIn(
            SignInParams(identifier: identifier, password: formData.password),
          );
      return result.fold(
        (result) {
          _log.info('Successfully logged in');
          return previous.copyWith(signInDomainResult: result);
        },
        (failure) {
          _log.error('Error logging in', failure);
          throw failure;
        },
      );
    });
  }

  void onFormChanged(LoginFormData formData) {
    if (!state.isLoading) {
      _log.debug('Login form changed');
      state = AsyncValue.data(formState.copyWith(loginFormData: formData));
    }
  }

  void toggleLoginMode() {
    final currentState = formState;
    state = AsyncData(
      currentState.copyWith(
        isEmailMode: !currentState.isEmailMode,
        loginFormData: currentState.loginFormData.copyWith(
          phoneNumber: '',
          email: '',
        ),
      ),
    );
  }

  void resetResult() {
    state = AsyncValue.data(formState.copyWith(signInDomainResult: null));
  }
}

extension LoginFormDataExtension on LoginState {
  bool get isFormValid =>
      normalizeLoginIdentifier(
            isEmailMode ? loginFormData.email : loginFormData.phoneNumber,
          ) !=
          null &&
      loginFormData.password.isNotEmpty;
}
