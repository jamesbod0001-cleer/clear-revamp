import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer/ui/core/widgets/payment_breakdown_card.dart';
import 'package:cleer/ui/core/widgets/refuse_delivery_note.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/domain/providers/proposals/proposals_provider.dart' show feeOfferProvider;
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
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:cleer/domain/providers/saved_cards/saved_cards_provider.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer/ui/payment_problems/pay_help_screens.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/routing/routes.dart';

class ChoosePaymentMethodStep extends HookConsumerWidget {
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
    // Saved cards (amplify/functions/shared/saved-cards.ts): listed above a new card when the server allows them now.
    final saveCard = useState(false);
    final savedOffer = hostedCardEnabled ? ref.watch(savedCardsProvider).value : null;
    final buyerTotal = agreement?.breakdown.buyerTotal ?? 0;
    final savedCards = agreement?.currency == 'NGN' ? savedOffer?.offeredFor(buyerTotal) ?? const <SavedCard>[] : const <SavedCard>[];
    final savedNote = viewModel.savedCardNotice ??
        (savedOffer == null || !savedOffer.enabled || savedOffer.cards.isEmpty || savedCards.isNotEmpty
            ? null
            : !savedOffer.usable
                ? tr.savedCardsHeld
                : buyerTotal > savedOffer.maxChargeNaira
                    ? tr.savedCardsOverLimit(naira(savedOffer.maxChargeNaira))
                    : null);
    final methods = [
      for (final card in savedCards)
        _PaymentMethod(
          key: ValueKey('saved-card-${card.id}'),
          icon: PhosphorIcon(PhosphorIconsDuotone.creditCard, color: AppColors.brandDeep),
          label: card.label,
          description: tr.savedCardExpires(card.expiry),
          onTap: () => viewModel.payWithSavedCard(card),
        ),
      if (hostedCardEnabled) _PaymentMethod(
        key: const ValueKey('new-card'),
        icon: PhosphorIcon(
          PhosphorIconsDuotone.creditCard,
          color: AppColors.brandDeep,
        ),
        label: savedCards.isEmpty ? l10n.payWithCard : tr.useNewCard,
        onTap: () => viewModel.payWithCard(saveCard: saveCard.value),
        // Off unless the buyer ticks it. The card is kept only after Flutterwave has verified the payment.
        below: savedOffer?.enabled == true
            ? CheckboxListTile(
                key: const ValueKey('save-card-checkbox'),
                value: saveCard.value,
                onChanged: (v) => saveCard.value = v ?? false,
                controlAffinity: ListTileControlAffinity.leading,
                contentPadding: EdgeInsets.zero,
                dense: true,
                title: Text(tr.saveCardForNextTime, style: context.typo.bodyMedium),
                subtitle: Text(tr.saveCardForNextTimeSub, style: context.typo.bodySmall),
              )
            : null,
      ),
      // A card from outside Nigeria costs more to take; the buyer chooses it and pays the difference, shown here.
      if (hostedCardEnabled && internationalCard) _PaymentMethod(
        icon: PhosphorIcon(
          PhosphorIconsDuotone.globeHemisphereWest,
          color: AppColors.brandDeep,
        ),
        label: l10n.payForeignCard,
        description: l10n.foreignCardFee(naira(cardExtra), naira((agreement?.breakdown.buyerTotal ?? 0) + cardExtra)),
        // The cost line by line first, with a naira transfer as the cheaper way (PayPath-Foreign).
        onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (ctx) => ForeignCardScreen(
              breakdown: agreement!.breakdown,
              extra: cardExtra,
              onOpen: () {
                Navigator.of(ctx).pop();
                viewModel.payWithCard(foreignCard: true);
              },
              onNairaTransfer: () {
                Navigator.of(ctx).pop();
                viewModel.goTo(.payWithBankTransfer);
              },
            ))),
      ),
      _PaymentMethod(
        icon: PhosphorIcon(
          PhosphorIconsDuotone.hash,
          color: AppColors.brandDeep,
        ),
        label: l10n.payWithUSSD,
        onTap: () => viewModel.goTo(.payWithUSSD),
      ),
      _PaymentMethod(
        icon: PhosphorIcon(
          PhosphorIconsDuotone.bank,
          color: AppColors.brandDeep,
        ),
        label: l10n.payWithBankTransfer,
        onTap: () => viewModel.goTo(.payWithBankTransfer),
      ),

      // OPay stays off until refunds to OPay work: the backend reports `opayEnabled` when it may be offered.
      if (capabilities?['opayEnabled'] == true) _PaymentMethod(
        icon: PhosphorIcon(
          PhosphorIconsDuotone.deviceMobile,
          color: AppColors.brandDeep,
        ),
        label: tr.buyPayBankApp,
        onTap: viewModel.payWithOpay,
      ),
    ];

    // Nothing has been paid on this step, so the buyer can close it and go back to the deal. Only while a payment
    // is being started is leaving held back.
    return PopScope(
      canPop: !state.isLoading,
      child: Stack(
        children: [
          Column(
            children: [
              StepHeader(title: l10n.secureYourPayment),
              Gap(Dimens.spacing.sp16),
              // v7 · say it before they pay: the gateway fee isn’t refundable when the buyer cancels.
              if (state.value?.agreement != null)
                Padding(padding: const EdgeInsets.symmetric(horizontal: 16), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  PaymentBreakdownCard(breakdown: state.value!.agreement.breakdown, freeDeal: ref.watch(feeOfferProvider(agreementId)).value),
                  // What delivery is and who pays what on top: reviewed here, before any payment starts.
                  if (deliverySummaryLine(state.value!.agreement) case final line?)
                    Padding(padding: const EdgeInsets.only(top: 8), child: Text(line, style: context.typo.bodySmall.copyWith(color: context.color.grey700, height: 1.4))),
                  if (state.value!.agreement.breakdown.buyerFee > 0) CheckoutFeeNote(fee: state.value!.agreement.breakdown.buyerFee),
                  // Who keeps the delivery fee if the buyer refuses the parcel: said before paying, not at the door.
                  if (state.value!.agreement.breakdown.delivery > 0)
                    Padding(padding: const EdgeInsets.only(top: 8), child: RefuseDeliveryNote(fee: state.value!.agreement.breakdown.delivery)),
                ])),
              Gap(Dimens.spacing.sp24),
              if (savedNote != null)
                Padding(
                  padding: EdgeInsets.only(bottom: Dimens.spacing.sp12),
                  child: Text(savedNote, key: const ValueKey('saved-card-note'), style: context.typo.bodySmall.copyWith(color: context.color.grey700, height: 1.4)),
                ),
              ...methods.map(
                (method) => Padding(
                  padding: EdgeInsets.only(bottom: Dimens.spacing.sp12),
                  child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                    _PaymentMethodTile(method: method),
                    ?method.below,
                  ]),
                ),
              ),
              // For a buyer used to paying on delivery (Edge-Del-See-First).
              if (agreement != null && agreement.category == .physicalGoods)
                TextButton(
                  key: const Key('see-before-paying'),
                  onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (ctx) => SeeBeforePayingScreen(
                        onPay: () => Navigator.of(ctx).pop(),
                        onMeetInstead: agreement.chatAccepted && agreement.id != null
                            ? () {
                                Navigator.of(ctx).pop();
                                AgreementChatRoute(id: agreement.id!).push(context);
                              }
                            : null,
                      ))),
                  child: Text(tr.buySeeFirstLink),
                ),
              Gap(Dimens.spacing.sp12),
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
                child: CircularProgressIndicator(color: AppColors.brandDeep),
              ),
            ),
        ],
      ),
    );
  }
}

class _PaymentMethod {
  final Key? key;
  final Widget icon;
  final String label;
  final VoidCallback onTap;
  final String? description;
  final Widget? below;

  const _PaymentMethod({
    this.key,
    required this.icon,
    required this.label,
    required this.onTap,
    this.description,
    this.below,
  });
}

class _PaymentMethodTile extends StatelessWidget {
  const _PaymentMethodTile({required this.method});

  final _PaymentMethod method;

  @override
  Widget build(BuildContext context) {
    return Material(
      key: method.key,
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
                color: AppColors.brandDeep,
                size: Dimens.size.s20,
              ),
            ],
          ),
        ),
      ),
    );
  }
}
