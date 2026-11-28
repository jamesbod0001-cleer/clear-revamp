import 'package:cleer/ui/core/localization/tr.dart';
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
          padding: const EdgeInsets.only(bottom: 8),
          child: Row(children: [
            Expanded(child: Text(k, style: const TextStyle(fontSize: 13, height: 1.3, color: Color(0xFFC2CBDE)))),
            Text(v, style: TextStyle(fontSize: 13, height: 1.3, color: vColor ?? const Color(0xFFC2CBDE))),
          ]),
        );

    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        if (onBearerChanged != null) ...[
          Text(l10n.whoCoversTheGatewayFee, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, height: 1.3, color: Color(0xFF424742))),
          Gap(Dimens.spacing.sp8),
          Container(
            padding: const EdgeInsets.all(4),
            decoration: BoxDecoration(color: const Color(0xFFF2F3F2), borderRadius: BorderRadius.circular(10)),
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
                      child: Text(label, style: TextStyle(fontSize: 13, fontWeight: FontWeight.w600, height: 1.3, color: bearer == b ? const Color(0xFF030551) : const Color(0xFF6D716D))),
                    ),
                  ),
                ),
            ]),
          ),
          Gap(Dimens.spacing.sp16),
        ],
        Container(
          padding: const EdgeInsets.all(14),
          decoration: BoxDecoration(color: const Color(0xFF030551), borderRadius: BorderRadius.circular(14)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            row(l10n.agreementAmount, naira(amount)),
            row(isRequest ? tr.reviewTheirShareOfFee : tr.reviewYourShareOfFee, naira(senderShare)),
            row(l10n.cleerServiceFee, cleerFee == 0 ? l10n.free : naira(cleerFee), vColor: cleerFee == 0 ? const Color(0xFF60E491) : null),
            Container(height: 1, color: const Color(0x33C2CBDE)),
            const Gap(8),
            Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              Expanded(child: Text(isRequest ? l10n.theyPay : l10n.youPay, style: const TextStyle(fontSize: 14, height: 1.3, color: Color(0xFFFAFAFA)))),
              Text(naira(senderPays), style: const TextStyle(fontSize: 24, fontWeight: FontWeight.w600, height: 1.2, color: Color(0xFFFAFAFA))),
            ]),
            const Gap(8),
            Text(
              l10n.counterpartyReceivesOnRelease(isRequest ? l10n.you : counterpartyName, naira(recipientGets)),
              style: const TextStyle(fontSize: 12, height: 1.3, color: Color(0xFFA3B1CC)),
            ),
          ]),
        ),
      ],
    );
  }
}
