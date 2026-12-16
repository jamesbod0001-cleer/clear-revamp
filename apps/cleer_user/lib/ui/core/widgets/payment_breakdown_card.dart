import 'package:cleer/ui/core/format/naira.dart';
import 'package:cleer/domain/providers/proposals/proposals_provider.dart' show FeeOffer;
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer_core/utils/fee_calculator.dart';
import 'package:flutter/material.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';

/// ₦ with thousands separators and kobo only when there are any.
/// The app's one amount format (₦85,250.50, ₦85,250), so the card matches the header and the Pay button.
String breakdownNaira(num value) => naira(value);

/// The one place a deal's money is laid out before anyone pays: item, delivery, payment fee and the total.
/// The buyer sees what they pay; the seller sees what they receive. Figures come from [PaymentBreakdown] only.
class PaymentBreakdownCard extends StatelessWidget {
  const PaymentBreakdownCard({super.key, required this.breakdown, this.viewerIsBuyer = true, this.deliveryNote, this.deliveryToSeller = false, this.freeDeal});
  /// Fee-2 proposal (off until switched on): this is one of the buyer's free deals, "Free · deal 3 of your first 5".
  final FeeOffer? freeDeal;

  final PaymentBreakdown breakdown;
  final bool viewerIsBuyer;

  /// The delivery fee is for the seller's own rider (the deal's delivery choice is 'SELF'), so the seller gets it:
  /// their note says so instead of "paid to the courier, not to you".
  final bool deliveryToSeller;

  /// Shown under the delivery line when there is no courier fee in the total, such as "You pay the rider separately".
  final String? deliveryNote;

  static const _ink = AppColors.grey1000, _muted = AppColors.grey600, _line = AppColors.surfaceSoft, _navy = AppColors.secondary, _green = AppColors.green700;

  @override
  Widget build(BuildContext context) {
    final b = breakdown;
    Widget row(String label, String value, {Color? valueColor, String? note}) => Padding(
          padding: const EdgeInsets.symmetric(vertical: 6),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Expanded(child: Text(label, style: const TextStyle(fontSize: 14, height: 1.3, color: _muted))),
              const SizedBox(width: 16),
              Text(value, style: TextStyle(fontSize: 14, height: 1.3, fontWeight: FontWeight.w600, color: valueColor ?? _ink)),
            ]),
            if (note != null)
              Padding(padding: const EdgeInsets.only(top: 2), child: Text(note, style: const TextStyle(fontSize: 12, height: 1.35, color: _muted))),
          ]),
        );
    final hasDelivery = b.delivery > 0;
    final rows = <Widget>[
      row(hasDelivery ? tr.breakdownItem : tr.agreementAmount, breakdownNaira(b.item)),
      if (hasDelivery)
        row(tr.delivery, breakdownNaira(b.delivery), note: viewerIsBuyer ? null : (deliveryToSeller ? tr.breakdownDeliveryOwnRider : tr.breakdownDeliveryToCourier))
      else if (deliveryNote != null)
        row(tr.delivery, '—', note: deliveryNote),
      if (b.feeWaived && freeDeal != null)
        row(tr.breakdownPaymentFeeRate, tr.feeFreeDealOf(freeDeal!.dealNo, freeDeal!.of), valueColor: _green)
      else if (b.feeWaived)
        row(tr.breakdownPaymentFeeRate, tr.free, valueColor: _green, note: tr.breakdownFeeCovered)
      else if (viewerIsBuyer)
        row(tr.breakdownPaymentFeeRate, breakdownNaira(b.buyerFee),
            note: b.sellerFee > 0 ? tr.breakdownSellerFeeShare(breakdownNaira(b.sellerFee)) : null)
      else ...[
        row(tr.breakdownBuyerPays, breakdownNaira(b.buyerTotal)),
        row(tr.breakdownYourFeeShare, b.sellerFee > 0 ? '−${breakdownNaira(b.sellerFee)}' : breakdownNaira(0)),
        // What the bank charges to send the payout: taken from the payout, so "You receive" is what arrives.
        if (b.sendCost > 0) row(tr.breakdownBankCharge, '−${breakdownNaira(b.sendCost)}'),
      ],
    ];
    return Container(
      key: const ValueKey('payment-breakdown'),
      padding: const EdgeInsets.fromLTRB(16, 10, 16, 14),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: AppColors.border)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        ...rows,
        const Padding(padding: EdgeInsets.symmetric(vertical: 6), child: Divider(height: 1, thickness: 1, color: _line)),
        Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
          Expanded(child: Text(viewerIsBuyer ? tr.youPay : tr.breakdownYouReceive, style: const TextStyle(fontSize: 14, height: 1.3, color: _ink))),
          const SizedBox(width: 16),
          Text(breakdownNaira(viewerIsBuyer ? b.buyerTotal : b.sellerReceives),
              key: const ValueKey('payment-breakdown-total'),
              style: const TextStyle(fontSize: 22, height: 1.2, fontWeight: FontWeight.w600, color: _navy)),
        ]),
        const Padding(padding: EdgeInsets.only(top: 8), child: Text('Payment fees shown here apply to this transaction, not a monthly subscription.', style: TextStyle(fontSize: 12, color: _muted))),
      ]),
    );
  }
}
