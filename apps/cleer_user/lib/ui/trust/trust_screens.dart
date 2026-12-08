import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/fees/fee_plan_screen.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/kyc/widgets/limit_gate.dart' show naira;
import 'package:cleer_core/config/cleer_rules.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:intl/intl.dart';

Widget _page(BuildContext context, String title, List<Widget> children) => Scaffold(
      backgroundColor: AppColors.surfaceMuted,
      appBar: AppBar(title: Text(title), backgroundColor: AppColors.surfaceMuted),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600),
          child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: children),
        ),
      ),
    );

/// Profile → Trust & safety → Where your money is. Only states how escrow works in the app today.
class WhereMoneyIsScreen extends StatelessWidget {
  const WhereMoneyIsScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final steps = [
      (tr.trustMoneyStep1, tr.trustMoneyStep1Body),
      (tr.trustMoneyStep2, tr.trustMoneyStep2Body),
      (tr.trustMoneyStep3, tr.trustMoneyStep3Body),
      (tr.trustMoneyStep4, tr.trustMoneyStep4Body),
    ];
    return _page(context, tr.trustWhereMoneyIs, [
      KitCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            PhosphorIcon(PhosphorIconsFill.lockSimple, size: 22, color: AppColors.brand),
            const Gap(10),
            Expanded(child: Text(tr.trustMoneyHeldBy, style: context.typo.titleMedium.copyWith(fontSize: 16, height: 1.3, fontWeight: FontWeight.w600, color: AppColors.secondary))),
          ]),
          const Gap(8),
          Text(tr.trustMoneyHeldByBody, style: context.typo.bodySmall.copyWith(fontSize: 13, height: 1.5, fontWeight: FontWeight.w400, color: AppColors.grey800)),
        ]),
      ),
      const Gap(12),
      KitCard(
        padding: const EdgeInsets.fromLTRB(14, 12, 14, 4),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(tr.trustMoneyWhatHappens, style: context.typo.bodySmall.copyWith(fontSize: 13, height: 1.3, fontWeight: FontWeight.w600, color: AppColors.grey1000)),
          for (final (i, (t, d)) in steps.indexed)
            Padding(
              key: Key('where-money-step-${i + 1}'),
              padding: const EdgeInsets.symmetric(vertical: 9),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Container(
                  width: 26,
                  height: 26,
                  alignment: Alignment.center,
                  decoration: const BoxDecoration(color: AppColors.brandTint, shape: BoxShape.circle),
                  child: Text('${i + 1}', style: context.typo.bodySmall.copyWith(fontSize: 12, fontWeight: FontWeight.w700, color: AppColors.secondary)),
                ),
                const Gap(12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(t, style: context.typo.labelMedium.copyWith(fontSize: 14, height: 1.35, fontWeight: FontWeight.w600, color: AppColors.grey1000)),
                    Text(d, style: context.typo.bodySmall.copyWith(fontSize: 13, height: 1.4, fontWeight: FontWeight.w400, color: AppColors.grey700)),
                  ]),
                ),
              ]),
            ),
        ]),
      ),
      const Gap(12),
      KitBanner(tone: KitTone.warn, icon: PhosphorIconsFill.shieldWarning, text: tr.trustMoneyNeverOutside),
    ]);
  }
}

/// Profile → Trust & safety → Fees & deadlines. Uses the same rules the app charges and enforces.
class FeesDeadlinesScreen extends HookWidget {
  const FeesDeadlinesScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final n = NumberFormat('#,##0');
    final amountText = useTextEditingController(text: '250,000');
    final payer = useState('split');
    useListenable(amountText);
    final amount = double.tryParse(amountText.text.replaceAll(',', '')) ?? 0;
    final fee = amount * CleerRules.gatewayFeeRate;
    final buyerShare = payer.value == 'buyer' ? 1.0 : payer.value == 'seller' ? 0.0 : 0.5;
    String hours(Duration d) => d.inHours >= 48 && d.inHours % 24 == 0 ? tr.trustDays(d.inDays) : tr.trustHours(d.inHours);
    final rows = <(String, String, bool)>[
      (tr.trustFeeItemPrice, naira(amount), false),
      (tr.trustFeePayment, naira(fee), false),
      (tr.trustFeeCleer, tr.trustFeeFree, false),
      (tr.trustFeeBuyerPays, naira(amount + fee * buyerShare), true),
      (tr.trustFeeSellerShare, naira(fee * (1 - buyerShare)), false),
      (tr.trustFeeBankCharge, naira(CleerRules.payoutSendCost(amount - fee * (1 - buyerShare))), false),
      (tr.trustFeeSellerReceives, naira(amount - fee * (1 - buyerShare) - CleerRules.payoutSendCost(amount - fee * (1 - buyerShare))), true),
    ];
    final deadlines = <(String, String)>[
      (tr.trustDlCheck, hours(CleerRules.inspectionStandard)),
      (tr.trustDlPerishable, hours(CleerRules.inspectionPerishable)),
      (tr.trustDlAccept, hours(CleerRules.sellerAcceptWindow)),
      (tr.trustDlPay, hours(CleerRules.payAfterAcceptWindow)),
      (tr.trustDlCancelReply, hours(CleerRules.cancelRequestReply)),
      (tr.trustDlDisputeReply, hours(CleerRules.disputeResponse)),
      (tr.trustDlDecision, hours(CleerRules.disputeDecision)),
      (tr.trustDlNewBank, hours(CleerRules.newPayoutBankHold)),
    ];
    Widget table(List<Widget> children) => KitCard(padding: EdgeInsets.zero, child: Column(children: children));
    return _page(context, tr.trustFeesDeadlines, [
      Text(tr.trustNoHiddenCharges, style: context.typo.bodyMedium.copyWith(color: AppColors.grey800)),
      const Gap(12),
      KitCard(
        key: const Key('fees-plan'),
        onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const FeePlanScreen())),
        child: Row(children: [
          const KitIconBox(PhosphorIconsDuotone.receipt),
          const Gap(12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(tr.sellFeeSeePlan, style: context.typo.labelLarge.copyWith(fontWeight: FontWeight.w600, color: AppColors.grey1000)),
              Text(tr.sellFeeSeePlanSub, style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
            ]),
          ),
          const PhosphorIcon(PhosphorIconsBold.caretRight, size: 16, color: AppColors.grey600),
        ]),
      ),
      const Gap(14),
      KitLabel(tr.trustPriceOfItem),
      TextField(
        controller: amountText,
        keyboardType: TextInputType.number,
        inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(10), TextInputFormatter.withFunction((_, v) {
          final t = v.text.isEmpty ? '' : n.format(int.parse(v.text));
          return TextEditingValue(text: t, selection: TextSelection.collapsed(offset: t.length));
        })],
        decoration: const InputDecoration(prefixText: '₦ '),
      ),
      const Gap(8),
      KitChips(children: [for (final v in [4500, 48000, 250000, 1150000]) KitChip(label: '₦${n.format(v)}', selected: amount == v, onTap: () => amountText.text = n.format(v))]),
      const Gap(14),
      KitLabel(tr.trustWhoPaysFee),
      KitSegments<String>(items: [('buyer', tr.trustBuyer, null), ('split', tr.trustSplit, null), ('seller', tr.trustSeller, null)], value: payer.value, onChanged: (v) => payer.value = v),
      const Gap(12),
      table([
        for (final (i, r) in rows.indexed) ...[
          if (i > 0) const Divider(height: 1, color: AppColors.surfaceSoft),
          Container(
            color: r.$3 ? AppColors.surfaceMuted : Colors.white,
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            child: Row(children: [
              Expanded(child: Text(r.$1, style: context.typo.bodySmall.copyWith(color: r.$3 ? AppColors.grey1000 : AppColors.grey600, fontWeight: r.$3 ? FontWeight.w700 : FontWeight.w500))),
              Text(r.$2, style: context.typo.labelMedium.copyWith(color: AppColors.grey1000, fontWeight: r.$3 ? FontWeight.w700 : FontWeight.w600)),
            ]),
          ),
        ],
      ]),
      const Gap(8),
      Text(tr.trustFeeNote, style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
      const Gap(18),
      KitLabel(tr.trustDeadlinesWeKeep),
      table([
        for (final (i, d) in deadlines.indexed) ...[
          if (i > 0) const Divider(height: 1, color: AppColors.surfaceSoft),
          Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 11),
            child: Row(children: [
              Expanded(child: Text(d.$1, style: context.typo.bodySmall.copyWith(color: AppColors.grey800))),
              const Gap(8),
              KitPill(d.$2, tone: KitTone.info, icon: PhosphorIconsBold.clock),
            ]),
          ),
        ],
      ]),
    ]);
  }
}

/// Profile → Trust & safety → Make a complaint: Cleer first, then the regulators.
class ComplaintScreen extends StatelessWidget {
  const ComplaintScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final levels = [
      ('1', tr.trustComplaintCleer, tr.trustComplaintCleerBody),
      ('2', tr.trustComplaintEscalate, tr.trustComplaintEscalateBody),
      ('3', tr.trustComplaintRegulator, tr.trustComplaintRegulatorBody),
    ];
    return _page(context, tr.trustMakeComplaint, [
      KitBanner(tone: KitTone.good, icon: PhosphorIconsFill.lockSimple, text: tr.trustComplaintLocked),
      const Gap(12),
      for (final (num, t, d) in levels)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: KitCard(
            padding: const EdgeInsets.all(12),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(
                width: 30,
                height: 30,
                alignment: Alignment.center,
                decoration: const BoxDecoration(color: AppColors.brandTint, shape: BoxShape.circle),
                child: Text(num, style: context.typo.labelMedium.copyWith(color: AppColors.brandDeep, fontWeight: FontWeight.w700)),
              ),
              const Gap(12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(t, style: context.typo.labelMedium.copyWith(color: AppColors.grey1000, fontWeight: FontWeight.w600)),
                  Text(d, style: context.typo.bodySmall.copyWith(color: AppColors.grey600, height: 1.4)),
                ]),
              ),
            ]),
          ),
        ),
      const Gap(8),
      KitPrimaryButton(label: tr.trustStartWithSupport, icon: PhosphorIconsBold.chatsCircle, navy: true, onPressed: () => HelpSupportRoute().push(context)),
      const Gap(8),
      Text(tr.trustComplaintRef, textAlign: TextAlign.center, style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
    ]);
  }
}
