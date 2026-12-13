import 'package:cleer_core/utils/validators/validators.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:amplify_flutter/amplify_flutter.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/domain/use_cases/auth/auth_use_case.dart';
import 'package:cleer_core/models/code_delivery_details/code_delivery_details.dart';
import 'package:cleer_core/models/update_user_attribute_result/update_user_attribute_result.dart';
import 'package:cleer/ui/auth/verify_email_address/state/verify_email_address_state.dart';
import 'package:cleer_ui/utils/snack_bar_helper.dart';
import 'package:cleer_core/cleer_core.dart' show UnknownAuthFailure;
import 'package:cleer_core/config/cleer_rules.dart';
import 'package:hooks_riverpod/legacy.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'verify_email_address_view_model.g.dart';

/// The code was right, but the server kept the email off the profile because another live account holds it.
class EmailOnAnotherAccount implements Exception {
  const EmailOnAnotherAccount();
}

/// The last email code sent in this session, and whose it was. Kept so opening the page again straight away (or
/// arriving from "add an email", which has just sent one) does not send a second code.
final lastEmailCodeProvider = StateProvider<({DateTime at, String owner, CodeDeliveryDetails details})?>((ref) => null);

/// The code to keep using at [now]: one sent to [owner] less than [CleerRules.emailCodeReuse] ago.
CodeDeliveryDetails? recentEmailCode(({DateTime at, String owner, CodeDeliveryDetails details})? last, String owner, DateTime now) =>
    last != null && last.owner == owner && now.difference(last.at) < CleerRules.emailCodeReuse ? last.details : null;

@riverpod
class VerifyEmailAddressViewModel extends _$VerifyEmailAddressViewModel {
  final _log = AmplifyLogger(tr.verifyemailaddressviewmodel);

  VerifyEmailAddressState? _lastForm;
  VerifyEmailAddressState? get formState => state.value ?? _lastForm;

  @override
  FutureOr<VerifyEmailAddressState> build() async {
    _lastForm = null;
    final recent = recentEmailCode(ref.read(lastEmailCodeProvider), _owner, DateTime.now());
    if (recent != null) return _lastForm = VerifyEmailAddressState(codeDeliveryDetails: recent);
    final sendEmailVerificationCodeResult = await ref
        .read(authUseCaseProvider.notifier)
        .sendEmailVerificationCode();
    return sendEmailVerificationCodeResult.fold(
      (codeDeliveryDetails) {
        SnackBarHelper.showSuccess(tr.verificationCodeSent);
        _sent(codeDeliveryDetails);
        return _lastForm = VerifyEmailAddressState(
          codeDeliveryDetails: codeDeliveryDetails,
        );
      },
      (failure) {
        // Too many codes asked for. The newest one already in the inbox still works, so the page opens for it
        // instead of stopping at an error.
        if (failure is UnknownAuthFailure && failure.code == 'AUTH_RATE_LIMITED') {
          return _lastForm = VerifyEmailAddressState(
            codeDeliveryDetails: CodeDeliveryDetails(destination: null, deliveryMedium: null),
            tooManyCodes: true,
          );
        }
        throw failure;
      },
    );
  }

  String get _owner => ref.read(userProfileProvider).value?.id ?? '';
  void _sent(CodeDeliveryDetails details) =>
      ref.read(lastEmailCodeProvider.notifier).state = (at: DateTime.now(), owner: _owner, details: details);

  Future<void> _submit(
    Future<VerifyEmailAddressState> Function() operation,
  ) async {
    final pending = ref.keepAlive();
    state = const AsyncValue.loading();
    try {
      final next = await AsyncValue.guard(operation);
      if (ref.mounted) state = next;
    } finally {
      pending.close();
    }
  }

  Future<void> verifyEmailAddress(String code) async {
    final previous = formState;
    if (state.isLoading ||
        previous == null ||
        !RegExp(r'^\d{6}$').hasMatch(code.trim()))
      return;
    _lastForm = previous;
    _log.info('Attempting to verify email address');
    await _submit(() async {
      final result = await ref
          .read(authUseCaseProvider.notifier)
          .confirmEmailVerificationCode(code.trim());
      return result.fold(
        (result) async {
          // One email per live account: the server refuses a confirmed email that another account holds, and the
          // profile then stays unverified. Say so, or the person retypes a code that has already been used.
          final profile = await ref.read(userProfileProvider.future);
          if (profile != null && profile.isEmailVerified != true) {
            _log.warn('Email confirmed but held by another account');
            throw const EmailOnAnotherAccount();
          }
          _log.info('Successfully verified email address');
          return previous.copyWith(confirmUserAttributeDomainResult: result);
        },
        (failure) {
          _log.error('Error verifying email address', failure);
          throw failure;
        },
      );
    });
  }

  Future<void> resendCode() async {
    final previous = formState;
    if (state.isLoading || previous == null) return;
    _lastForm = previous;
    await _submit(() async {
      final result = await ref
          .read(authUseCaseProvider.notifier)
          .sendEmailVerificationCode();
      return result.fold((delivery) {
        SnackBarHelper.showSuccess(tr.verificationCodeSent);
        _sent(delivery);
        return _lastForm = previous.copyWith(
          codeDeliveryDetails: delivery,
          confirmUserAttributeDomainResult: null,
          tooManyCodes: false,
        );
      }, (failure) => throw failure);
    });
  }

  Future<void> changeEmail(String newEmail) async {
    final previous = formState;
    if (state.isLoading ||
        previous == null ||
        !newEmail.trim().isValidEmailRequired)
      return;
    _lastForm = previous;
    await _submit(() async {
      final result = await ref
          .read(authUseCaseProvider.notifier)
          .updateEmail(newEmail.trim());

      return result.fold(
        (domainResult) async {
          _log.info('Successfully changed email address');
          VerifyEmailAddressState newState = previous.copyWith(
            confirmUserAttributeDomainResult: null,
            updateUserAttributeDomainResult: domainResult,
          );
          await domainResult.when(
            success: () async {
              _log.info('Email has successfully been updated');
              (await ref
                      .read(authUseCaseProvider.notifier)
                      .sendEmailVerificationCode())
                  .fold(
                    (codeDeliveryDetails) {
                      SnackBarHelper.showSuccess(tr.verificationCodeSent);
                      _log.info(
                        'Successfully sent code to user: ${codeDeliveryDetails.destination}',
                      );
                      newState = newState.copyWith(
                        codeDeliveryDetails: CodeDeliveryDetails(
                          destination: codeDeliveryDetails.destination,
                          deliveryMedium: codeDeliveryDetails.deliveryMedium,
                        ),
                      );
                    },
                    (failure) {
                      _log.error('Error resending code to user', failure);
                      throw failure;
                    },
                  );
            },
            confirmationRequired: (destination, deliveryMedium) {
              SnackBarHelper.showSuccess(tr.verificationCodeSent);
              _log.info('Updating UI to show new destination: $destination');
              newState = newState.copyWith(
                codeDeliveryDetails: CodeDeliveryDetails(
                  destination: destination,
                  deliveryMedium: deliveryMedium,
                ),
              );
            },
          );
          _log.info(newState.codeDeliveryDetails.destination ?? '');
          _sent(newState.codeDeliveryDetails);
          return _lastForm = newState.copyWith(tooManyCodes: false);
        },
        (failure) {
          _log.error('Error changing email address', failure);
          throw failure;
        },
      );
    });
  }
}
