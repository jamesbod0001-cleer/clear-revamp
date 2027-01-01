import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/core/format/naira.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart' show RiderPayment;
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';

/// The seller asked the buyer to add money for delivery because courier prices rose. The buyer pays it like any deal.
class DeliveryTopUpCard extends StatelessWidget {
  const DeliveryTopUpCard({super.key, required this.payment, required this.isSeller, this.onDecline});
  final RiderPayment payment;
  final bool isSeller;
  /// The buyer won't pay the extra: the seller is told and picks another way.
  final VoidCallback? onDecline;
  @override
  Widget build(BuildContext context) {
    final amount = naira(payment.amount);
    final text = payment.paid ? tr.topUpPaid(amount) : isSeller ? tr.topUpWaitingSeller(amount) : tr.topUpAwaitingBuyer(amount);
    return Container(
      key: const ValueKey('delivery-top-up'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: context.color.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: context.color.blue300)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          PhosphorIcon(PhosphorIconsFill.package, size: 18, color: context.color.secondary),
          const Gap(8),
          Expanded(child: Text(tr.topUpTitle, style: context.typo.titleSmall)),
          Text(amount, style: context.typo.titleSmall),
        ]),
        const Gap(6),
        Text(text, style: context.typo.bodySmall.copyWith(color: context.color.grey800)),
        if (!isSeller && payment.awaitingFunding) ...[
          const Gap(10),
          SizedBox(width: double.infinity, child: FilledButton(onPressed: () => AgreementDetailsRoute(id: payment.id).push(context), child: Text(tr.topUpPay(amount)))),
          if (onDecline != null) SizedBox(width: double.infinity, child: TextButton(key: const ValueKey('act:declineTopUp'), onPressed: onDecline, child: Text(tr.topUpDecline))),
        ],
      ]),
    );
  }
}
