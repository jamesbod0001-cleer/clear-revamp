import 'package:cleer/config/assets.gen.dart';
import 'package:cleer/ui/common/money_move_gate.dart';
import 'package:cleer/ui/service/service_deposit_screens.dart' show OrderTermsCard;
import 'package:cleer/ui/core/widgets/offline_money.dart';
import 'package:cleer/ui/core/format/naira.dart';
import 'package:cleer/ui/core/widgets/payment_breakdown_card.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/core/localization/user_error.dart';
import 'package:cleer/ui/core/widgets/request_failure_view.dart';
import 'package:cleer/domain/providers/agreement/agreement_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer_ui/generated/assets.gen.dart' as ui_assets;
import 'package:cleer_core/models/agreement/agreement.dart';
import 'package:cleer_core/models/agreement/agreement_enums.dart';
import 'package:cleer_core/models/charge/charge.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/agreements/accept_agreement/view_model/accept_agreement_view_model.dart';
import 'package:cleer/ui/agreements/create_agreement/view_model/create_agreement_view_model.dart';
import 'package:cleer/ui/core/localization/generated/app_localizations.dart';
import 'package:cleer_ui/themes/dimensions.dart';
import 'package:cleer_ui/themes/theme_utils.dart';
import 'package:cleer_ui/widgets/buttons/primary_button.dart';
import 'package:cleer_ui/widgets/status_circle_icon.dart';
import 'package:cleer/ui/payment_orchestrator/state/payment_orchestrator_state.dart';
import 'package:cleer/ui/payment_orchestrator/view_model/payment_orchestrator_view_model.dart';
import 'package:cleer/ui/payment_orchestrator/widgets/buttons.dart';
import 'package:cleer/ui/payment_orchestrator/widgets/agreement_rejection_bottom_sheet.dart';
import 'package:cleer/ui/payment_orchestrator/widgets/steps/choose_payment_method_step.dart';
import 'package:cleer/ui/payment_orchestrator/widgets/steps/continue_with_opay_step.dart';
import 'package:cleer/ui/payment_orchestrator/widgets/steps/loading_step.dart';
import 'package:cleer/ui/payment_orchestrator/widgets/steps/authorizing_web_view.dart';
import 'package:cleer/ui/payment_orchestrator/widgets/steps/pay_with_bank_transfer_step.dart';
import 'package:cleer/ui/payment_orchestrator/widgets/steps/pay_with_ussd_step.dart';
import 'package:cleer/ui/payment_orchestrator/widgets/steps/payment_not_secured_step.dart';
import 'package:flutter/material.dart';
import 'package:cleer/ui/payment_problems/payment_problem_screens.dart';
import 'package:gap/gap.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// The name of the payment page when it is opened on top of a deal (the deal's "Pay" button).
const payOverDealRouteName = 'pay-over-deal';

/// Leaves the payment page for [location]. Opened from a deal, the payment page sits on top of that deal page, so
/// going to the same deal changed nothing and the payment page stayed up: it is closed first.
void leavePayment(BuildContext context, String location, {Object? extra}) {
  final router = GoRouter.of(context);
  if (ModalRoute.of(context)?.settings.name == payOverDealRouteName) Navigator.of(context).pop();
  router.go(location, extra: extra);
}

/// The payment page. On a phone set to ask again before money moves, it opens behind the second check.
class PaymentOrchestratorView extends StatelessWidget {
  const PaymentOrchestratorView({super.key, required this.agreement});

  final Agreement agreement;

  @override
  Widget build(BuildContext context) =>
      MoneyMoveGate(reason: tr.moneyCheckPayReason, child: _PaymentPage(agreement: agreement));
}

class _PaymentPage extends ConsumerWidget {
  const _PaymentPage({required this.agreement});

  final Agreement agreement;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    ref.listen(paymentOrchestratorViewModelProvider(agreement.id!), (
      previous,
      next,
    ) {
      if (previous?.value?.agreement.status != next.value?.agreement.status) {
        if (next.value?.agreement.status == .cancelled ||
            next.value?.agreement.status == .rejected) {
          // Nothing is left to pay on a cancelled or declined deal, so leave the payment page for Home.
          leavePayment(context, HomeRoute().location);
        }
        if (next.value?.agreement.initiatorRole == .sender &&
            next.value?.agreement.status == .awaitingRecipient) {
          ref
              .read(createAgreementViewModelProvider(.send).notifier)
              .updateAgreement(next.value!.agreement);
          ref
              .read(createAgreementViewModelProvider(.send).notifier)
              .goTo(.fundsSecured);
        } else if (next.value?.agreement.initiatorRole == .recipient &&
            next.value?.agreement.status == .inProgress) {
          final shortCode = next.value!.agreement.shortCode;
          ref
              .read(acceptAgreementViewModelProvider(shortCode).notifier)
              .goToSuccessStep(next.value!.agreement);
        }
      }
    });
    final state = ref.watch(
      paymentOrchestratorViewModelProvider(agreement.id!),
    );
    if (state.isLoading) {
      return const Scaffold(body: Center(child: CircularProgressIndicator(color: AppColors.brandDeep)));
    }
    if (state.hasError) {
      return Scaffold(
        body: SafeArea(
          child: RequestFailureView(
            wayOut: true,
            error: state.error!,
            note: refusedBeforePayment(state.error!)
                ? null
                : tr.paymentUnconfirmedAdvice,
            onRetry: () => ref.invalidate(
              paymentOrchestratorViewModelProvider(agreement.id!),
            ),
          ),
        ),
      );
    }
    final confirmed = state.value!.agreement;
    if (const {
      AgreementStatus.funded,
      AgreementStatus.inProgress,
      AgreementStatus.readyForRelease,
      AgreementStatus.processingRelease,
      AgreementStatus.released,
      AgreementStatus.disputed,
    }.contains(confirmed.status)) {
      final l10n = AppLocalizations.of(context)!;
      return Scaffold(
        body: SafeArea(
          child: Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 480),
              child: SingleChildScrollView(
                padding: const EdgeInsets.all(24),
                child: Column(
                  mainAxisSize: MainAxisSize.min,
                  children: [
                    Assets.icons.cleerPrimaryLogo.svg(
                      key: const Key('paid-logo'),
                      height: 26,
                      semanticsLabel: tr.cleer,
                      colorFilter: const ColorFilter.mode(AppColors.secondary, BlendMode.srcIn),
                    ),
                    const SizedBox(height: 28),
                    const StatusCircleIcon(type: .secured),
                    const SizedBox(height: 24),
                    Text(
                      tr.paymentConfirmedTitle,
                      style: Theme.of(context).textTheme.headlineSmall,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 12),
                    // What the buyer was charged (item, any delivery and their share of the payment fee), then the split.
                    Text(tr.payConfirmedYouPaid, textAlign: TextAlign.center),
                    Text(
                      naira(confirmed.breakdown.buyerTotal),
                      key: const ValueKey('paid-total'),
                      style: context.typo.headlineMedium,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 12),
                    PaymentBreakdownCard(breakdown: confirmed.breakdown),
                    const SizedBox(height: 12),
                    Text(
                      tr.paymentConfirmedDetails,
                      textAlign: TextAlign.center,
                    ),
                    const SizedBox(height: 24),
                    FilledButton(
                      onPressed: () {
                        // The deal page underneath still holds the unpaid deal: have it read the paid one.
                        ref.invalidate(agreementDetailsProvider(confirmed.id!));
                        leavePayment(context, AgreementDetailsRoute(id: confirmed.id!).location, extra: confirmed);
                      },
                      child: Text(tr.viewDeal),
                    ),
                    TextButton(
                      onPressed: () => leavePayment(context, HomeRoute().location),
                      child: Text(l10n.home),
                    ),
                  ],
                ),
              ),
            ),
          ),
        ),
      );
    }
    final paymentEnvironment = ref.watch(paymentEnvironmentProvider);
    final paymentsReady =
        ref.watch(paymentConfigurationProvider).value?['paymentsReady'] !=
        false;
    final currentStep =
        state.value?.currentStep ?? PaymentOrchestratorStep.choosePaymentMethod;

    if (currentStep == PaymentOrchestratorStep.authorizing) {
      return AuthorizingWebView(
        key: const ValueKey('authorizing'),
        agreementId: agreement.id!,
        url:
            state.value!.ongoingCharge!.action.mapOrNull(
              redirect: (r) => r.url,
            ) ??
            '',
      );
    }

    if (state.isLoading &&
        currentStep == PaymentOrchestratorStep.paymentNotSecured) {
      return PopScope(
        canPop: false,
        child: Material(
          color: context.color.background,
          child: Center(child: CircularProgressIndicator(color: AppColors.brandDeep)),
        ),
      );
    }

    return Scaffold(
      body: SafeArea(
        bottom: false,
        child: CustomScrollView(
          slivers: [
            _OrchestratorHeader(agreement: confirmed),
            // A deposit order: the terms (what is paid when, and the cancel rules) are agreed here, before paying.
            if (confirmed.orderTerms?['kind'] == 'DEPOSIT')
              SliverToBoxAdapter(
                child: Padding(
                  padding: Dimens.mobile.edgeInsetsScreenHorizontal.copyWith(top: Dimens.spacing.sp12),
                  child: OrderTermsCard(agreement: confirmed, canCancel: false),
                ),
              ),
            SliverToBoxAdapter(
              child: Padding(
                padding: const EdgeInsets.all(16),
                child: paymentEnvironment.when(
                  // Setup not finished: say so plainly. Live: a short reminder that this is real money. Test
                  // environment: a small, neutral note so nobody thinks money moved.
                  data: (mode) => Text(
                    !paymentsReady
                        ? tr.paySetupPending
                        : mode == 'live'
                        ? tr.payEnvLive
                        : tr.payEnvTest,
                    key: const ValueKey('pay-env-note'),
                    textAlign: TextAlign.center,
                    style: !paymentsReady
                        ? null
                        : context.typo.bodySmall.copyWith(color: context.color.grey600),
                  ),
                  loading: () =>
                      const Center(child: CircularProgressIndicator(color: AppColors.brandDeep)),
                  error: (_, _) => TextButton(
                    onPressed: () => ref.invalidate(paymentEnvironmentProvider),
                    child: Text(tr.payModeCheckFailed),
                  ),
                ),
              ),
            ),

            SliverPadding(
              padding: Dimens.mobile.edgeInsetsScreenHorizontal.copyWith(
                bottom: Dimens.spacing.sp54,
              ),
              sliver: SliverToBoxAdapter(
                child: !paymentEnvironment.hasValue || !paymentsReady
                    ? const SizedBox.shrink()
                    : _StepSwitcher(
                        step: currentStep,
                        agreementId: agreement.id!,
                      ),
              ),
            ),

            SliverFillRemaining(
              hasScrollBody: false,
              child: Padding(
                padding: Dimens.mobile.edgeInsetsScreenHorizontal.copyWith(
                  bottom:
                      MediaQuery.of(context).padding.bottom +
                      Dimens.padding.p20,
                ),
                child: _OrchestratorFooter(
                  step: currentStep,
                  agreementId: agreement.id!,
                ),
              ),
            ),
          ],
        ),
      ),
    );
  }
}

class _OrchestratorHeader extends StatelessWidget {
  const _OrchestratorHeader({required this.agreement});
  final Agreement agreement;

  /// The deal's short name, as the prototype shows it: the description up to the first comma or colon.
  static String itemName(Agreement a) {
    final d = a.description.trim();
    final short = d.split(RegExp('[,:]')).first.trim();
    return short.isEmpty ? d : short;
  }

  @override
  Widget build(BuildContext context) {
    // What the buyer pays: item, any delivery and their share of the payment fee. The same total as the Pay button.
    final amount = naira(agreement.breakdown.buyerTotal);

    return SliverToBoxAdapter(
      child: Padding(
        padding: Dimens.mobile.edgeInsetsScreenHorizontal.copyWith(top: Dimens.spacing.sp24),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.stretch,
          children: [
            // Amount to pay on the left, what it's for on the right: the buyer's own details are never shown here.
            Container(
              key: const ValueKey('pay-header'),
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              decoration: BoxDecoration(gradient: AppColors.heroGradient, borderRadius: BorderRadius.circular(16)),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.center,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(tr.payAmountToPay, style: const TextStyle(fontSize: 12, color: AppColors.onHeroSoft)),
                        Text(amount, style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w600, color: AppColors.onHero, letterSpacing: -0.4)),
                      ],
                    ),
                  ),
                  const SizedBox(width: 12),
                  Flexible(
                    child: Column(
                      crossAxisAlignment: CrossAxisAlignment.end,
                      children: [
                        Text(tr.payToEscrowFor, style: const TextStyle(fontSize: 12, color: AppColors.onHeroSoft)),
                        Text(
                          itemName(agreement),
                          maxLines: 1,
                          overflow: TextOverflow.ellipsis,
                          textAlign: TextAlign.end,
                          style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.onHero),
                        ),
                      ],
                    ),
                  ),
                ],
              ),
            ),
            Gap(Dimens.spacing.sp8),
          ],
        ),
      ),
    );
  }
}

class _StepSwitcher extends StatelessWidget {
  const _StepSwitcher({required this.step, required this.agreementId});
  final PaymentOrchestratorStep step;
  final String agreementId;

  @override
  Widget build(BuildContext context) {
    final AppLocalizations l10n = AppLocalizations.of(context)!;
    return AnimatedSwitcher(
      duration: const Duration(milliseconds: 100),
      switchInCurve: Curves.easeInOut,
      switchOutCurve: Curves.easeInOut,
      child: switch (step) {
        PaymentOrchestratorStep.choosePaymentMethod => ChoosePaymentMethodStep(
          key: const ValueKey('choose'),
          agreementId: agreementId,
        ),
        PaymentOrchestratorStep.continueWithOpay => ContinueWithOpayStep(
          key: const ValueKey('opay'),
          agreementId: agreementId,
        ),
        PaymentOrchestratorStep.payWithBankTransfer => PayWithBankTransferStep(
          key: const ValueKey('payWithBankTransfer'),
          agreementId: agreementId,
        ),
        PaymentOrchestratorStep.payWithUSSD => PayWithUSSDStep(
          key: const ValueKey('ussd'),
          agreementId: agreementId,
        ),
        // Note: Authorizing is handled at the top level to fill the screen
        PaymentOrchestratorStep.redirecting => LoadingStep(
          key: const ValueKey('redirecting'),
          title: l10n.redirecting,
          loadingMessage: l10n.pleaseDontCloseThisScreenWeAreRedirectingYou,
        ),
        PaymentOrchestratorStep.securingYourPayment => LoadingStep(
          key: const ValueKey('securing'),
          title: l10n.securingYourPayment,
          loadingMessage:
              l10n.pleaseDontCloseThisScreenWeAreSafelyLockingYourFunds,
        ),
        PaymentOrchestratorStep.waitingForConfirmation => LoadingStep(
          key: const ValueKey('waiting'),
          title: l10n.waitingForConfirmation,
          loadingMessage:
              l10n.weWillUpdateThisScreenOnceYourBankConfirmsThePayment,
        ),
        PaymentOrchestratorStep.paymentNotSecured => PaymentNotSecuredStep(
          key: const ValueKey('failed'),
          agreementId: agreementId,
        ),
        _ => const SizedBox.shrink(),
      },
    );
  }
}

class _OrchestratorFooter extends ConsumerWidget {
  const _OrchestratorFooter({required this.step, required this.agreementId});
  final PaymentOrchestratorStep step;
  final String agreementId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;

    final state = ref.watch(paymentOrchestratorViewModelProvider(agreementId));
    final viewModel = ref.read(
      paymentOrchestratorViewModelProvider(agreementId).notifier,
    );

    return Column(
      mainAxisAlignment: MainAxisAlignment.end,
      children: [
        const OfflineMoneyNotice(OfflineMoney.pay),
        if (step == PaymentOrchestratorStep.paymentNotSecured) ...[
          // The advice is shown once, in the step above.
          PrimaryButton(
            onPressed: () => viewModel.retryPayment(),
            child: Text(l10n.retryPayment),
          ),
          // Cancelling happens in one place, the deal screen, with its rules and warnings.
          TextButton(
            onPressed: () => leavePayment(context, AgreementDetailsRoute(id: agreementId).location),
            child: Text(tr.viewDeal),
          ),
        ] else if (step == PaymentOrchestratorStep.waitingForConfirmation) ...[
          Text(
            tr.payWaitingSlowBank,
            textAlign: .center,
            style: context.typo.bodyMedium.copyWith(
              color: context.color.grey600,
            ),
          ),
          Gap(Dimens.spacing.sp24),
          PrimaryButton(
            onPressed: () => viewModel.verifyTransaction(),
            child: Text(tr.payCheckAgain),
          ),
          Gap(Dimens.spacing.sp12),
          ChangePaymentMethodButton(
            onPressed: () => viewModel.changePaymentMethod(),
          ),
          // The bank took the money but it hasn't arrived (Edge-Pay-Debited).
          if (state.value != null) TextButton(
            key: const Key('pay-debited'),
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (ctx) => DebitedScreen(
                  agreement: state.value!.agreement,
                  sentAt: state.value!.ongoingCharge?.createdAt?.toLocal() ?? DateTime.now(),
                  bank: state.value!.selectedUSSDBank?.name ?? state.value!.ongoingVirtualAccount?.bankName,
                  reference: state.value!.ongoingCharge?.reference,
                  onCheckAgain: () async {
                    Navigator.of(ctx).pop();
                    await viewModel.verifyTransaction();
                  },
                ))),
            child: Text(tr.buyDebitedLink),
          ),
          TextButton(
            onPressed: () => leavePayment(context, AgreementDetailsRoute(id: agreementId).location),
            child: Text(tr.viewDeal),
          ),
        ] else ...[
          if (!(step == PaymentOrchestratorStep.choosePaymentMethod ||
              step == .securingYourPayment ||
              step == .waitingForConfirmation ||
              step == .redirecting)) ...[
            Column(
              mainAxisSize: .min,
              children: [
                ...[
                  ChangePaymentMethodButton(
                    onPressed: () => viewModel.changePaymentMethod(),
                  ),
                  Gap(Dimens.spacing.sp16),
                ],
                CancelPaymentButton(
                  onPressed: () => AgreementRejectionBottomSheet.show(
                    context,
                    agreement: state.value!.agreement,
                    onConfirm: () => viewModel.handleRejectionFromPaymentFlow(),
                  ),
                ),
              ],
            ),
            Gap(Dimens.spacing.sp54),
          ],
          Material(
            borderRadius: BorderRadius.circular(Dimens.radius.r8),
            color: AppColors.brandTint,
            child: Padding(
              padding: EdgeInsets.all(Dimens.padding.p12),
              child: Row(
                children: [
                  ui_assets.Assets.images.shield.image(width: Dimens.size.s17),
                  Gap(Dimens.spacing.sp8),
                  Expanded(
                    child: Text(
                      l10n.fundsAreHeldSecurelyUntilYouConfirmRelease,
                      style: context.typo.bodyMedium.copyWith(
                        color: AppColors.secondary,
                      ),
                    ),
                  ),
                ],
              ),
            ),
          ),
        ],
      ],
    );
  }
}
