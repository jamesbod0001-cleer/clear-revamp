import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer/domain/providers/v7/cancel_providers.dart';
import 'package:cleer/domain/providers/agreement/agreement_provider.dart';
import 'package:cleer/ui/core/widgets/request_failure_view.dart';
import 'package:cleer/ui/agreements/accept_agreement/widgets/link_locked_view.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/agreements/accept_agreement/state/accept_agreement_state.dart';
import 'package:cleer/ui/agreements/accept_agreement/view_model/accept_agreement_view_model.dart';
import 'package:cleer/ui/agreements/accept_agreement/widgets/steps/agreement_details_step.dart';
import 'package:cleer/ui/agreements/accept_agreement/widgets/steps/success_step.dart';
import 'package:cleer/ui/payment_orchestrator/widgets/payment_orchestrator_view.dart';
import 'package:cleer/ui/core/widgets/app_offline_banner_wrapper.dart';
import 'package:cleer/domain/use_cases/auth/auth_use_case.dart';
import 'package:cleer/domain/providers/payout_destination/payout_destination_provider.dart';
import 'package:cleer/ui/auth/auth_state.dart';
import 'package:flutter/material.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class AcceptAgreementScreen extends ConsumerWidget {
  const AcceptAgreementScreen({
    super.key,
    required this.shortCode,
    this.action,
  });

  final String shortCode;
  final String? action;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final state = ref.watch(acceptAgreementViewModelProvider((shortCode)));

    ref.listen(acceptAgreementViewModelProvider((shortCode)), (previous, next) {
      if (previous?.value?.currentStep != AcceptAgreementStep.success &&
          next.value?.currentStep == AcceptAgreementStep.success) {
        ref.invalidate(userOngoingAgreementsProvider);
        final id = next.value?.agreement?.id;
        if (id != null) {
          ref.invalidate(agreementDetailsProvider(id));
          ref.invalidate(cancelOptionsProvider(id));
        }
      }
      if (previous?.value?.agreement?.status != next.value?.agreement?.status) {
        if (next.value?.agreement?.status == .rejected) {
          HomeRoute().go(context);
        }
      }
    });

    final currentStep =
        state.value?.currentStep ?? AcceptAgreementStep.agreementDetails;

    Widget getCurrentStepWidget() {
      return switch (currentStep) {
        AcceptAgreementStep.agreementDetails => AgreementDetailsStep(
          key: ValueKey(currentStep),
          shortCode: shortCode,
          action: action,
        ),
        AcceptAgreementStep.payment => PaymentOrchestratorView(
          key: ValueKey(currentStep),
          agreement: state.value!.agreement!,
        ),
        AcceptAgreementStep.success => SuccessStep(
          key: ValueKey(currentStep),
          shortCode: shortCode,
        ),
      };
    }

    final blocked = state.hasError ? linkBlockReasonFrom(state.error!, shortCode: shortCode) : null;
    if (blocked != null) {
      final signedIn = ref.watch(authUseCaseProvider).value?.isAuthenticated ?? false;
      return Scaffold(body: SafeArea(child: LinkLockedView(
        reason: blocked,
        shortCode: shortCode,
        signedIn: signedIn,
        // A payout bank was just added: open the link again, in full if it was the account the deal pays into.
        onReload: () {
          ref.invalidate(userPayoutDestinationsProvider);
          ref.invalidate(acceptAgreementViewModelProvider(shortCode));
        },
      )));
    }

    if (state.isLoading) return const Scaffold(body: Center(child: CircularProgressIndicator(color: AppColors.brandDeep)));
    if (state.hasError) return Scaffold(body: SafeArea(child: RequestFailureView(
      error: state.error!, onRetry: () => ref.invalidate(acceptAgreementViewModelProvider(shortCode)), wayOut: true,
    )));

    return AppOfflineBannerWrapper(
      child: Scaffold(
      body: SafeArea(
        bottom: false,
        child: Stack(
          children: [
            getCurrentStepWidget(),
            if (state.isLoading)
              Positioned.fill(
                child: Material(
                  child: Center(child: CircularProgressIndicator(color: AppColors.brandDeep)),
                ),
              ),
          ],
        ),
      ),
    ),
  );
}
}
