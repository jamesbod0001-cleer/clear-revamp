import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer/ui/core/widgets/payment_breakdown_card.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
// import 'package:cleer/config/assets.gen.dart';
import 'package:cleer/ui/core/localization/generated/app_localizations.dart';
import 'package:cleer_ui/themes/dimensions.dart';
import 'package:cleer_ui/themes/theme_utils.dart';
import 'package:cleer/ui/payment_orchestrator/view_model/payment_orchestrator_view_model.dart';
import 'package:cleer/ui/payment_orchestrator/widgets/buttons.dart';
import 'package:cleer/ui/payment_orchestrator/widgets/agreement_rejection_bottom_sheet.dart';
import 'package:cleer/ui/payment_orchestrator/widgets/step_header.dart';
import 'package:cleer/ui/cancel/cancel_widgets.dart' show CheckoutFeeNote, deliverySummaryLine;
import 'package:cleer/ui/core/format/naira.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';

class ChoosePaymentMethodStep extends ConsumerWidget {
  const ChoosePaymentMethodStep({super.key, required this.agreementId});
  final String agreementId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final state = ref.watch(paymentOrchestratorViewModelProvider(agreementId));
    final viewModel = ref.read(
      paymentOrchestratorViewModelProvider(agreementId).notifier,
    );

    final capabilities = ref.watch(paymentConfigurationProvider).value;
    final hostedCardEnabled = capabilities?['hostedCardEnabled'] == true;
    final internationalCard = capabilities?['internationalCardEnabled'] == true &&
        state.value?.agreement.currency == 'NGN';
    final agreement = state.value?.agreement;
    final cardExtra = agreement == null ? 0.0 : foreignCardExtra(agreement.amount);
    final methods = [
      if (hostedCardEnabled) _PaymentMethod(
        icon: PhosphorIcon(
          PhosphorIconsDuotone.creditCard,
          color: context.color.blue700,
        ),
        label: l10n.payWithCard,
        onTap: () => viewModel.payWithCard(),
      ),
      // A card from outside Nigeria costs more to take; the buyer chooses it and pays the difference, shown here.
      if (hostedCardEnabled && internationalCard) _PaymentMethod(
        icon: PhosphorIcon(
          PhosphorIconsDuotone.globeHemisphereWest,
          color: context.color.blue700,
        ),
        label: l10n.payForeignCard,
        description: l10n.foreignCardFee(naira(cardExtra), naira((agreement?.breakdown.buyerTotal ?? 0) + cardExtra)),
        onTap: () => viewModel.payWithCard(foreignCard: true),
      ),
      _PaymentMethod(
        icon: PhosphorIcon(
          PhosphorIconsDuotone.hash,
          color: context.color.blue700,
        ),
        label: l10n.payWithUSSD,
        onTap: () => viewModel.goTo(.payWithUSSD),
      ),
      _PaymentMethod(
        icon: PhosphorIcon(
          PhosphorIconsDuotone.bank,
          color: context.color.blue700,
        ),
        label: l10n.payWithBankTransfer,
        onTap: () => viewModel.goTo(.payWithBankTransfer),
      ),

      ///TODO: Hiding OPay for now because of its issues with refund
      // _PaymentMethod(
      //   icon: Assets.icons.opayLogo.svg(width: Dimens.size.s20),
      //   label: l10n.payWithOpay,
      //   onTap: viewModel.payWithOpay,
      // ),
    ];

    return PopScope(
      canPop: false,
      child: Stack(
        children: [
          Column(
            children: [
              StepHeader(title: l10n.secureYourPayment),
              Gap(Dimens.spacing.sp16),
              // v7 · say it before they pay: the gateway fee isn’t refundable when the buyer cancels.
              if (state.value?.agreement != null)
                Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  PaymentBreakdownCard(breakdown: state.value!.agreement.breakdown),
                  // What delivery is and who pays what on top: reviewed here, before any payment starts.
                  if (deliverySummaryLine(state.value!.agreement) case final line?)
                    Padding(padding: const EdgeInsets.only(top: 8), child: Text(line, style: context.typo.bodySmall.copyWith(color: context.color.grey700, height: 1.4))),
                  if (state.value!.agreement.breakdown.buyerFee > 0) CheckoutFeeNote(fee: state.value!.agreement.breakdown.buyerFee),
                ])),
              Gap(Dimens.spacing.sp24),
              ...methods.map(
                (method) => Padding(
                  padding: EdgeInsets.only(bottom: Dimens.spacing.sp12),
                  child: _PaymentMethodTile(method: method),
                ),
              ),
              Gap(Dimens.spacing.sp24),
              CancelPaymentButton(
                onPressed: () => AgreementRejectionBottomSheet.show(
                  context,
                  agreement: state.value!.agreement,
                  onConfirm: () => viewModel.handleRejectionFromPaymentFlow(),
                ),
              ),
            ],
          ),
          if (state.isLoading)
            Positioned.fill(
              child: Container(
                color: context.color.background,
                alignment: .center,
                child: CircularProgressIndicator(color: AppColors.secondary),
              ),
            ),
        ],
      ),
    );
  }
}

class _PaymentMethod {
  final Widget icon;
  final String label;
  final VoidCallback onTap;
  final String? description;

  const _PaymentMethod({
    required this.icon,
    required this.label,
    required this.onTap,
    this.description,
  });
}

class _PaymentMethodTile extends StatelessWidget {
  const _PaymentMethodTile({required this.method});

  final _PaymentMethod method;

  @override
  Widget build(BuildContext context) {
    return Material(
      clipBehavior: .antiAlias,
      color: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: .circular(Dimens.radius.r12), side: const BorderSide(color: AppColors.border)),
      child: InkWell(
        onTap: method.onTap,
        child: Padding(
          padding: .all(Dimens.padding.p12),
          child: Row(
            children: [
              method.icon,
              Gap(Dimens.spacing.sp8),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(
                      method.label,
                      style: context.typo.bodyMedium.copyWith(color: AppColors.grey1000),
                    ),
                    if (method.description != null)
                      Text(method.description!, style: context.typo.bodySmall),
                  ],
                ),
              ),
              PhosphorIcon(
                PhosphorIconsRegular.caretRight,
                color: context.color.blue700,
                size: Dimens.size.s20,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
