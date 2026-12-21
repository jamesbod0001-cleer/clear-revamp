import 'package:cleer/domain/providers/v5/v5_providers.dart' show DeliveryState;
import 'package:cleer/ui/core/format/naira.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/theme_utils.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:intl/intl.dart';

/// Whether the seller's deal page leads with "Paid & locked": a goods deal they sell, paid, nothing sent yet.
bool showsPaidLocked(Agreement a, {required bool isSeller, required DeliveryState? delivery}) =>
    isSeller &&
    a.category == AgreementCategory.physicalGoods &&
    a.status == AgreementStatus.funded &&
    delivery != null &&
    delivery.shipment == null &&
    !delivery.bookingPending;

/// "0803 *** 4417" from any Nigerian form of the number (+234…, 234…, 0…). Null when it isn't one.
String? maskNigerianPhone(String? raw) {
  final d = (raw ?? '').replaceAll(RegExp(r'[^0-9]'), '');
  final local = d.startsWith('234') && d.length == 13 ? '0${d.substring(3)}' : d.length == 10 ? '0$d' : d;
  if (!RegExp(r'^0[789]\d{9}$').hasMatch(local)) return null;
  return '${local.substring(0, 4)} *** ${local.substring(7)}';
}

/// Prototype "Paid & locked" (seller): the buyer's money is confirmed by Cleer and held, where it goes, and the one
/// button that starts the booking flow (Delivery → MarkAsShippedView).
class PaidLockedCard extends StatelessWidget {
  const PaidLockedCard({super.key, required this.agreement, required this.delivery, required this.onShip});
  final Agreement agreement;
  final DeliveryState delivery;
  final VoidCallback onShip;

  @override
  Widget build(BuildContext context) {
    final place = delivery.buyerAddress;
    String text(Object? v) => v is String ? v.trim() : '';
    final addressLines = place == null
        ? const <String>[]
        : [
            text(place['name']),
            text(place['address']),
            [place['city'], place['state']].map(text).where((v) => v.isNotEmpty).join(', '),
          ].where((l) => l.isNotEmpty).toSet().toList();
    final landmark = place == null ? '' : text(place['landmark']);
    // The number shows only when Cleer checked it (the buyer's verified number, or a guest's texted code).
    final phone = place != null && delivery.buyerPhoneChecked ? maskNigerianPhone(text(place['phone'])) : null;
    final small = context.typo.bodySmall.copyWith(color: AppColors.grey800, height: 1.4);
    return Container(
      key: const Key('paid-locked'),
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: AppColors.success.withValues(alpha: 0.35))),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          const PhosphorIcon(PhosphorIconsFill.lockSimple, size: 18, color: AppColors.success),
          const Gap(8),
          Expanded(child: Text(tr.paidLockedTitle, style: context.typo.titleMedium.copyWith(color: AppColors.success, fontWeight: FontWeight.w700))),
          Text(naira(agreement.breakdown.escrow), key: const Key('paid-locked-amount'), style: context.typo.titleMedium.copyWith(color: AppColors.grey1000, fontWeight: FontWeight.w700)),
        ]),
        const Gap(4),
        Text(
          delivery.fundedAt == null ? tr.paidLockedConfirmed('').replaceAll(' · ', '').trim() : tr.paidLockedConfirmed(DateFormat('d MMM, h:mm a').format(delivery.fundedAt!)),
          key: const Key('paid-locked-confirmed'),
          style: context.typo.bodySmall.copyWith(color: AppColors.grey600),
        ),
        const Gap(10),
        Text(tr.paidLockedReal, style: small.copyWith(fontWeight: FontWeight.w600)),
        if (addressLines.isNotEmpty || (delivery.deliveryArea ?? '').isNotEmpty) ...[
          const Gap(12),
          Container(
            key: const Key('paid-locked-address'),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: AppColors.surfaceMuted, borderRadius: BorderRadius.circular(12)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(tr.shipDeliverTo, style: context.typo.labelSmall.copyWith(color: AppColors.grey600, fontWeight: FontWeight.w600)),
              const Gap(4),
              if (addressLines.isNotEmpty) ...[
                SelectableText(addressLines.join('\n'), style: context.typo.bodyMedium.copyWith(color: AppColors.grey1000, height: 1.4)),
                if (landmark.isNotEmpty) Text(tr.paidLockedLandmark(landmark), style: small),
                if (phone != null) Text(tr.paidLockedNumberChecked(phone), key: const Key('paid-locked-phone'), style: small),
              ] else
                Text(tr.paidLockedGoingTo(delivery.deliveryArea!), style: small),
            ]),
          ),
        ],
        // "If the buyer refuses delivery" (amplify/functions/shared/door-outcome.ts): only when a delivery fee was paid
        // with the item, since that fee is what a refusal by the buyer's own choice keeps out of their refund.
        if (delivery.refusalDeliveryFee > 0) ...[
          const Gap(12),
          Container(
            key: const Key('paid-locked-refuse-slot'),
            padding: const EdgeInsets.all(12),
            decoration: BoxDecoration(color: AppColors.surfaceMuted, borderRadius: BorderRadius.circular(12)),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const PhosphorIcon(PhosphorIconsRegular.arrowUUpLeft, size: 16, color: AppColors.grey700),
              const Gap(8),
              Expanded(child: Text(tr.paidLockedRefuse(naira(delivery.refusalDeliveryFee)), style: small)),
            ]),
          ),
        ] else
          const SizedBox.shrink(key: Key('paid-locked-refuse-slot')),
        const Gap(14),
        SizedBox(
          height: 48,
          child: FilledButton(
            key: const Key('paid-locked-ship'),
            style: FilledButton.styleFrom(backgroundColor: AppColors.primary, foregroundColor: AppColors.green1000, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
            onPressed: onShip,
            child: Text(tr.paidLockedBookRider, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
          ),
        ),
      ]),
    );
  }
}
