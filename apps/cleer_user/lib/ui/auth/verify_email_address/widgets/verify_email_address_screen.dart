import 'dart:async';

import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer_core/cleer_core.dart' show AuthFailure;
import 'package:cleer/ui/core/localization/error_messages.dart';
import 'package:cleer/ui/core/localization/user_error.dart';
import 'package:cleer/ui/core/widgets/request_failure_view.dart';
import 'package:cleer_core/models/confirm_user_attribute_result/confirm_user_attribute_result.dart';
import 'package:cleer/ui/auth/verify_email_address/view_model/verify_email_address_view_model.dart';
import 'package:cleer/ui/auth/verify_email_address/widgets/change_email_address_bottom_sheet.dart';
import 'package:cleer/ui/auth/verify_phone_number/widgets/otp_help_row.dart' show otpCountdown;
import 'package:cleer/ui/core/localization/generated/app_localizations.dart';
import 'package:cleer/ui/core/widgets/app_offline_banner_wrapper.dart';
import 'package:cleer_ui/themes/dimensions.dart';
import 'package:cleer_ui/themes/theme.dart';
import 'package:cleer_ui/themes/theme_utils.dart';
import 'package:cleer_ui/widgets/buttons/app_back_button.dart';
import 'package:cleer_ui/widgets/buttons/primary_button.dart';
import 'package:cleer_ui/widgets/code_pinput.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class VerifyEmailAddressScreen extends HookConsumerWidget {
  const VerifyEmailAddressScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;

    ref.listen(verifyEmailAddressViewModelProvider, (prev, next) {
      next.whenData((state) {
        // Handle Code Verification
        final confirmResult = state.confirmUserAttributeDomainResult;
        if (confirmResult != null) {
          confirmResult.maybeWhen(
            success: () {
              if (context.mounted) context.pop();
            },
            orElse: () => debugPrint('Confirm Result: $confirmResult'),
          );
        }

        // // Handle Email Change
        // final updateResult = state.updateUserAttributeDomainResult;
        // if (updateResult != null) {
        //   updateResult.maybeWhen(
        //     success: () {
        //       // Only pop if Cognito says it's 100% done (rare, but good to handle)
        //       if (context.mounted) context.pop();
        //     },
        //     orElse: () => debugPrint('Update Result: $updateResult'),
        //   );
        // }
      });
    });

    final codeController = useTextEditingController();
    useListenable(codeController);

    final state = ref.watch(verifyEmailAddressViewModelProvider);
    final viewModel = ref.read(verifyEmailAddressViewModelProvider.notifier);

    final form = viewModel.formState;
    if (form == null && state.hasError) {
      return Scaffold(
        appBar: AppBar(),
        body: RequestFailureView(
          error: state.error!,
          onRetry: () => ref.invalidate(verifyEmailAddressViewModelProvider),
        ),
      );
    }
    if (form == null) {
      return Material(child: Center(child: CircularProgressIndicator(color: AppColors.brandDeep)));
    }

    final codeDeliveryDetails = form.codeDeliveryDetails;

    return AppOfflineBannerWrapper(
      child: Scaffold(
        appBar: AppBar(
          titleSpacing: Dimens.padding.p18,
          titleTextStyle: context.typo.headlineSmall,
          automaticallyImplyLeading: false,
          title: Column(
            crossAxisAlignment: .start,
            children: [
              Gap(Dimens.spacing.sp12),
              AppBackButton(),
              Gap(Dimens.spacing.sp24),
              Text(l10n.emailVerifyTitle),
            ],
          ),
          toolbarHeight: 102,
        ),
        body: CustomScrollView(
          slivers: [
            SliverPadding(
              padding: Dimens.mobile.edgeInsetsScreenHorizontal.copyWith(
                top: Dimens.padding.p4,
              ),
              sliver: SliverList(
                delegate: SliverChildListDelegate([
                  Text(
                    codeDeliveryDetails.destination == null
                        ? l10n.emailVerifyBodyNoAddress
                        : l10n.emailVerifyBody(codeDeliveryDetails.destination!),
                    style: context.typo.bodyMedium.copyWith(
                      fontWeight: AppFontWeights.regular,
                      color: context.color.grey600,
                    ),
                  ),
                  if (form.tooManyCodes) ...[
                    Gap(Dimens.spacing.sp16),
                    Text(l10n.emailVerifyTooManyCodes, key: const Key('tooManyCodes'), style: context.typo.bodyMedium.copyWith(color: context.color.grey600)),
                  ],
                  Gap(Dimens.spacing.sp40),
                  if (state.hasError)
                    Padding(
                      padding: const EdgeInsets.only(bottom: 12),
                      child: Text(
                        state.error is EmailOnAnotherAccount
                            ? l10n.emailVerifyOnAnotherAccount
                            : state.error is AuthFailure
                            ? getAuthErrorMessage(
                                state.error as AuthFailure,
                                context,
                              )
                            : userErrorText(state.error!),
                        style: TextStyle(
                          color: Theme.of(context).colorScheme.error,
                        ),
                      ),
                    ),
                  if (state.isLoading) const LinearProgressIndicator(),
                  CodePinput(
                    controller: codeController,
                    hasError: state.hasError,
                    onCompleted: (code) {
                      if (code != null && !state.isLoading) {
                        viewModel.verifyEmailAddress(code);
                      }
                    },
                  ),
                  Gap(Dimens.spacing.sp20),
                  _ResendLine(
                    onResend: () async {
                      await viewModel.resendCode();
                      if (context.mounted &&
                          !ref
                              .read(verifyEmailAddressViewModelProvider)
                              .hasError) {
                        codeController.clear();
                      }
                    },
                  ),
                ]),
              ),
            ),
            SliverFillRemaining(
              hasScrollBody: false,
              child: Padding(
                padding: Dimens.mobile.edgeInsetsScreenHorizontal.copyWith(
                  bottom: MediaQuery.of(context).padding.bottom,
                ),
                child: Column(
                  mainAxisAlignment: .end,
                  children: [
                    Gap(Dimens.spacing.sp30),
                    PrimaryButton(
                      onPressed:
                          state.isLoading ||
                              !RegExp(
                                r'^\d{6}$',
                              ).hasMatch(codeController.text.trim())
                          ? null
                          : () => viewModel.verifyEmailAddress(
                              codeController.text,
                            ),
                      child: Text(l10n.verifyEmail),
                    ),
                    Gap(Dimens.spacing.sp16),
                    TextButton(
                      onPressed: state.isLoading
                          ? null
                          : () => ChangeEmailAddressBottomSheet.show(
                              context,
                              saveChanges: (String newEmail) {
                                context.pop();
                                viewModel.changeEmail(newEmail);
                              },
                            ),
                      child: Text(l10n.changeEmail),
                    ),
                    Gap(Dimens.spacing.sp20),
                  ],
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

/// "Didn't get it? Check spam, or send a new code in 0:42." Once the wait is over, the new code is one tap.
class _ResendLine extends HookWidget {
  const _ResendLine({required this.onResend});
  final Future<void> Function() onResend;

  /// How long before another code can be asked for.
  static const int seconds = 60;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final left = useState(seconds);
    final busy = useState(false);
    useEffect(() {
      final t = Timer.periodic(const Duration(seconds: 1), (_) {
        if (left.value > 0) left.value--;
      });
      return t.cancel;
    }, const []);
    final style = context.typo.bodyMedium.copyWith(
      fontWeight: AppFontWeights.regular,
      color: context.color.grey600,
      fontFeatures: const [FontFeature.tabularFigures()],
    );
    if (left.value > 0) {
      return Text(l10n.emailVerifyResendWait(otpCountdown(left.value)), style: style);
    }
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      mainAxisSize: MainAxisSize.min,
      children: [
        Text(l10n.emailVerifyCheckSpam, style: style),
        TextButton(
          key: const Key('email-send-new-code'),
          style: TextButton.styleFrom(
            foregroundColor: AppColors.brand,
            padding: EdgeInsets.zero,
            minimumSize: const Size(0, 44),
          ),
          onPressed: busy.value
              ? null
              : () async {
                  busy.value = true;
                  try {
                    await onResend();
                    if (context.mounted) left.value = seconds;
                  } finally {
                    if (context.mounted) busy.value = false;
                  }
                },
          child: Text(l10n.emailVerifySendNew),
        ),
      ],
    );
  }
}
