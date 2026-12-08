import 'dart:async';
import 'dart:convert';
import 'package:flutter/foundation.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';

import 'package:cleer/domain/services/sign_in_memory.dart';
import 'package:cleer/ui/auth/login/utils/login_identifier.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:amplify_flutter/amplify_flutter.dart';
import 'package:cleer/domain/use_cases/auth/auth_use_case.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer/ui/auth/forgot_password/state/forgot_password_state.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'forgot_password_view_model.g.dart';

@riverpod
class ForgotPasswordViewModel extends _$ForgotPasswordViewModel {
  final _log = AmplifyLogger(tr.forgotpasswordviewmodel);

  static const _storage = FlutterSecureStorage();
  static const _resumeKey = 'password_recovery_draft';
  static const _storageTimeout = Duration(seconds: 1);
  static const _requestTimeout = Duration(seconds: 20);

  ForgotPasswordState? _lastForm;
  ForgotPasswordState get formState =>
      state.value ??
      _lastForm ??
      ForgotPasswordState(
        forgotPasswordFormData: ForgotPasswordFormData.empty(),
      );

  @override
  Future<ForgotPasswordState> build() async {
    final empty = ForgotPasswordState(
      forgotPasswordFormData: ForgotPasswordFormData.empty(),
    );
    if (kIsWeb) return empty;
    try {
      final raw = await _storage.read(key: _resumeKey).timeout(_storageTimeout);
      if (raw == null) {
        // Someone who signs in with an email on this phone (many people abroad) starts on the email field.
        final email = await ref.read(signInMemoryProvider).usesEmail().timeout(_storageTimeout);
        return email ? empty.copyWith(isEmailMode: true) : empty;
      }
      final draft = jsonDecode(raw) as Map<String, dynamic>;
      final expiry = DateTime.tryParse(draft['expires'] as String);
      final identifier = normalizeLoginIdentifier(
        draft['identifier'] as String,
      );
      if (expiry == null ||
          !expiry.isAfter(DateTime.now()) ||
          identifier == null) {
        unawaited(clearResumeDraft());
        return empty;
      }
      final emailMode = identifier.contains('@');
      return ForgotPasswordState(
        isEmailMode: emailMode,
        forgotPasswordStep: ForgotPasswordStep.resetPassword,
        forgotPasswordFormData: ForgotPasswordFormData(
          email: emailMode ? identifier : '',
          phoneNumber: emailMode ? '' : identifier,
        ),
      );
    } catch (_) {
      return empty;
    }
  }

  Future<void> _saveResumeDraft(String identifier) async {
    if (kIsWeb) return;
    try {
      await _storage
          .write(
            key: _resumeKey,
            value: jsonEncode({
              'identifier': identifier,
              'expires': DateTime.now()
                  .add(const Duration(hours: 1))
                  .toIso8601String(),
            }),
          )
          .timeout(_storageTimeout);
    } catch (_) {}
  }

  Future<void> clearResumeDraft() async {
    if (kIsWeb) return;
    try {
      await _storage.delete(key: _resumeKey).timeout(_storageTimeout);
    } catch (_) {}
  }

  Future<void> requestCode() async {
    _log.info('Attempting to request code');
    final formData = formState.forgotPasswordFormData;
    final isEmailMode = formState.isEmailMode;
    final previous = formState;
    final identifier = normalizeLoginIdentifier(
      isEmailMode ? formData.email : formData.phoneNumber,
    );
    if (identifier == null || state.isLoading) return;

    _lastForm = previous;
    state = const AsyncValue.loading();
    final next = await AsyncValue.guard<ForgotPasswordState>(() async {
      final auth = ref.read(authUseCaseProvider.notifier);
      await _saveResumeDraft(identifier);
      final result = await auth
          .resetPassword(identifier)
          .timeout(_requestTimeout);
      return result.fold(
        (result) async {
          return previous.copyWith(
            resetPasswordDomainResult: result,
            forgotPasswordStep: ForgotPasswordStep.resetPassword,
          );
        },
        (failure) async {
          await clearResumeDraft();
          throw failure;
        },
      );
    });
    if (ref.mounted) state = next;
  }

  Future<void> resetPassword() async {
    _log.info('Attempting to reset password');
    final formData = formState.forgotPasswordFormData;
    final isEmailMode = formState.isEmailMode;

    final previous = formState;
    final identifier = normalizeLoginIdentifier(
      isEmailMode ? formData.email : formData.phoneNumber,
    );
    if (identifier == null || state.isLoading) return;

    _lastForm = previous;
    state = const AsyncValue.loading();
    final next = await AsyncValue.guard<ForgotPasswordState>(() async {
      final result = await ref
          .read(authUseCaseProvider.notifier)
          .confirmResetPassword(
            ConfirmResetPasswordParams(
              identifier: identifier,
              newPassword: formData.newPassword,
              confirmationCode: formData.code,
            ),
          )
          .timeout(_requestTimeout);
      return result.fold(
        (result) {
          unawaited(clearResumeDraft());
          return previous.copyWith(resetPasswordDomainResult: result);
        },
        (failure) {
          throw failure;
        },
      );
    });
    if (ref.mounted) state = next;
  }

  void enterExistingCode() {
    if (state.isLoading) return;
    state = AsyncData(
      formState.copyWith(forgotPasswordStep: ForgotPasswordStep.resetPassword),
    );
  }

  void toggleIsEmailMode() {
    if (state.isLoading) return;
    final currentState = formState;
    state = AsyncData(
      currentState.copyWith(
        isEmailMode: !currentState.isEmailMode,
        forgotPasswordFormData: currentState.forgotPasswordFormData.copyWith(
          phoneNumber: '',
          email: '',
        ),
      ),
    );
  }

  void moveStepBack() {
    if (state.isLoading) return;
    final forgotPasswordState = formState;

    final currentStep = forgotPasswordState.forgotPasswordStep;

    if (currentStep != ForgotPasswordStep.requestCode) {
      unawaited(clearResumeDraft());
      final previousStep = ForgotPasswordStep.values[currentStep.index - 1];
      state = AsyncValue.data(
        forgotPasswordState.copyWith(
          forgotPasswordStep: previousStep,
          resetPasswordDomainResult: null,
          forgotPasswordFormData: formState.forgotPasswordFormData.copyWith(
            code: '',
            newPassword: '',
          ),
        ),
      );
    }
  }

  void onFormChanged(ForgotPasswordFormData formData) {
    if (!state.isLoading) {
      _log.debug('Forgot password form changed');
      state = AsyncValue.data(
        formState.copyWith(forgotPasswordFormData: formData),
      );
    }
  }
}
