import 'package:cleer_api/cleer_api.dart' show secureStorageServiceProvider;
import 'package:cleer/ui/auth/verify_phone_number/widgets/otp_help_row.dart';
import 'package:cleer/ui/auth/verify_phone_number/widgets/recycled_number_screen.dart';
import 'package:cleer/ui/auth/verify_phone_number/widgets/sms_code_retriever.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart'
    show paymentConfigurationProvider;
import 'package:cleer/domain/providers/network/network_provider.dart';
import 'package:cleer/domain/use_cases/auth/auth_use_case.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_core/models/sign_up_result/sign_up_result.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/auth/auth_state.dart';
import 'package:cleer/ui/auth/verify_phone_number/models/verification_details.dart';
import 'package:cleer/ui/auth/verify_phone_number/view_model/verify_phone_number_view_model.dart';
import 'package:cleer/ui/auth/widgets/auth_responsive_layout.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/widgets/code_pinput.dart';
import 'package:cleer/ui/auth/widgets/signup_step_header.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:flutter/gestures.dart';
import 'package:cleer/ui/core/localization/error_messages.dart';
import 'package:cleer/ui/core/localization/user_error.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';

class VerifyPhoneNumberScreen extends HookConsumerWidget {
  const VerifyPhoneNumberScreen({
    super.key,
    required this.details,
    this.redirectTo,
  });
  final VerificationDetails details;
  final String? redirectTo;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final emailSession = useFuture(
      useMemoized(
        () async =>
            details.deliveryMedium == 'EMAIL' && !details.isLoginConfirmation
            ? await ref
                  .read(secureStorageServiceProvider)
                  .getEmailSignupSession(details.username)
            : null,
        [details.username, details.deliveryMedium, details.isLoginConfirmation],
      ),
    );
    final emailHandle = emailSession.data?['handle'] as String?;
    final advancing = useState(false);
    // Once Cognito accepts the code it can't be used again, so a failure after that point must
    // offer to retry the next step, never ask for the code again (a reused code reads "expired").
    final codeAccepted = useState(false);
    final codeController = useTextEditingController();
    // The person chose to start fresh on a number that is another account's sign-in: codes are then confirmed by
    // the server, which moves the sign-in to this new account, and sign-up ends on Verify ID.
    final fresh = useState(false);
    final recycledOpen = useRef(false);
    final canStartFresh = !details.isLoginConfirmation &&
        details.deliveryMedium != 'EMAIL' &&
        ref.watch(paymentConfigurationProvider).value?['numberRecoveryEnabled'] == true;
    // Gap 12: Android fills the code from the SMS; WhatsApp is offered only once the backend says it is on.
    final smsRetriever = useMemoized(androidSmsCodeRetriever);
    final whatsappReady =
        details.deliveryMedium == 'SMS' &&
        ref.watch(paymentConfigurationProvider).value?['whatsappOtpEnabled'] ==
            true;
    // "Call me and read it out": only where the backend has calls switched on, and only for the Nigerian numbers
    // it can call.
    final voiceReady =
        details.deliveryMedium == 'SMS' &&
        NigerianMobile.tryParse(details.username) != null &&
        ref.watch(paymentConfigurationProvider).value?['voiceOtpEnabled'] ==
            true;
    useListenable(codeController);
    final state = ref.watch(verifyPhoneNumberViewModelProvider);
    final viewmodel = ref.read(verifyPhoneNumberViewModelProvider.notifier);

    Future<bool> continueSignup({bool quiet = false}) async {
      if (advancing.value) return false;
      advancing.value = true;
      final started = await ref
          .read(authUseCaseProvider.notifier)
          .beginVerifiedRegistration(details.username);
      if (!context.mounted) return false;
      if (started.isError()) {
        advancing.value = false;
        final failure = started.exceptionOrNull();
        final notConfirmed =
            failure is UnknownAuthFailure &&
            failure.code == 'SIGNUP_NOT_CONFIRMED';
        if (notConfirmed) {
          // The code really was never accepted; Cognito has just sent a fresh one.
          codeController.clear();
          ScaffoldMessenger.of(context).showSnackBar(
            SnackBar(
              content: Text(
                tr.otpNewCodeSent,
              ),
            ),
          );
        } else if (!quiet) {
          ScaffoldMessenger.of(
            context,
          ).showSnackBar(SnackBar(content: Text(tr.signupCodeAcceptedRetry)));
        }
        return false;
      }
      codeAccepted.value = true;
      final auth = ref.read(authUseCaseProvider).value;
      if (auth is SignedIn && auth.isRegistrationComplete) {
        HomeRoute().go(context);
      } else {
        CreatePasswordRoute(
          phoneNumber: details.username,
          redirectTo: fresh.value ? VerifyIdentityRoute().location : redirectTo,
        ).go(context);
      }
      return true;
    }

    void submit(String code) => fresh.value
        ? viewmodel.startFresh(details.username, code)
        : viewmodel.verifyPhoneNumber(details.username, code, emailHandle: emailHandle);

    // The code was right, but this number already signs in to another account.
    Future<void> offerFreshStart() async {
      if (recycledOpen.value) return;
      recycledOpen.value = true;
      final choice = await Navigator.of(context).push<bool>(MaterialPageRoute(builder: (_) => const RecycledNumberScreen()));
      recycledOpen.value = false;
      if (!context.mounted || choice == null) return;
      if (choice == false) {
        LoginRoute().go(context);
        return;
      }
      fresh.value = true;
      if (RegExp(r'^\d{6}$').hasMatch(codeController.text.trim())) {
        await viewmodel.startFresh(details.username, codeController.text);
        return;
      }
      // The code is no longer on the page, so a new one is sent for them to type.
      try {
        await viewmodel.resendCode(details.username);
        if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr.otpNewCodeSent)));
      } catch (e) {
        if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(userErrorText(e))));
      }
    }

    ref.listen(verifyPhoneNumberViewModelProvider, (prev, next) {
      // The code may already have been accepted (e.g. the next step failed earlier, or the page was
      // reloaded). Cognito then reports the code as expired/used; if the account signs in, carry on.
      final error = next.error;
      if (next.hasError && !next.isLoading && error is UsernameExistsException && canStartFresh && !fresh.value) {
        offerFreshStart();
        return;
      }
      if (next.hasError &&
          !next.isLoading &&
          (error is ExpiredCodeException ||
              error is NotAuthorizedServiceException)) {
        continueSignup(quiet: true);
        return;
      }
      next.whenData((signUpDomainResult) {
        if (signUpDomainResult == null) return;

        signUpDomainResult.when(
          success: () async {
            codeAccepted.value = true;
            await continueSignup();
          },
          confirmationRequired: (String destination, String deliveryMedium) {
            VerifyPhoneRoute(
              $extra: details,
              redirectTo: redirectTo,
            ).push(context);
          },
        );
      });
    });

    final bool viewModelsLoading = ref
        .watch(verifyPhoneNumberViewModelProvider)
        .isLoading;

    final bool isRedirectingOrSyncing = ref
        .watch(authUseCaseProvider)
        .maybeWhen(
          data: (state) => state is SignedIn,
          loading: () => true,
          orElse: () => false,
        );
    bool isLoading =
        viewModelsLoading ||
        advancing.value ||
        isRedirectingOrSyncing ||
        emailSession.connectionState == ConnectionState.waiting;

    final isDisconnected = ref
        .watch(connectionStatusProvider)
        .maybeWhen(
          data: (status) => status.isDisconnected,
          orElse: () => false,
        );

    return AuthResponsiveLayout(
      child: Stack(
        children: [
          AbsorbPointer(
            absorbing: isLoading,
            child: SafeArea(
              child: CustomScrollView(
                slivers: [
                  SliverFillRemaining(
                    hasScrollBody: false,
                    child: Padding(
                      padding: Dimens.of(context).edgeInsetsScreenHorizontal,
                      child: Column(
                        crossAxisAlignment: .start,
                        children: [
                          Gap(
                            context.isMobile
                                ? Dimens.spacing.sp16
                                : Dimens.spacing.sp56,
                          ),
                          SignupStepHeader(
                            step: 2,
                            onBack: () {
                              if (Navigator.of(context).canPop()) {
                                Navigator.of(context).pop();
                              } else {
                                LoginRoute().go(context);
                              }
                            },
                          ),
                          Gap(
                            context.isMobile
                                ? Dimens.spacing.sp24
                                : Dimens.spacing.sp52,
                          ),
                          OfflineWarningBanner(isDisconnected: isDisconnected),
                          Text(
                            tr.enterTheCode,
                            style: context.typo.headlineSmall,
                          ),
                          Gap(Dimens.spacing.sp8),
                          Text.rich(
                            TextSpan(
                              children: [
                                TextSpan(text: tr.sentTo(details.destination)),
                                TextSpan(
                                  text: details.deliveryMedium == 'EMAIL'
                                      ? tr.signupEditDetails
                                      : tr.editNumber,
                                  style: context.typo.bodyLink.copyWith(
                                    color: AppColors.brandDeep,
                                  ),
                                  recognizer: TapGestureRecognizer()
                                    ..onTap = () =>
                                        Navigator.of(context).maybePop(),
                                ),
                              ],
                            ),
                            style: context.typo.bodyMedium.copyWith(
                              fontWeight: AppFontWeights.regular,
                              color: context.color.grey600,
                            ),
                          ),
                          Gap(Dimens.spacing.sp28),
                          if (codeAccepted.value) ...[
                            Text(
                              tr.signupCodeAccepted,
                              style: context.typo.bodyMedium,
                            ),
                            Gap(Dimens.spacing.sp20),
                            FilledButton(
                              onPressed: isLoading
                                  ? null
                                  : () => continueSignup(),
                              child: Text(tr.continueText),
                            ),
                          ] else ...[
                            CodePinput(
                              smsRetriever: details.deliveryMedium == 'SMS'
                                  ? smsRetriever
                                  : null,
                              controller: codeController,
                              hasError: state.hasError,
                              errorText: state.error is AuthFailure
                                  ? getAuthErrorMessage(
                                      state.error as AuthFailure,
                                      context,
                                    )
                                  : state.error != null
                                  ? userErrorText(state.error!)
                                  : null,
                              onCompleted: (code) {
                                if (code != null) submit(code);
                              },
                            ),
                            Gap(Dimens.spacing.sp20),
                            Center(
                              child: OtpHelpRow(
                                requiresSmsConsent:
                                    details.deliveryMedium == 'SMS',
                                lateCodeDestination:
                                    details.deliveryMedium == 'SMS'
                                    ? details.destination
                                    : null,
                                phoneNumber: details.deliveryMedium == 'SMS'
                                    ? details.username
                                    : null,
                                onCallMe: voiceReady
                                    ? () async {
                                        await viewmodel.resendCode(
                                          details.username,
                                          viaVoice: true,
                                        );
                                        if (!context.mounted) return;
                                        codeController.clear();
                                        ScaffoldMessenger.of(
                                          context,
                                        ).showSnackBar(
                                          SnackBar(content: Text(tr.otpCallComing)),
                                        );
                                      }
                                    : null,
                                onChangeNumber: () =>
                                    Navigator.of(context).maybePop(),
                                onResendSms: () async {
                                  await viewmodel.resendCode(details.username);
                                  if (!context.mounted) return;
                                  codeController.clear();
                                  ScaffoldMessenger.of(context).showSnackBar(
                                    SnackBar(content: Text(tr.otpNewCodeSent)),
                                  );
                                },
                                onSendWhatsApp: whatsappReady
                                    ? () async {
                                        await viewmodel.resendCode(
                                          details.username,
                                          viaWhatsApp: true,
                                        );
                                        if (!context.mounted) return;
                                        codeController.clear();
                                        ScaffoldMessenger.of(
                                          context,
                                        ).showSnackBar(
                                          SnackBar(content: Text(tr.otpNewCodeSentWhatsApp)),
                                        );
                                      }
                                    : null,
                              ),
                            ),
                            Gap(Dimens.spacing.sp20),
                            FilledButton(
                              onPressed:
                                  !isLoading && codeController.text.length == 6
                                  ? () => submit(codeController.text)
                                  : null,
                              child: Text(tr.verify),
                            ),
                          ],
                          const Spacer(),
                        ],
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
          if (isLoading)
            const Positioned.fill(
              child: ColoredBox(
                color: AppColors.whiteA53,
                child: Center(child: CircularProgressIndicator(color: AppColors.brandDeep)),
              ),
            ),
        ],
      ),
    );
  }
}
