import 'package:cleer/domain/providers/agreement/agreement_provider.dart';
import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/providers/guest/sample_buy.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/agreements/agreement_details/widgets/deal_money_strip.dart';
import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/common/flow_page.dart';
import 'package:cleer/ui/core/format/naira.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/payment_problems/payment_problem_screens.dart' show PaymentSteps;
import 'package:cleer/ui/preview/guest_gate.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:intl/intl.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:gap/gap.dart';

/// How a decided dispute divides the item price: (to the seller, back to the buyer, the seller's percent). Mirrors
/// process-payouts: a split pays the seller its percent of the item price and refunds the rest; a delivery fee that was
/// held goes its own way and isn't part of this. Null when the decision doesn't say.
(double seller, double buyer, int sellerPct)? disputeShares(String? decision, int? splitPercentToSeller, double itemPrice) {
  final pct = switch (decision) {
    'RELEASE_TO_SELLER' => 100,
    'REFUND_BUYER' => 0,
    'SPLIT' => splitPercentToSeller?.clamp(10, 90),
    _ => null,
  };
  if (pct == null) return null;
  final seller = (itemPrice * pct).round() / 100;
  return (seller, ((itemPrice - seller) * 100).round() / 100, pct);
}

/// Edge-Dispute-Decided: where the money went, the same amounts for both people. Milestone deals are left out: a
/// decision there covers only what earlier milestones hadn't paid, which this screen doesn't know.
class DisputeMoneyCard extends StatelessWidget {
  const DisputeMoneyCard({super.key, required this.dispute, required this.agreement, required this.iAmSeller});
  final DisputeCase dispute;
  final Agreement agreement;
  final bool iAmSeller;

  @override
  Widget build(BuildContext context) {
    if (agreement.disbursementType != DisbursementType.oneTime) return const SizedBox.shrink();
    final shares = disputeShares(dispute.decision, dispute.splitPercentToSeller, agreement.amount);
    if (shares == null) return const SizedBox.shrink();
    final (toSeller, toBuyer, pct) = shares;
    final (buyer, seller) = dealFirstNames(agreement);
    return Column(
      key: const Key('dispute-money'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        FlowLabel(tr.buyDecidedWhere),
        KitCard(
          child: Column(children: [
            if (pct > 0) FlowRow(iAmSeller ? tr.buyDecidedToYou('$pct') : tr.buyDecidedToSeller(seller, '$pct'), naira(toSeller)),
            if (pct < 100) FlowRow(iAmSeller ? tr.buyDecidedRefundBuyer(buyer, '${100 - pct}') : tr.buyDecidedRefundYou('${100 - pct}'), naira(toBuyer)),
          ]),
        ),
        const Gap(12),
        MirrorBox(tr.buyDecidedMirror(iAmSeller ? buyer : seller)),
        const Gap(4),
        Align(
          alignment: AlignmentDirectional.centerStart,
          child: TextButton(
            key: const Key('dispute-receipt'),
            onPressed: () => ReceiptRoute(id: agreement.id!, counterparty: iAmSeller ? buyer : seller).push(context),
            child: Text(tr.receipt),
          ),
        ),
      ],
    );
  }
}

/// On an ended deal that went through a dispute: the way back to the decision and where the money went. The deal's
/// own history says whether there was one (a DISPUTED step), so nothing extra is fetched for deals without one.
class DecidedDisputeLink extends ConsumerWidget {
  const DecidedDisputeLink({super.key, required this.agreement});
  final Agreement agreement;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    const ended = {AgreementStatus.processingRelease, AgreementStatus.released, AgreementStatus.cancelled};
    if (!ended.contains(agreement.status)) return const SizedBox.shrink();
    final disputed = ref.watch(guestModeProvider)
        ? SampleBuy.dispute(agreement.id!) != null
        : (ref.watch(agreementStatusHistoryProvider(agreement.id!)).value ?? const <StatusHistory>[]).any((h) => h.newStatus == 'DISPUTED');
    if (!disputed) return const SizedBox.shrink();
    return KitBanner(
      key: const Key('dispute-decided-link'),
      title: tr.buyDecidedLinkTitle,
      text: tr.buyDecidedLinkSub,
      tone: KitTone.info,
      icon: PhosphorIconsFill.scales,
      action: tr.buyDecidedLinkSub,
      onAction: () => DisputeRoute(id: agreement.id!).push(context),
    );
  }
}

/// Edge-Del-Return: the seller agreed to refund after the item was sent, so the buyer sends it back first. Staff
/// arrange the return (a RETURN_REVIEW case); the money stays held until the item is back.
/// What a seller is asked to pay for a return courier (server return-shipping.ts sellerReturnCharge): the price with
/// CleerRules.returnPriceMarginPercent added, rounded up to ₦100. What the courier doesn't need goes back to them.
double sellerReturnCharge(double price) => ((price * (1 + CleerRules.returnPriceMarginPercent / 100)) / 100).ceil() * 100.0;

class DisputeReturnCard extends HookConsumerWidget {
  const DisputeReturnCard({super.key, required this.agreement, required this.iAmSeller, this.dispute, this.onAction});
  final Agreement agreement;
  final bool iAmSeller;
  final DisputeCase? dispute;
  /// Runs a dispute action ('bookReturn', 'askKeep', 'itemBack', 'letKeep') and says how it went.
  final Future<bool> Function(String action, String done)? onAction;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final (buyer, seller) = dealFirstNames(agreement);
    final sellerPays = dispute?.sellerPaysReturn ?? true;
    final state = dispute?.returnState;
    final due = dispute?.returnPayDueAt == null ? '' : DateFormat('EEE d MMM, h:mm a').format(dispute!.returnPayDueAt!.toLocal());
    final busy = useState(false);
    Future<void> go(String action, String done) async {
      if (onAction == null || busy.value) return;
      if (ref.read(guestModeProvider)) return guestGuard(context, ref, () {});
      busy.value = true;
      final ok = await onAction!(action, done);
      if (!context.mounted) return;
      busy.value = false;
    }

    final mine = iAmSeller ? (tr.buyReturnHeadSeller(buyer), tr.buyReturnBodySeller) : (tr.buyReturnHeadBuyer(seller), tr.buyReturnBodyBuyer(naira(agreement.amount)));
    final theirs = iAmSeller ? tr.buyReturnHeadBuyer(seller) : tr.buyReturnMirrorSeller(buyer);
    return Column(
      key: const Key('dispute-return'),
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        KitBanner(title: mine.$1, text: mine.$2, tone: KitTone.info, icon: PhosphorIconsFill.arrowUUpLeft),
        const Gap(12),
        MoneyStrip(at: MoneyAt.cleer, line: tr.buyReturnHeld(naira(agreement.amount)), buyerName: buyer, sellerName: seller, isBuyer: !iAmSeller),
        const Gap(12),
        if (!iAmSeller)
          PaymentSteps(steps: [
            (tr.buyReturnSafely, '${tr.buyReturnStep1}. ${tr.buyReturnStep1Body}'),
            (tr.buyReturnBookStep, sellerPays ? tr.buyReturnSellerPays(seller) : tr.buyReturnYouPay),
            (tr.buyReturnScanStep, tr.buyReturnOrScan),
            (tr.buyReturnStep4, tr.buyReturnSameDay),
          ])
        else
          KitCard(child: Text(sellerPays ? tr.buyReturnSellerPayNote(CleerRules.returnSellerPayHours, buyer) : tr.buyReturnBuyerPaysNote(buyer), key: const Key('return-payer-note'))),
        const Gap(12),
        MirrorBox(tr.buyMirror(iAmSeller ? buyer : seller, theirs)),
        const Gap(8),
        if (state == 'REVIEW') ...[
          const Text('Cleer is checking the failed booking with the courier.'),
          const Gap(8),
          KitPrimaryButton(label: tr.buyChatWithCleer, onPressed: () => guestGuard(context, ref, () => HelpSupportRoute().push(context))),
        ] else if (onAction != null && !iAmSeller) ...[
          if (state == 'BOOKED' || state == 'BACK')
            KitBanner(key: const Key('return-booked'), title: tr.buyReturnCourierBooked, text: tr.buyReturnCourierBookedBuyer(seller), tone: KitTone.good, icon: PhosphorIconsFill.truck)
          else if (state == 'WAITING_FOR_SELLER')
            KitBanner(key: const Key('return-waiting-seller'), text: tr.buyReturnWaitingSeller(seller, due), tone: KitTone.info, icon: PhosphorIconsFill.hourglass)
          else
            KitPrimaryButton(key: const Key('return-book'), label: tr.buyReturnBook, onPressed: busy.value ? null : () => go('bookReturn', tr.buyReturnBooked)),
          if (state != 'BOOKED' && state != 'BACK') ...[
            const Gap(8),
            OutlinedButton(key: const Key('return-said-keep'), onPressed: busy.value ? null : () => go('askKeep', tr.buyReturnAskedKeep(seller)), child: Text(tr.buyReturnSaidKeep(seller))),
          ],
        ] else if (onAction != null) ...[
          if (state == 'WAITING_FOR_SELLER' && sellerPays && dispute?.returnPaymentId != null) ...[
            KitBanner(key: const Key('return-pay-due'), text: tr.buyReturnPayDue(due, buyer), tone: KitTone.warn, icon: PhosphorIconsFill.hourglass),
            const Gap(8),
            KitPrimaryButton(key: const Key('return-pay'), label: tr.buyReturnPaySeller(naira(dispute!.returnPaymentAmount ?? sellerReturnCharge(dispute?.returnPrice ?? 0))),
                onPressed: () => AgreementDetailsRoute(id: dispute!.returnPaymentId!).push(context)),
            const Gap(8),
            OutlinedButton(key: const Key('return-book-paid'), onPressed: busy.value ? null : () => go('bookReturn', tr.buyReturnBooked), child: Text(tr.buyReturnBookAfterPaid)),
            const Gap(8),
          ] else if (state == 'BOOKED') ...[
            KitBanner(key: const Key('return-booked'), title: tr.buyReturnCourierBooked, text: tr.buyReturnCourierBookedSeller(buyer), tone: KitTone.good, icon: PhosphorIconsFill.truck),
            const Gap(8),
          ],
          KitPrimaryButton(key: const Key('return-its-back'), label: tr.buyReturnItsBack, onPressed: busy.value ? null : () => go('itemBack', tr.buyReturnRefundSent(buyer))),
          const Gap(8),
          OutlinedButton(key: const Key('return-let-keep'), onPressed: busy.value ? null : () => go('letKeep', tr.buyReturnRefundSent(buyer)), child: Text(tr.buyReturnLetKeep(buyer))),
        ] else
          KitPrimaryButton(label: tr.buyChatWithCleer, onPressed: () => guestGuard(context, ref, () => HelpSupportRoute().push(context))),
      ],
    );
  }
}
