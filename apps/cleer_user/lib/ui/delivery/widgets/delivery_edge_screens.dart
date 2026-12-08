import 'package:cleer/domain/providers/agreement/agreement_provider.dart';
import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/providers/guest/sample_buy.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/agreements/agreement_details/widgets/deal_money_strip.dart';
import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/common/flow_page.dart';
import 'package:cleer/ui/core/format/naira.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/delivery/widgets/delivery_screen.dart' show statusText;
import 'package:cleer/ui/preview/guest_gate.dart';
import 'package:cleer/ui/payment_problems/payment_problem_screens.dart' show DealIssuePage, paymentProblemTime;
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:url_launcher/url_launcher.dart';

/// Out-Courier: shown before the courier's own tracking page opens, so the person knows they're leaving Cleer and
/// that a text asking them to pay a fee through a link is not from Cleer.
class CourierPageScreen extends StatelessWidget {
  const CourierPageScreen({super.key, required this.shipment, required this.courierName, this.open});
  final Shipment shipment;
  final String courierName;
  /// Opens the courier's page. Tests pass their own; the app opens it in the browser.
  final Future<void> Function(Uri url)? open;

  @override
  Widget build(BuildContext context) {
    final waybill = shipment.waybillNumber;
    return FlowPage(
      title: tr.buyCourierTitle,
      listenText: '${tr.buyCourierNote} ${tr.buyCourierScam}',
      primaryLabel: tr.buyCourierOpen,
      primaryKey: const Key('courier-open'),
      onPrimary: shipment.trackingUrl == null
          ? null
          : () => (open ?? (u) => launchUrl(u, mode: LaunchMode.externalApplication))(Uri.parse(shipment.trackingUrl!)),
      secondaryLabel: tr.buyBackToCleer,
      onSecondary: () => Navigator.of(context).maybePop(),
      children: [
        KitCard(
          child: Row(children: [
            const KitIconBox(PhosphorIconsFill.globe),
            const Gap(12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(tr.buyCourierTitle, style: context.typo.bodyMedium.copyWith(fontWeight: FontWeight.w600, color: AppColors.grey1000)),
                Text(tr.buyCourierSub, style: context.typo.bodySmall.copyWith(color: AppColors.grey800)),
              ]),
            ),
          ]),
        ),
        const Gap(12),
        KitCard(
          child: Column(children: [
            FlowRow(tr.buyCourierWaybill, [courierName, if (waybill != null && waybill.isNotEmpty) waybill].join(' · ')),
            FlowRow(tr.buyCourierStatus, statusText(shipment.status)),
          ]),
        ),
        const Gap(12),
        KitNote(text: tr.buyCourierNote, icon: PhosphorIconsFill.info),
        const Gap(12),
        KitBanner(
          key: const Key('courier-scam'),
          text: tr.buyCourierScam,
          tone: KitTone.warn,
          icon: PhosphorIconsFill.shieldWarning,
          action: tr.buyOpenScamShield,
          onAction: () => const ScamShieldRoute().push(context),
        ),
      ],
    );
  }
}

/// When an auto-release moved the deal to payout, if that happened recently. Released by the buyer, by a dispute
/// decision or long ago: null. The server writes changedBy 'AUTO_RELEASE' on that step (evaluate-deadlines).
DateTime? recentAutoRelease(List<StatusHistory> history, DateTime now) {
  final step = history.lastWhere((h) => h.newStatus == 'PROCESSING_RELEASE', orElse: () => const StatusHistory(entityId: '', entityType: '', context: '', newStatus: ''));
  final at = step.createdAt;
  if (step.changedBy != 'AUTO_RELEASE' || at == null) return null;
  return now.isBefore(at.add(CleerRules.releaseCoolOff)) ? at.toLocal() : null;
}

/// On the deal page, for the buyer: the check time ended and the money went to the seller on its own. A way to say
/// something was wrong, for a while after.
class LateReportBanner extends ConsumerWidget {
  const LateReportBanner({super.key, required this.agreement});
  final Agreement agreement;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!{AgreementStatus.processingRelease, AgreementStatus.released}.contains(agreement.status)) return const SizedBox.shrink();
    final DateTime? at = ref.watch(guestModeProvider)
        ? SampleBuy.autoReleasedAt(agreement.id!)
        : recentAutoRelease(ref.watch(agreementStatusHistoryProvider(agreement.id!)).value ?? const [], DateTime.now());
    if (at == null) return const SizedBox.shrink();
    return KitBanner(
      key: const Key('late-report-banner'),
      title: tr.buyLateBannerTitle,
      text: tr.buyLateBannerBody(dealFirstNames(agreement).$2),
      tone: KitTone.info,
      icon: PhosphorIconsFill.clockCountdown,
      action: tr.buyLateReport,
      onAction: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => LateReportScreen(agreement: agreement, releasedAt: at))),
    );
  }
}

/// Edge-Del-Late: the buyer's check time ended, so the money was released. Cleer can't pull it back, so the report
/// goes to a person at Cleer through the support chat.
class LateReportScreen extends ConsumerWidget {
  const LateReportScreen({super.key, required this.agreement, required this.releasedAt});
  final Agreement agreement;
  final DateTime releasedAt;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (_, seller) = dealFirstNames(agreement);
    final when = paymentProblemTime(releasedAt);
    return DealIssuePage(
      agreement: agreement,
      isBuyer: true,
      heading: tr.buyLateHeading,
      body: tr.buyLateBody,
      strip: (MoneyAt.seller, tr.buyLateStrip(naira(agreement.amount), seller, when)),
      primaryLabel: tr.buyLateReport,
      onPrimary: () => guestGuard(context, ref, () => HelpSupportRoute().push(context)),
      secondaryLabel: tr.buyLateFine,
      onSecondary: () => Navigator.of(context).maybePop(),
      children: [
        KitCard(child: FlowRow(tr.buyLateReleased, when)),
        const Gap(12),
        KitNote(text: tr.buyLateNote, icon: PhosphorIconsFill.chatCircleDots),
        const Gap(12),
        MirrorBox(tr.buyMirror(seller, tr.buyLateMirror)),
      ],
    );
  }
}
