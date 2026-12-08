import 'dart:async';

import 'package:cleer/ui/auth/widgets/sms_consent_dialog.dart';
import 'package:cleer/ui/core/localization/user_error.dart';
import 'package:cleer/ui/auth/login/utils/login_identifier.dart';
import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/common/pickers.dart';
import 'package:cleer_core/data/countries.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer/domain/providers/network/network_provider.dart';
import 'package:cleer_core/models/reset_password_result/reset_password_result.dart';
import 'package:cleer/ui/auth/create_password/widgets/password_validation_checklist.dart';
import 'package:cleer/ui/auth/forgot_password/state/forgot_password_state.dart';
import 'package:cleer/ui/auth/forgot_password/view_model/forgot_password_view_model.dart';
import 'package:cleer/ui/auth/widgets/auth_responsive_layout.dart';
import 'package:cleer/ui/core/localization/error_messages.dart';
import 'package:cleer/ui/core/localization/generated/app_localizations.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/widgets/buttons/app_back_button.dart';
import 'package:cleer_ui/widgets/buttons/primary_button.dart';
import 'package:cleer_ui/widgets/form_error.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';

part 'request_code_step.dart';
part 'reset_password_step.dart';

class ForgotPasswordScreen extends HookConsumerWidget {
  const ForgotPasswordScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;

    final viewModel = ref.read(forgotPasswordViewModelProvider.notifier);
    ref.watch(forgotPasswordViewModelProvider);

    final currentStep = viewModel.formState.forgotPasswordStep;
    final bool isFirstStep = currentStep == ForgotPasswordStep.requestCode;

    // Once the password is changed the screen shows "Password reset" and
    // stays here until the user taps "Back to log in".
    final bool isDone =
        viewModel.formState.resetPasswordDomainResult?.maybeWhen(
          success: () => true,
          orElse: () => false,
        ) ??
        false;

    Widget getCurrentStepWidget() {
      if (isDone) return const _ResetDoneStep(key: ValueKey('done'));
      final ForgotPasswordStep currentStep =
          viewModel.formState.forgotPasswordStep;
      return switch (currentStep) {
        ForgotPasswordStep.requestCode => _RequestCodeStep(
          key: ValueKey(currentStep),
        ),
        ForgotPasswordStep.resetPassword => _ResetPasswordStep(
          key: ValueKey(currentStep),
        ),
      };
    }

    void handleBack() {
      if (ref.read(forgotPasswordViewModelProvider).isLoading) return;
      if (isDone) {
        context.pop();
        return;
      }
      if (isFirstStep) {
        unawaited(viewModel.clearResumeDraft());
        context.pop();
      } else {
        viewModel.moveStepBack();
      }
    }

    final bool isLoading = ref.watch(forgotPasswordViewModelProvider).isLoading;

    final isDisconnected = ref
        .watch(connectionStatusProvider)
        .maybeWhen(
          data: (status) => status.isDisconnected,
          orElse: () => false,
        );

    return PopScope(
      canPop: isDone || (isFirstStep && !isLoading),
      onPopInvokedWithResult: (didPop, result) {
        // If didPop is true, the screen is already closing.
        if (didPop) {
          unawaited(viewModel.clearResumeDraft());
          return;
        }

        // If didPop is false, we are on Step 2 or 3.
        // Just move the internal state back.
        viewModel.moveStepBack();
      },
      child: AuthResponsiveLayout(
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
                      AppBackButton(onPressed: () => handleBack()),
                      Gap(
                        context.isMobile
                            ? Dimens.spacing.sp24
                            : Dimens.spacing.sp52,
                      ),
                      OfflineWarningBanner(isDisconnected: isDisconnected),
                      if (!isDone) ...[
                        Text(
                          l10n.forgotPassword,
                          style: context.typo.headlineSmall,
                        ),
                        Gap(Dimens.spacing.sp8),
                      ],
                      Expanded(
                        child: AnimatedSwitcher(
                          duration: const Duration(milliseconds: 150),
                          child: getCurrentStepWidget(),
                        ),
                      ),
                    ],
                  ),
                ),
              ),
            ],
          ),
        ),
      ),
    );
  }
}
