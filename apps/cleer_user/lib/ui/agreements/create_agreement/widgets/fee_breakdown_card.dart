import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/core/format/naira.dart';
import 'package:cleer/ui/core/widgets/payment_breakdown_card.dart';
import 'package:cleer/ui/core/localization/generated/app_localizations.dart';
import 'package:cleer_core/utils/fee_calculator.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';

/// Who pays the 2% payment fee: the buyer (sender), both, or the seller (recipient).
enum FeeBearer { sender, split, recipient }

/// The fee choice and the figures on the review step: a light segmented control for who pays the 2% payment fee,
/// then the shared white [PaymentBreakdownCard] so the numbers match every other screen.
class FeeBreakdownCard extends StatelessWidget {
  const FeeBreakdownCard({
    super.key,
    required this.amount,
    required this.counterpartyName,
    this.bearer = FeeBearer.sender,
    this.onBearerChanged,
    this.isRequest = false,
    this.delivery = 0,
  });

  /// A courier price the buyer chose while creating the deal. It joins the total and the payment fee is on both.
  final double delivery;

  final double amount;
  final String counterpartyName;
  final FeeBearer bearer;
  final ValueChanged<FeeBearer>? onBearerChanged;
  final bool isRequest;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;

    // One calculation for every screen, rounded the way the server rounds it.
    final b = PaymentBreakdown.of(item: amount, delivery: delivery, feeBearer: bearer.name.toUpperCase());
    final cleerFee = FeeCalculator.calculateCleerFee(amount);

    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        if (onBearerChanged != null) ...[
          Text(l10n.whoCoversTheGatewayFee, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, height: 1.3, color: AppColors.grey1000)),
          Gap(Dimens.spacing.sp8),
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(color: AppColors.surfaceSoft, borderRadius: BorderRadius.circular(10)),
            child: Row(children: [
              for (final (b, label) in [
                (FeeBearer.sender, isRequest ? l10n.buyer : l10n.me),
                (FeeBearer.split, l10n.split5050),
                (FeeBearer.recipient, isRequest ? l10n.me : l10n.seller),
              ])
                Expanded(
                  child: InkWell(
                    onTap: () => onBearerChanged!(b),
                    borderRadius: BorderRadius.circular(7),
                    child: Container(
                      height: 34,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: bearer == b ? Colors.white : Colors.transparent,
                        borderRadius: BorderRadius.circular(7),
                        border: bearer == b ? Border.all(color: AppColors.border) : null,
                      ),
                      child: Text(label, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, height: 1.3, color: bearer == b ? AppColors.secondary : AppColors.grey700)),
                    ),
                  ),
                ),
            ]),
          ),
          Gap(Dimens.spacing.sp12),
        ],
        PaymentBreakdownCard(breakdown: b, viewerIsBuyer: !isRequest),
        // Fee-2-Checkout: how the buyer can pay, under the total they will pay.
        if (!isRequest)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text(tr.buyPoweredBy, key: const Key('fee-powered-by'), style: const TextStyle(fontSize: 12, height: 1.3, color: AppColors.grey700)),
          ),
        // Cleer charges no service fee today; the line only appears if one is ever set.
        if (cleerFee > 0)
          Padding(
            padding: const EdgeInsets.only(top: 8),
            child: Text('${l10n.cleerServiceFee}: ${naira(cleerFee)}', style: const TextStyle(fontSize: 12, height: 1.3, color: AppColors.grey700)),
          ),
      ],
    );
  }
}
