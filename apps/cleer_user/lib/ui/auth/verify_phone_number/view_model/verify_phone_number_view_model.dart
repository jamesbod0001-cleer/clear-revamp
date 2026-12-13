import 'package:cleer/ui/core/localization/tr.dart';
import 'package:amplify_flutter/amplify_flutter.dart';
import 'package:cleer/domain/use_cases/auth/auth_use_case.dart';
import 'package:cleer_core/models/sign_up_result/sign_up_result.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'verify_phone_number_view_model.g.dart';

@riverpod
class VerifyPhoneNumberViewModel extends _$VerifyPhoneNumberViewModel {
  bool _resending = false;
  final _log = AmplifyLogger(tr.verifyphonenumberviewmodel);

  @override
  FutureOr<SignUpDomainResult?> build() {
    return null;
  }

  Future<void> verifyPhoneNumber(
    String phoneNumber,
    String code, {
    String? emailHandle,
  }) async {
    if (state.isLoading || _resending) return;
    code = code.trim();
    if (!RegExp(r'^\d{6}$').hasMatch(code)) return;
    _log.info('Attempting to verify contact code');
    final keepAlive = ref.keepAlive();
    state = const AsyncValue.loading();
    try {
      final next = await AsyncValue.guard<SignUpDomainResult?>(() async {
        final auth = ref.read(authUseCaseProvider.notifier);
        final result = emailHandle == null
            ? await auth.confirmSignUp(
                ConfirmSignUpParams(
                  identifier: phoneNumber,
                  confirmationCode: code,
                ),
              )
            : await auth.confirmEmailSignupChallenge(
                phoneNumber,
                code,
                emailHandle,
              );
        return result.fold(
          (result) {
            _log.info('Contact code verified');
            return result;
          },
          (failure) {
            _log.error('Error verifying contact code', failure);
            throw failure;
          },
        );
      });
      if (ref.mounted) state = next;
    } finally {
      keepAlive.close();
    }
  }

  /// The number is already another account's sign-in and its new holder chose to start fresh on it.
  Future<void> startFresh(String phoneNumber, String code) async {
    if (state.isLoading || _resending) return;
    code = code.trim();
    if (!RegExp(r'^\d{6}$').hasMatch(code)) return;
    final keepAlive = ref.keepAlive();
    state = const AsyncValue.loading();
    try {
      final next = await AsyncValue.guard<SignUpDomainResult?>(() async {
        final result = await ref.read(authUseCaseProvider.notifier).confirmFreshStart(phoneNumber, code);
        return result.fold((result) => result, (failure) => throw failure);
      });
      if (ref.mounted) state = next;
    } finally {
      keepAlive.close();
    }
  }

  /// [viaWhatsApp] sends this one resend to the same number on WhatsApp instead of SMS (Gap 12).
  /// [viaVoice] has it read out on a call to the same number instead.
  Future<void> resendCode(
    String phoneNumber, {
    bool viaWhatsApp = false,
    bool viaVoice = false,
  }) async {
    if (_resending || state.isLoading) return;
    _resending = true;
    try {
      final auth = ref.read(authUseCaseProvider.notifier);
      final channel = viaVoice
          ? OtpChannelContext.voice
          : viaWhatsApp
          ? OtpChannelContext.whatsapp
          : null;
      final result = channel != null
          ? await OtpChannelContext.run(
              channel,
              () => auth.resendSignUpCode(phoneNumber),
            )
          : await auth.resendSignUpCode(phoneNumber);
      if (result.isError()) throw result.exceptionOrNull()!;
      if (ref.mounted) state = const AsyncData(null);
    } finally {
      _resending = false;
    }
  }
}
