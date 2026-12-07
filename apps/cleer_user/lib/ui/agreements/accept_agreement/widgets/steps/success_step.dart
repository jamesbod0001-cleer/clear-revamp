import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/core/format/naira.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer/ui/agreements/accept_agreement/view_model/accept_agreement_view_model.dart';
import 'package:cleer/ui/core/localization/generated/app_localizations.dart';
import 'package:cleer_ui/themes/dimensions.dart';
import 'package:cleer_ui/themes/theme_utils.dart';
import 'package:cleer_ui/widgets/buttons/primary_button.dart';
import 'package:cleer_ui/widgets/status_circle_icon.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class SuccessStep extends ConsumerWidget {
  const SuccessStep({super.key, required this.shortCode});
  final String shortCode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;

    final state = ref.watch(acceptAgreementViewModelProvider(shortCode));
    // final viewModel = ref.read(
    //   acceptAgreementViewModelProvider(shortCode).notifier,
    // );

    final agreement = state.value!.agreement!;
    final (title, body, payNow) = acceptedCopy(agreement, l10n);

    return PopScope(
      canPop: false,
      onPopInvokedWithResult: (didPop, result) {
        // If didPop is true, the screen is already closing.
        if (didPop) return;
        AgreementsRoute().go(context);
      },
      child: CustomScrollView(
        slivers: [
          SliverFillRemaining(
            hasScrollBody: false,
            child: Padding(
              padding: Dimens.mobile.edgeInsetsScreenHorizontal.copyWith(
                bottom: MediaQuery.of(context).padding.bottom,
              ),
              child: Column(
                children: [
                  const Spacer(flex: 148),
                  Gap(Dimens.spacing.sp48),
                  StatusCircleIcon(type: .successSecondary),
                  Gap(Dimens.spacing.sp48),
                  Text(
                    title,
                    style: context.typo.headlineSmall,
                    textAlign: .center,
                  ),
                  Gap(Dimens.spacing.sp12),
                  Text(
                    body,
                    style: context.typo.bodyMedium.copyWith(
                      color: context.color.grey600,
                    ),
                    textAlign: .center,
                  ),
                  const Spacer(flex: 231),
                  Gap(Dimens.spacing.sp20),
                  if (payNow) ...[
                    PrimaryButton(
                      onPressed: () => ref.read(acceptAgreementViewModelProvider(shortCode).notifier).goToPayment(),
                      child: Text(tr.pay(naira(agreement.breakdown.buyerTotal))),
                    ),
                    Gap(Dimens.spacing.sp12),
                    OutlinedButton(
                      onPressed: () => AgreementDetailsRoute(id: agreement.id!, $extra: agreement).go(context),
                      child: Text(l10n.viewAgreement),
                    ),
                  ] else
                    PrimaryButton(
                      onPressed: () {
                        AgreementDetailsRoute(
                          id: agreement.id!,
                          $extra: agreement,
                        ).go(context);
                      },
                      child: Text(l10n.viewAgreement),
                    ),
                  Gap(Dimens.spacing.sp12),
                  TextButton(
                    onPressed: () {
                      HomeRoute().go(context);
                    },
                    child: Text(l10n.goToDashboard),
                  ),
                  Gap(Dimens.spacing.sp20),
                ],
              ),
            ),
          ),
        ],
      ),
    );
  }
}

/// What the person who just accepted is told, worded for them. On this screen the viewer is never the deal's maker:
/// a buyer accepting a seller's request, or a seller accepting a buyer's offer. Third value: the buyer can pay now.
(String, String, bool) acceptedCopy(Agreement agreement, AppLocalizations l10n) {
  final viewerIsBuyer = agreement.initiatorRole == InitiatorRole.recipient;
  final seller = (agreement.recipientName ?? agreement.recipient?.firstName ?? tr.theSeller).split(' ').first;
  final buyer = (agreement.senderName ?? agreement.sender?.firstName ?? tr.theBuyer).split(' ').first;
  if (agreement.status == AgreementStatus.awaitingFunding || agreement.status == AgreementStatus.awaitingRecipient) {
    if (viewerIsBuyer) {
      final total = naira(agreement.breakdown.buyerTotal);
      if (agreement.needsDeliveryAddress) return (tr.acceptedRequestTitle, tr.acceptedAddAddressBody(seller), false);
      if (agreement.hasDeliveryAddress && agreement.deliveryChoice == null) return (tr.acceptedRequestTitle, tr.acceptedSellerPricingBody(seller), false);
      return (tr.acceptedPayNowTitle(total), tr.acceptedPayNowBody(seller), true);
    }
    return (tr.acceptedOfferTitle, tr.acceptedOfferBody(buyer, naira(agreement.amount)), false);
  }
  return agreement.initiatorRole == InitiatorRole.sender
      ? (l10n.paymentSecuredSuccessfully, l10n.thePaymentIsNowHeldSecurelyYouWillReceiveFundsOnceTheAgreedConditionsAreMet, false)
      : (l10n.agreementWithAccountIsActive(seller), l10n.yourFundsAreSecurelyHeldYouRemainInControlMoneyIsOnlyReleasedWhenYouApprove, false);
}
