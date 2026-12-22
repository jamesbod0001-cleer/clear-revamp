import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/common/flow_page.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/whatsapp_selling/ws11_routes.dart';
import 'package:cleer/ui/whatsapp_selling/ws7_desk_widgets.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/theme_utils.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';

/// ws12 · My WhatsApp alerts: what Cleer sends the seller's connected WhatsApp, with an example of each. The examples
/// are made up (marked so); the real messages carry the deal's own item, prices and code.
class WsAlertsScreen extends StatelessWidget {
  const WsAlertsScreen({super.key});

  @override
  Widget build(BuildContext context) {
    final alerts = [
      (PhosphorIconsBold.sealQuestion, tr.ws7xAlertOfferLabel, tr.ws7xAlertOffer),
      (PhosphorIconsBold.handshake, tr.ws7xAlertAvaLabel, tr.ws7xAlertAva),
      (PhosphorIconsBold.package, tr.ws7xAlertPaidLabel, tr.ws7xAlertPaid),
      (PhosphorIconsBold.bank, tr.ws7xAlertDoneLabel, tr.ws7xAlertDone),
      (PhosphorIconsBold.warningOctagon, tr.ws7xAlertProblemLabel, tr.ws7xAlertProblem),
    ];
    return FlowPage(
      title: tr.ws7xAlertsTitle,
      showLanguage: false,
      onBack: wsBack(context, wsMorePath),
      children: [
        KitNote(text: tr.ws7xAlertsSub, icon: PhosphorIconsFill.whatsappLogo),
        const Gap(16),
        KitLabel(tr.ws7xAlertsExamples),
        for (final (i, (icon, label, text)) in alerts.indexed)
          Padding(
            key: Key('ws12-alert-$i'),
            padding: const EdgeInsets.only(bottom: 14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                PhosphorIcon(icon, size: 16, color: AppColors.secondary),
                const Gap(6),
                Expanded(child: Text(label, style: context.typo.labelMedium.copyWith(fontWeight: FontWeight.w700, color: AppColors.grey1000))),
              ]),
              const Gap(6),
              // A WhatsApp-style bubble from Cleer.
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(color: AppColors.successLight, borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.green200)),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(tr.ws7xFromCleer, style: context.typo.labelSmall.copyWith(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.green700)),
                  const Gap(2),
                  Text(text, style: context.typo.bodySmall.copyWith(fontSize: 14, height: 1.4, color: AppColors.grey1000)),
                ]),
              ),
            ]),
          ),
        KitRule(tr.ws7xAlertsStop),
      ],
    );
  }
}
