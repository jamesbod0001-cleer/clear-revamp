import 'package:cleer/ui/core/localization/generated/app_localizations.dart';
import 'package:cleer_core/utils/fee_calculator.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:intl/intl.dart';

/// Who absorbs the 2% gateway fee. Requires an Agreement.feeBearer field
/// server-side (see HANDOFF.md) — until then, pass FeeBearer.sender.
enum FeeBearer { sender, split, recipient }

/// Gap 04 — one place that explains every naira before the user pays.
class FeeBreakdownCard extends StatelessWidget {
  const FeeBreakdownCard({
    super.key,
    required this.amount,
    required this.counterpartyName,
    this.bearer = FeeBearer.sender,
    this.onBearerChanged,
    this.isRequest = false,
  });

  final double amount;
  final String counterpartyName;
  final FeeBearer bearer;
  final ValueChanged<FeeBearer>? onBearerChanged;
  final bool isRequest;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final fmt = NumberFormat('#,###.##');
    String naira(double v) => '${l10n.nairaSign}${fmt.format(v)}';

    final cleerFee = FeeCalculator.calculateCleerFee(amount);
    final gatewayFee = FeeCalculator.calculateGatewayFee(FeeCalculator.calculateChargeAmount(amount));
    final senderShare = switch (bearer) {
      FeeBearer.sender => gatewayFee,
      FeeBearer.split => gatewayFee / 2,
      FeeBearer.recipient => 0.0,
    };
    final senderPays = amount + cleerFee + senderShare;
    final recipientGets = amount - (gatewayFee - senderShare);

    Widget row(String k, String v, {Color? vColor}) => Padding(
          padding: EdgeInsets.symmetric(vertical: Dimens.padding.p4),
          child: Row(children: [
            Expanded(child: Text(k, style: context.typo.bodySmall.copyWith(color: context.color.blue200))),
            Text(v, style: context.typo.bodyMedium.copyWith(color: vColor ?? context.color.white)),
          ]),
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (onBearerChanged != null) ...[
          Text(l10n.whoCoversTheGatewayFee, style: context.typo.titleSmall),
          Gap(Dimens.spacing.sp8),
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(color: context.color.grayComponent, borderRadius: BorderRadius.circular(10)),
            child: Row(children: [
              for (final (b, label) in [
                (FeeBearer.sender, isRequest ? l10n.them : l10n.me),
                (FeeBearer.split, l10n.split5050),
                (FeeBearer.recipient, isRequest ? l10n.me : l10n.recipient),
              ])
                Expanded(
                  child: InkWell(
                    onTap: () => onBearerChanged!(b),
                    borderRadius: BorderRadius.circular(7),
                    child: Container(
                      height: 34,
                      alignment: Alignment.center,
                      decoration: BoxDecoration(
                        color: bearer == b ? context.color.white : Colors.transparent,
                        borderRadius: BorderRadius.circular(7),
                      ),
                      child: Text(label,
                          style: context.typo.labelMedium.copyWith(
                              color: bearer == b ? context.color.secondary : context.color.grey600)),
                    ),
                  ),
                ),
            ]),
          ),
          Gap(Dimens.spacing.sp16),
        ],
        Container(
          padding: EdgeInsets.all(Dimens.padding.p16),
          decoration: BoxDecoration(
            color: context.color.secondary,
            borderRadius: BorderRadius.circular(Dimens.radius.r12),
          ),
          child: Column(children: [
            row(l10n.agreementAmount, naira(amount)),
            row(l10n.gatewayFeePercent(2), naira(senderShare)),
            row(l10n.cleerServiceFee, cleerFee == 0 ? l10n.free : naira(cleerFee),
                vColor: cleerFee == 0 ? context.color.primary : null),
            Divider(color: context.color.white.withValues(alpha: .15), height: Dimens.spacing.sp20),
            Row(children: [
              Expanded(child: Text(isRequest ? l10n.theyPay : l10n.youPay,
                  style: context.typo.bodyMedium.copyWith(color: context.color.white))),
              Text(naira(senderPays), style: context.typo.headlineSmall.copyWith(color: context.color.white)),
            ]),
            Gap(Dimens.spacing.sp4),
            Align(
              alignment: Alignment.centerLeft,
              child: Text(
                l10n.counterpartyReceivesOnRelease(isRequest ? l10n.you : counterpartyName, naira(recipientGets)),
                style: context.typo.bodySmall.copyWith(color: context.color.blue300),
              ),
            ),
          ]),
        ),
      ],
    );
  }
}
