import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer/ui/core/widgets/request_failure_view.dart';
import 'package:cleer/domain/providers/flutterwave/flutterwave_provider.dart';
import 'package:cleer/domain/providers/payout_destination/payout_destination_provider.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/ui/agreements/create_agreement/models/agreement_type.dart';
import 'package:cleer/ui/agreements/create_agreement/models/create_agreement_prefill.dart';
import 'package:cleer/ui/agreements/create_agreement/state/create_agreement_state.dart';
import 'package:cleer/ui/agreements/create_agreement/view_model/create_agreement_view_model.dart';
import 'package:cleer/ui/agreements/create_agreement/widgets/steps/additional_details_step.dart';
import 'package:cleer/ui/agreements/create_agreement/widgets/steps/agreement_created_step.dart';
import 'package:cleer/ui/agreements/create_agreement/widgets/steps/agreement_review_step.dart';
import 'package:cleer/ui/agreements/create_agreement/widgets/steps/agreement_setup_step.dart';
import 'package:cleer/ui/agreements/create_agreement/widgets/steps/funds_secured_step.dart';
import 'package:cleer/ui/core/localization/generated/app_localizations.dart';
import 'package:cleer/ui/core/widgets/app_offline_banner_wrapper.dart';
import 'package:cleer/ui/core/widgets/user_profile_pill.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer/ui/payment_orchestrator/widgets/payment_orchestrator_view.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/first_deal/first_deal_hint.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class CreateAgreementScreen extends ConsumerWidget {
  const CreateAgreementScreen({super.key, required this.type, this.abroad = false, this.prefill});

  final AgreementType type;

  /// Opened from "Buying at home from abroad?": someone in Nigeria receives and checks the goods.
  final bool abroad;

  /// From Find a product: the item and the shop's number, filled in before the first step shows.
  final CreateAgreementPrefill? prefill;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;

    final user = ref.watch(userProfileProvider).value;
    ref.watch(getBanksProvider(.NG));
    ref.watch(userPayoutDestinationsProvider);
    final state = ref.watch(createAgreementViewModelProvider(type));
    final viewModel = ref.read(createAgreementViewModelProvider(type).notifier);
    if (abroad && state.value != null && !state.value!.buyerAbroad) {
      WidgetsBinding.instance.addPostFrameCallback((_) => viewModel.presetForBuyerAbroad());
    }

    // The first step reads the form once when it opens, so the pre-fill goes in before it is shown.
    if (prefill != null && state.value != null && viewModel.prefill == null) {
      WidgetsBinding.instance.addPostFrameCallback((_) => viewModel.applyPrefill(prefill!));
      return const Scaffold(body: Center(child: CircularProgressIndicator(color: AppColors.brandDeep)));
    }
    if (state.isLoading) return const Scaffold(body: Center(child: CircularProgressIndicator(color: AppColors.brandDeep)));
    if (state.hasError) return Scaffold(body: SafeArea(child: RequestFailureView(
      error: state.error!, onRetry: () => ref.invalidate(createAgreementViewModelProvider(type)), wayOut: true,
    )));
    final currentStep = state.value?.currentStep ?? CreateAgreementStep.setup;
    final bool isFirstStep = currentStep == CreateAgreementStep.setup;

    Widget getCurrentStepWidget() {
      final CreateAgreementStep currentStep = state.value!.currentStep;
      return switch (currentStep) {
        CreateAgreementStep.setup => AgreementSetupStep(
          key: ValueKey(currentStep),
          type: type,
        ),
        CreateAgreementStep.additionalDetails => AdditionalDetailsStep(
          key: ValueKey(currentStep),
          type: type,
        ),
        CreateAgreementStep.review => AgreementReviewStep(
          key: ValueKey(currentStep),
          type: type,
        ),
        CreateAgreementStep.payment => PaymentOrchestratorView(
          key: ValueKey(currentStep),
          agreement: state.value!.agreement!,
        ),
        CreateAgreementStep.fundsSecured => FundsSecuredStep(
          key: ValueKey(currentStep),
          type: type,
        ),
        CreateAgreementStep.agreementCreated => AgreementCreatedStep(
          key: ValueKey(currentStep),
          type: type,
        ),
      };
    }

    void handleBack() {
      if (isFirstStep) {
        context.pop();
      } else {
        viewModel.moveStepBack();
      }
    }

    return AppOfflineBannerWrapper(
      child: Scaffold(
      backgroundColor: currentStep == .agreementCreated ? Colors.white : null,
      appBar:
          state.isLoading ||
              currentStep == .payment ||
              currentStep == .fundsSecured ||
              currentStep == .agreementCreated
          ? null
          : AppBar(
              titleSpacing: context.isMobile
                  ? Dimens.of(context).paddingScreenHorizontal
                  : Dimens.size.s0,
              titleTextStyle: context.typo.headlineSmall,
              automaticallyImplyLeading: false,
              title: context.isMobile
                  ? Builder(builder: (context) {
                      final stepNo = (state.value!.currentStep.index + 1).clamp(1, 3);
                      return Column(
                        crossAxisAlignment: .start,
                        children: [
                          Gap(Dimens.spacing.sp4),
                          Row(
                            children: [
                              IconButton(
                                padding: EdgeInsets.zero,
                                constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                                onPressed: handleBack,
                                icon: PhosphorIcon(
                                    isFirstStep ? PhosphorIconsRegular.x : PhosphorIconsRegular.arrowLeft, size: 22),
                              ),
                              Expanded(
                                child: Center(
                                  child: Text(
                                    currentStep == .review
                                        ? tr.reviewTitle
                                        : type.isSend
                                            ? tr.paySomeoneTitle
                                            : tr.requestPaymentTitle,
                                    style: context.typo.titleMedium,
                                  ),
                                ),
                              ),
                              Text(tr.stepNOf3('$stepNo'),
                                  style: context.typo.bodySmall.copyWith(color: context.color.grey600)),
                            ],
                          ),
                          Gap(Dimens.spacing.sp12),
                          Row(children: [
                            for (var i = 1; i <= 3; i++) ...[
                              if (i > 1) const Gap(4),
                              Expanded(
                                child: Container(
                                  height: 4,
                                  decoration: BoxDecoration(
                                    color: i <= stepNo ? AppColors.brandDeep : context.color.outline,
                                    borderRadius: BorderRadius.circular(4),
                                  ),
                                ),
                              ),
                            ],
                          ]),
                        ],
                      );
                    })
                  : Container(
                      width: double.infinity,
                      height: Dimens.size.s72,
                      padding: Dimens.of(context).edgeInsetsScreenHorizontal,
                      alignment: .centerLeft,
                      decoration: BoxDecoration(
                        border: .all(color: context.color.outline),
                      ),
                      child: Row(
                        mainAxisAlignment: .spaceBetween,
                        children: [
                          Text(l10n.agreements),
                          UserProfilePill(
                            profile: user,
                            // onTap: () => ProfileRoute().go(context),
                          ),
                        ],
                      ),
                    ),
              toolbarHeight: context.isMobile ? 72 : Dimens.size.s72,
            ),
      body: SafeArea(
        bottom: false,
        child: Stack(
          children: [
            // A first-timer is guided here, on the step they are on, not on a page of its own.
            Column(children: [
              FirstDealHintCard(step: currentStep, buyer: type.isSend),
              Expanded(child: getCurrentStepWidget()),
            ]),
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
