import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/common/flow_page.dart';
import 'package:cleer/ui/core/format/naira.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/payment_problems/payment_problem_screens.dart' show PaymentSteps;
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:gap/gap.dart';

/// Edge-USSD-Timeout: the USSD session closed before the buyer finished. Dial again in two steps, or, after a debit
/// alert, say so instead of dialling again.
class UssdTimeoutScreen extends StatelessWidget {
  const UssdTimeoutScreen({super.key, required this.code, required this.onDialAgain, required this.onDebited, required this.onChangeMethod});
  final String code;
  final VoidCallback onDialAgain, onDebited, onChangeMethod;

  @override
  Widget build(BuildContext context) => FlowPage(
        title: tr.payWithUSSD,
        listenText: '${tr.buyUssdTitle}. ${tr.buyUssdBody(CleerRules.ussdSessionSeconds)}',
        primaryLabel: tr.buyDialAgain,
        primaryKey: const Key('ussd-dial-again'),
        onPrimary: onDialAgain,
        secondaryLabel: tr.changePaymentMethod,
        onSecondary: onChangeMethod,
        children: [
          FlowHeading(tr.buyUssdTitle, sub: tr.buyUssdBody(CleerRules.ussdSessionSeconds)),
          FlowLabel(tr.buyUssdTry),
          KitCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                Expanded(child: Text(tr.buyUssdStep1(code), style: context.typo.bodyMedium.copyWith(fontWeight: FontWeight.w600, color: AppColors.grey1000))),
                TextButton.icon(
                  key: const Key('ussd-copy'),
                  onPressed: () async {
                    await Clipboard.setData(ClipboardData(text: code));
                    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr.buyCopied)));
                  },
                  icon: const Icon(PhosphorIconsFill.copySimple, size: 16),
                  label: Text(tr.copy),
                ),
              ]),
              const Divider(height: 18, color: AppColors.border),
              Text(tr.buyUssdStep2Title, style: context.typo.bodyMedium.copyWith(fontWeight: FontWeight.w600, color: AppColors.grey1000)),
              const Gap(2),
              Text(tr.buyUssdStep2Body, style: context.typo.bodySmall.copyWith(color: AppColors.grey800)),
            ]),
          ),
          const Gap(12),
          KitBanner(
            key: const Key('ussd-debited'),
            tone: KitTone.warn,
            text: tr.buyUssdDebitNote,
            action: tr.buyIWasDebited,
            onAction: onDebited,
          ),
        ],
      );
}

/// Edge-Del-See-First: for a buyer used to paying on delivery. Paying through Cleer still lets them see and check the
/// item first, with the delivery code they keep until they're happy.
class SeeBeforePayingScreen extends StatelessWidget {
  const SeeBeforePayingScreen({super.key, required this.onPay, this.onMeetInstead});
  final VoidCallback onPay;
  /// Opens the deal chat to agree a meetup. Null where there is no chat yet.
  final VoidCallback? onMeetInstead;

  @override
  Widget build(BuildContext context) {
    Widget compare(String title, String body, {required bool good}) => Expanded(
          child: KitCard(
            borderColor: good ? AppColors.brand : null,
            color: good ? AppColors.brandTint : null,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Icon(good ? PhosphorIconsFill.shieldCheck : PhosphorIconsFill.money, size: 20, color: good ? AppColors.brand : AppColors.grey600),
              const Gap(6),
              Text(title, style: context.typo.bodyMedium.copyWith(fontWeight: FontWeight.w700, color: AppColors.grey1000)),
              const Gap(4),
              Text(body, style: context.typo.bodySmall.copyWith(height: 1.4, color: AppColors.grey800)),
            ]),
          ),
        );
    return FlowPage(
      title: tr.buySeeFirstLink,
      listenText: '${tr.buySeeFirstTitle}. ${tr.buySeeFirstBody}',
      primaryLabel: tr.buyPaySafely,
      primaryKey: const Key('see-first-pay'),
      onPrimary: onPay,
      secondaryLabel: onMeetInstead == null ? null : tr.buyMeetInstead,
      onSecondary: onMeetInstead,
      children: [
        FlowHeading(tr.buySeeFirstTitle, sub: tr.buySeeFirstBody),
        IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            compare(tr.buySeeFirstPodTitle, tr.buySeeFirstPodBody, good: false),
            const Gap(10),
            compare(tr.buySeeFirstCleerTitle, tr.buySeeFirstCleerBody, good: true),
          ]),
        ),
        const Gap(14),
        FlowLabel(tr.buySeeFirstDoor),
        KitCard(
          child: Column(children: [
            for (final (i, (t, b)) in [
              (tr.buySeeFirstStep1Title, tr.buySeeFirstStep1Body),
              (tr.buySeeFirstStep2Title, tr.buySeeFirstStep2Body),
              (tr.buySeeFirstStep3Title, tr.buySeeFirstStep3Body),
            ].indexed)
              Padding(
                padding: const EdgeInsets.symmetric(vertical: 6),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  KitIconBox(const [PhosphorIconsFill.package, PhosphorIconsFill.key, PhosphorIconsFill.arrowUUpLeft][i], size: 32),
                  const Gap(10),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(t, style: context.typo.bodyMedium.copyWith(fontWeight: FontWeight.w600, color: AppColors.grey1000)),
                      Text(b, style: context.typo.bodySmall.copyWith(color: AppColors.grey800)),
                    ]),
                  ),
                ]),
              ),
          ]),
        ),
      ],
    );
  }
}

/// PayPath-Foreign: what a card from outside Nigeria costs, line by line, before the secure page opens. A naira
/// transfer avoids the extra.
class ForeignCardScreen extends StatelessWidget {
  const ForeignCardScreen({super.key, required this.breakdown, required this.extra, required this.onOpen, required this.onNairaTransfer});
  final PaymentBreakdown breakdown;
  final double extra;
  final VoidCallback onOpen, onNairaTransfer;

  @override
  Widget build(BuildContext context) {
    final total = breakdown.buyerTotal + extra;
    return FlowPage(
      title: tr.buyForeignTitle,
      listenText: tr.foreignCardFee(naira(extra), naira(total)),
      primaryLabel: tr.buyOpenSecurePage,
      primaryKey: const Key('foreign-open'),
      onPrimary: onOpen,
      secondaryLabel: tr.buyNairaInstead,
      onSecondary: onNairaTransfer,
      children: [
        FlowHeading(tr.buyForeignTitle, sub: tr.foreignCardFee(naira(extra), naira(total))),
        KitCard(
          child: Column(children: [
            FlowRow(tr.buyForeignItem, naira(breakdown.item)),
            if (breakdown.delivery > 0) FlowRow(tr.buyForeignDelivery, naira(breakdown.delivery)),
            if (breakdown.buyerFee > 0) FlowRow(tr.buyForeignFee, naira(breakdown.buyerFee)),
            FlowRow(tr.buyForeignExtra, naira(extra)),
            const Divider(height: 14, color: AppColors.border),
            FlowRow(tr.buyYouPay, naira(total), strong: true),
          ]),
        ),
        const Gap(12),
        KitNote(icon: PhosphorIconsFill.globeHemisphereWest, text: tr.buyForeignRate),
        const Gap(8),
        KitNote(icon: PhosphorIconsFill.shieldCheck, text: tr.buyHeldUntilDelivery),
      ],
    );
  }
}

/// The three OPay steps and the warning about OPay numbers given in chat (PayPath-OPay).
class OpaySteps extends StatelessWidget {
  const OpaySteps({super.key, required this.amount});
  final double amount;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        PaymentSteps(steps: [
          (tr.buyOpayStep1Title, tr.buyOpayStep1Body(naira(amount))),
          (tr.buyOpayStep2Title, tr.buyOpayStep2Body),
          (tr.buyOpayStep3Title, tr.buyOpayStep3Body),
        ]),
        const Gap(10),
        KitNote(caution: true, icon: PhosphorIconsFill.warning, text: tr.buyOpayWarning),
      ]);
}
