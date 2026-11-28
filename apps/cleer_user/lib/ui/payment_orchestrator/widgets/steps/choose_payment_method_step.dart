import 'package:cleer/domain/providers/v5/v5_providers.dart';
// import 'package:cleer/config/assets.gen.dart';
import 'package:cleer/ui/core/localization/generated/app_localizations.dart';
import 'package:cleer_ui/themes/dimensions.dart';
import 'package:cleer_ui/themes/theme.dart';
import 'package:cleer_ui/themes/theme_utils.dart';
import 'package:cleer/ui/payment_orchestrator/view_model/payment_orchestrator_view_model.dart';
import 'package:cleer/ui/payment_orchestrator/widgets/buttons.dart';
import 'package:cleer/ui/payment_orchestrator/widgets/agreement_rejection_bottom_sheet.dart';
import 'package:cleer/ui/payment_orchestrator/widgets/step_header.dart';
import 'package:cleer/ui/cancel/cancel_widgets.dart' show CheckoutFeeNote;
import 'package:cleer_core/cleer_core.dart' show FeeCalculator;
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
    final methods = [
      if (hostedCardEnabled) _PaymentMethod(
        icon: PhosphorIcon(
          PhosphorIconsDuotone.creditCard,
          color: context.color.blue700,
        ),
        label: internationalCard ? l10n.payWithLocalOrInternationalCard : l10n.payWithCard,
        description: internationalCard ? l10n.internationalCardCheckoutNote : null,
        onTap: viewModel.payWithCard,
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
              // v7 · say it before they pay: the gateway fee isn’t refundable when the buyer cancels.
              if (state.value?.agreement != null)
                Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: CheckoutFeeNote(fee: FeeCalculator.calculateTotalFee(state.value!.agreement.amount))),
              Gap(Dimens.spacing.sp40),
              ...methods.map(
                (method) => Padding(
                  padding: EdgeInsets.only(bottom: Dimens.spacing.sp12),
                  child: _PaymentMethodTile(method: method),
                ),
              ),
              Gap(Dimens.spacing.sp46),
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
                child: CircularProgressIndicator(),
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
      color: context.color.grayComponent,
      borderRadius: .circular(Dimens.radius.r8),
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
                      style: context.typo.bodyMedium.copyWith(
                        color: context.color.grey800,
                        fontWeight: AppFontWeights.regular,
                      ),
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
