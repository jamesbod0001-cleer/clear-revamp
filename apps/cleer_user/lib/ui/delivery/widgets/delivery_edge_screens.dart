import 'package:cleer/domain/providers/agreement/agreement_provider.dart';
import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/providers/guest/sample_buy.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart' show agreementDeliveryProvider;
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/agreements/agreement_details/widgets/deal_money_strip.dart';
import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/common/flow_page.dart';
import 'package:cleer/ui/core/format/naira.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/delivery/widgets/delivery_screen.dart' show statusText;
import 'package:cleer/ui/preview/guest_gate.dart';
import 'package:cleer/ui/payment_problems/payment_problem_screens.dart' show DealIssuePage, PaymentSteps, paymentProblemTime;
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

/// Edge-Del-Silent, on the seller's deal page: the item was delivered and the buyer has said nothing yet. Says the
/// seller need not chase them, counts down to when the money is paid on its own, and shows what the buyer is told.
/// The board's proof line and "we remind them twice" are left out: this card does not know either.
class SilentBuyerCard extends StatelessWidget {
  const SilentBuyerCard({super.key, required this.agreement, this.now, this.shipment});
  final Agreement agreement;

  /// The delivery, when known: the line under the deadline names what proves it arrived (the board's "proof: buyer's
  /// code accepted at the door"). Without it, or for a kind with no proof of its own, only the time shows.
  final Shipment? shipment;

  /// What proves the delivery for [s], or null.
  static String? proofText(Shipment? s) => switch (s?.kind) {
        DeliveryKind.rider => tr.buySilentProofDoor,
        DeliveryKind.meetup => tr.buySilentProofMeetup,
        DeliveryKind.courierBooked => tr.buySilentProofCourier,
        _ => null,
      };

  /// The time now. Tests pass their own.
  final DateTime? now;

  /// "21h 30m", or "45m" inside the last hour.
  static String leftText(Duration left) {
    final minutes = left.inMinutes < 1 ? 1 : left.inMinutes;
    return minutes >= 60 ? tr.buySilentHoursMinutes(minutes ~/ 60, minutes % 60) : tr.buySilentMinutes(minutes);
  }

  @override
  Widget build(BuildContext context) {
    final at = agreement.releaseEligibleAt?.toLocal();
    final n = now ?? DateTime.now();
    if (agreement.status != AgreementStatus.readyForRelease || agreement.category != AgreementCategory.physicalGoods || at == null || !at.isAfter(n)) {
      return const SizedBox.shrink();
    }
    final (buyer, seller) = dealFirstNames(agreement);
    final when = paymentProblemTime(at);
    return KitCard(
      key: const Key('silent-buyer'),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(tr.buySilentTitle(buyer), style: context.typo.bodyMedium.copyWith(fontWeight: FontWeight.w600, color: AppColors.grey1000)),
        const Gap(4),
        Text(tr.buySilentBody, style: context.typo.bodySmall.copyWith(height: 1.4, color: AppColors.grey800)),
        const Gap(12),
        Row(children: [
          Expanded(child: Text(tr.buySilentPaidIn, style: context.typo.bodySmall.copyWith(color: AppColors.grey700))),
          Text(leftText(at.difference(n)), key: const Key('silent-buyer-left'), style: context.typo.titleSmall.copyWith(fontWeight: FontWeight.w700, color: AppColors.grey1000)),
        ]),
        const Gap(2),
        Text([when, ?proofText(shipment)].join(' · '), key: const Key('silent-buyer-when'), style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
        const Gap(10),
        MirrorBox(tr.buyMirror(buyer, tr.buySilentMirror(seller, when))),
      ]),
    );
  }
}

/// The last moment a problem can be reported in the pause after a release: shortly before the payout is due.
/// Null when the deal is not in that pause.
DateTime? reportDeadline(Agreement a) {
  final due = a.releaseEligibleAt;
  if (a.status != AgreementStatus.processingRelease || due == null || a.disbursementType == DisbursementType.milestones) return null;
  return due.subtract(CleerRules.releaseReportCutoff).toLocal();
}

/// On the deal page, for the buyer: the check time ended and the money went to the seller on its own. A way to say
/// something was wrong, while the payout waits.
class LateReportBanner extends ConsumerWidget {
  const LateReportBanner({super.key, required this.agreement});
  final Agreement agreement;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (!{AgreementStatus.processingRelease, AgreementStatus.released}.contains(agreement.status)) return const SizedBox.shrink();
    final DateTime? at = ref.watch(guestModeProvider)
        ? SampleBuy.autoReleasedAt(agreement.id!)
        : recentAutoRelease(ref.watch(agreementStatusHistoryProvider(agreement.id!)).value ?? const [], DateTime.now());
    final until = ref.watch(guestModeProvider) ? at?.add(CleerRules.releaseCoolOff - CleerRules.releaseReportCutoff) : reportDeadline(agreement);
    if (at == null || until == null || !until.isAfter(DateTime.now())) return const SizedBox.shrink();
    return KitBanner(
      key: const Key('late-report-banner'),
      title: tr.buyLateBannerTitle,
      text: tr.buyLateBannerBody(dealFirstNames(agreement).$2),
      tone: KitTone.info,
      icon: PhosphorIconsFill.clockCountdown,
      action: tr.buyLateReport,
      onAction: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => LateReportScreen(agreement: agreement, releasedAt: at, until: until))),
    );
  }
}

/// Edge-Del-Late: the buyer's check time ended, so the money was released. The payout waits 2 hours, and a problem
/// reported before [until] holds the money as any report does (the server checks the same time).
class LateReportScreen extends ConsumerWidget {
  const LateReportScreen({super.key, required this.agreement, required this.releasedAt, required this.until});
  final Agreement agreement;
  final DateTime releasedAt, until;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (_, seller) = dealFirstNames(agreement);
    final when = paymentProblemTime(releasedAt);
    return DealIssuePage(
      agreement: agreement,
      isBuyer: true,
      heading: tr.buyLateHeading,
      body: tr.buyLateBody(CleerRules.releaseCoolOff.inHours),
      strip: (MoneyAt.seller, tr.buyLateStrip(naira(agreement.amount), seller, when)),
      primaryLabel: tr.buyLateReport,
      onPrimary: () => guestGuard(context, ref, () => DisputeRoute(id: agreement.id!).push(context)),
      secondaryLabel: tr.buyLateFine,
      onSecondary: () => Navigator.of(context).maybePop(),
      children: [
        KitCard(
          child: Column(children: [
            FlowRow(tr.buyLateReleased, when),
            FlowRow(tr.buyLateUntil, paymentProblemTime(until), key: const Key('late-report-until')),
          ]),
        ),
        const Gap(12),
        KitNote(text: tr.buyLateNote, icon: PhosphorIconsFill.scales),
        const Gap(12),
        MirrorBox(tr.buyMirror(seller, tr.buyLateMirror)),
      ],
    );
  }
}

/// "Sat 12 Dec, 2:00 PM" or the same for the last scan: shared by the lost-parcel banner and screen.
String _when(DateTime t) => paymentProblemTime(t);

/// The courier has stopped scanning a parcel that is on its way (the daily watch flags it after two days). Both sides
/// are told, and the buyer that the money stays held.
class CourierQuietBanner extends StatelessWidget {
  const CourierQuietBanner({super.key, required this.agreement, required this.isBuyer, required this.courierName, required this.quietAt});
  final Agreement agreement;
  final bool isBuyer;
  final String courierName;
  final DateTime quietAt;

  @override
  Widget build(BuildContext context) => KitBanner(
        key: const Key('courier-quiet-banner'),
        title: tr.buyLostBannerTitle,
        text: tr.buyLostBannerBody(courierName, _when(quietAt)),
        tone: KitTone.warn,
        icon: PhosphorIconsFill.package,
        action: tr.buyIssueOpen,
        onAction: () => Navigator.of(context).push(MaterialPageRoute<void>(
            builder: (_) => LostParcelScreen(agreement: agreement, isBuyer: isBuyer, courierName: courierName, quietAt: quietAt))),
      );
}

/// On the deal page: the courier-quiet banner, from the deal's delivery. Nothing while the parcel is moving.
class DealCourierQuiet extends ConsumerWidget {
  const DealCourierQuiet({super.key, required this.agreement, required this.isBuyer});
  final Agreement agreement;
  final bool isBuyer;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    const moving = {AgreementStatus.funded, AgreementStatus.inProgress, AgreementStatus.readyForRelease, AgreementStatus.disputed};
    if (agreement.category != AgreementCategory.physicalGoods || !moving.contains(agreement.status)) return const SizedBox.shrink();
    final st = ref.watch(agreementDeliveryProvider(agreement.id!)).value;
    final at = st?.courierQuietAt;
    if (st == null || at == null) return const SizedBox.shrink();
    return CourierQuietBanner(agreement: agreement, isBuyer: isBuyer, courierName: st.courierName ?? st.shipment?.provider ?? tr.courier, quietAt: at);
  }
}

/// Edge-Del-Lost: the courier has gone quiet on the parcel. The money stays held (it can only be released after a
/// delivery), Cleer chases the courier, and if it isn't found Cleer decides where the money goes.
class LostParcelScreen extends ConsumerWidget {
  const LostParcelScreen({super.key, required this.agreement, required this.isBuyer, required this.courierName, required this.quietAt});
  final Agreement agreement;
  final bool isBuyer;
  final String courierName;
  final DateTime quietAt;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (buyer, seller) = dealFirstNames(agreement);
    return DealIssuePage(
      agreement: agreement,
      isBuyer: isBuyer,
      heading: tr.buyLostHeading,
      body: isBuyer ? tr.buyLostBodyBuyer(courierName, _when(quietAt)) : tr.buyLostBodySeller(courierName, _when(quietAt)),
      strip: (MoneyAt.cleer, tr.buyLostStrip(naira(agreement.amount))),
      primaryLabel: tr.buyChatWithCleer,
      onPrimary: () => guestGuard(context, ref, () => HelpSupportRoute().push(context)),
      children: [
        KitCard(child: FlowRow(tr.buyLostLastScan, _when(quietAt))),
        const Gap(12),
        PaymentSteps(steps: [
          (tr.buyLostFindWithin(CleerRules.courierFindHours), tr.buyLostStep1Body),
          (tr.buyLostStep2, tr.buyLostStep2Body),
          // Not found: the buyer is refunded from the held money (the payment fee is kept, as on every refund); the
          // seller is paid from the courier's cover, which Cleer claims. Cleer pays neither.
          (isBuyer ? tr.buyLostStep3 : tr.buyLostStep3Seller, isBuyer ? tr.buyLostRefundBuyer : tr.buyLostPaidSeller),
        ]),
        const Gap(12),
        MirrorBox(tr.buyMirror(isBuyer ? seller : buyer, isBuyer ? tr.buyLostMirrorSeller : tr.buyLostMirrorBuyer)),
      ],
    );
  }
}

/// Cash-2-Door, on the seller's deal page: the buyer took the item from a rider or at a meetup and gave the handover
/// code. The board says the payout starts at once; on Cleer every release waits [CleerRules.releaseCoolOff] before the
/// payout is sent, and the buyer can report a problem until [CleerRules.releaseReportCutoff] before then, so a report
/// can never come after the money has left (owner decision, 10 Dec 2026). The card says exactly that.
class DoorReleaseCard extends ConsumerWidget {
  const DoorReleaseCard({super.key, required this.agreement, this.now});
  final Agreement agreement;

  /// The time now. Tests pass their own.
  final DateTime? now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = agreement.id;
    final due = agreement.releaseEligibleAt?.toLocal();
    final paying = agreement.status == AgreementStatus.processingRelease;
    if (id == null || due == null || !(paying || agreement.status == AgreementStatus.released)) return const SizedBox.shrink();
    final shipment = ref.watch(agreementDeliveryProvider(id)).value?.shipment;
    final codeAt = shipment?.deliveredAt?.toLocal();
    // Only a handover with a code (a rider or a meetup), and only around the day it happened.
    if (shipment == null || !shipment.kind.usesHandoverCode || codeAt == null) return const SizedBox.shrink();
    final n = now ?? DateTime.now();
    if (n.difference(due) > const Duration(days: 1)) return const SizedBox.shrink();
    final until = due.subtract(CleerRules.releaseReportCutoff);
    final (buyer, seller) = dealFirstNames(agreement);
    final amount = naira(agreement.breakdown.sellerReceives);
    String t(DateTime d) => TimeOfDay.fromDateTime(d).format(context);
    Widget step(String title, String sub, {bool done = false}) => Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Padding(
              padding: const EdgeInsets.only(top: 2),
              child: PhosphorIcon(done ? PhosphorIconsFill.checkCircle : PhosphorIconsBold.circle, size: 16, color: done ? AppColors.success : AppColors.grey500),
            ),
            const Gap(10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: context.typo.bodyMedium.copyWith(fontWeight: FontWeight.w600, color: AppColors.grey1000)),
                Text(sub, style: context.typo.bodySmall.copyWith(height: 1.4, color: AppColors.grey700)),
              ]),
            ),
          ]),
        );
    return KitCard(
      key: const Key('door-release'),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(tr.doorTitle, style: context.typo.titleSmall.copyWith(fontWeight: FontWeight.w700, color: AppColors.grey1000)),
        const Gap(4),
        Text(tr.doorCodeLine(buyer, t(codeAt)), style: context.typo.bodySmall.copyWith(height: 1.4, color: AppColors.grey800)),
        const Gap(12),
        MoneyStrip(
          at: paying ? MoneyAt.cleer : MoneyAt.seller,
          line: paying ? tr.doorHeld(amount, CleerRules.releaseCoolOff.inHours, t(due)) : tr.doorSent(amount),
          buyerName: buyer,
          sellerName: seller,
          isBuyer: false,
        ),
        step(tr.doorStepCode(t(codeAt)), tr.doorStepCodeSub(buyer), done: true),
        if (paying && until.isAfter(n)) step(tr.doorStepUntil(t(until)), tr.doorStepUntilSub(buyer)),
        step(tr.doorStepPayout(t(due)), tr.doorStepPayoutSub, done: !paying),
        const Gap(12),
        if (paying && until.isAfter(n)) ...[
          MirrorBox(tr.buyMirror(buyer, tr.doorBuyerLine(amount, t(until)))),
          const Gap(10),
        ],
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton(
            key: const Key('door-receipt'),
            onPressed: () => ReceiptRoute(id: id, counterparty: buyer).push(context),
            child: Text(tr.doorViewReceipt),
          ),
        ),
      ]),
    );
  }
}
