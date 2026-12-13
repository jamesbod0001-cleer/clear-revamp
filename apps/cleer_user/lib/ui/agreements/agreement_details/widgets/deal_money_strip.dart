import 'package:cleer/ui/core/format/naira.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:intl/intl.dart';

/// Who has the money right now, on the "Where the money is" strip.
enum MoneyAt { buyer, cleer, seller }

/// What the strip says for one deal and one person: where the money is, the line under it, and what the other person
/// sees on their own screen right now.
class DealMoneyCopy {
  const DealMoneyCopy({required this.at, required this.line, required this.mirror});
  final MoneyAt at;
  final String line;
  /// "Adaeze sees: “…”", or null where there is no other person yet.
  final String? mirror;
}

/// A first name, or "the buyer" / "the seller" when the deal has no name.
String _first(String? name, String fallback) => name == null || name.trim().isEmpty ? fallback : name.trim().split(' ').first;

/// A cancel request open on a paid deal, as the strip needs it (Edge-Cancel-Asked, Edge-Cancel-Check).
typedef DealCancel = ({String status, bool byMe, DateTime? respondBy});

/// The strip and the mirror for [agreement] as [isBuyer] sees it. [shipment] says whether a paid goods deal is still
/// waiting to go, on its way or delivered. [paid] is what the cancel options report as paid, for a deal that ended.
/// [cancel] is an open cancel request: while it waits for a reply or for Cleer's check, the strip says the money
/// stays held and what happens next. [now] is for tests.
DealMoneyCopy dealMoneyCopy(Agreement agreement, {required bool isBuyer, Shipment? shipment, double paid = 0, DealCancel? cancel, DateTime? now}) {
  final amount = naira(agreement.amount);
  final buyerFull = (agreement.senderName ?? agreement.sender?.fullName)?.trim();
  final buyer = _first(agreement.senderName ?? agreement.sender?.firstName, tr.theBuyer);
  final seller = _first(agreement.recipientName ?? agreement.recipient?.firstName, tr.theSeller);
  final other = isBuyer ? seller : buyer;
  String sees(String quote, [String? button]) =>
      button == null ? tr.buyMirror(other, quote) : tr.buyMirrorWithButton(other, quote, button);

  // A paid deal someone asked to cancel: the money stays with Cleer until the other side replies or Cleer checks it.
  const held = {AgreementStatus.funded, AgreementStatus.inProgress, AgreementStatus.readyForRelease, AgreementStatus.disputed};
  if (cancel != null && held.contains(agreement.status)) {
    if (cancel.status == 'PENDING') {
      final when = cancel.respondBy;
      final hours = when == null ? 0 : (when.difference(now ?? DateTime.now()).inMinutes / 60).ceil().clamp(0, 9999);
      return cancel.byMe
          ? DealMoneyCopy(at: MoneyAt.cleer, line: tr.buyLineCancelAskedByMe(amount, other),
              mirror: sees(tr.buySeesCancelAskedOfThem(when == null ? '–' : DateFormat('EEE d MMM, h:mm a').format(when))))
          : DealMoneyCopy(at: MoneyAt.cleer, line: tr.buyLineCancelAskedOfMe(amount), mirror: sees(tr.buySeesCancelAskedByThem(hours)));
    }
    if (cancel.status == 'REVIEW') {
      return DealMoneyCopy(at: MoneyAt.cleer,
          line: isBuyer ? tr.buyLineCancelCheckBuyer(amount) : tr.buyLineCancelCheckSeller(amount, buyer),
          mirror: tr.buySeesSameNothingToDo(other));
    }
  }

  final s = shipment != null && (shipment.isActive || shipment.status == ShipmentStatus.delivered) ? shipment : null;
  final moving = s != null &&
      const {ShipmentStatus.pickedUp, ShipmentStatus.inTransit, ShipmentStatus.outForDelivery, ShipmentStatus.atPark}.contains(s.status);
  final physical = agreement.category == AgreementCategory.physicalGoods;

  // A paid goods deal whose delivery is marked delivered is at the buyer's check, before the status catches up.
  final delivered = s?.status == ShipmentStatus.delivered;
  final status = delivered && const {AgreementStatus.funded, AgreementStatus.inProgress}.contains(agreement.status)
      ? AgreementStatus.readyForRelease
      : agreement.status;
  switch (status) {
    case AgreementStatus.draft:
    case AgreementStatus.awaitingRecipient:
      // The other side still has to accept. Whoever created the deal waits.
      final iCreated = (agreement.initiatorRole == InitiatorRole.sender) == isBuyer;
      if (isBuyer) {
        return DealMoneyCopy(
          at: MoneyAt.buyer,
          line: tr.buyLineUnpaidBuyer,
          mirror: iCreated ? sees(tr.buySeesPayingYou(buyerFull ?? buyer, amount), tr.buyBtnAccept) : sees(tr.buySeesWaitAccept(seller)),
        );
      }
      return DealMoneyCopy(
        at: MoneyAt.buyer,
        line: tr.buyLineUnpaidSeller(buyer),
        mirror: iCreated ? sees(tr.buySeesPayNow(seller, amount), tr.buyBtnPay) : sees(tr.buySeesWaitAccept(seller)),
      );
    case AgreementStatus.awaitingFunding:
      return isBuyer
          ? DealMoneyCopy(at: MoneyAt.buyer, line: tr.buyLineAcceptedBuyer(seller), mirror: sees(tr.buySeesWaitPay(buyer)))
          : DealMoneyCopy(at: MoneyAt.buyer, line: tr.buyLineAcceptedSeller, mirror: sees(tr.buySeesPayNow(seller, amount), tr.buyBtnPay));
    case AgreementStatus.funded:
    case AgreementStatus.inProgress:
      // A rider on the way (RWA-Everyone): the money waits for the buyer's code, and both see the rider's steps.
      if (moving && s.kind == DeliveryKind.rider) {
        return DealMoneyCopy(
            at: MoneyAt.cleer,
            line: isBuyer ? tr.buyLineRiderBuyer(amount) : tr.buyLineRiderSeller(amount, buyer),
            mirror: tr.buySeesSameTimeline(other));
      }
      if (moving) {
        return isBuyer
            ? DealMoneyCopy(at: MoneyAt.cleer, line: tr.buyLineTravelBuyer(amount), mirror: sees(tr.buySeesOnWaySeller(buyer)))
            : DealMoneyCopy(at: MoneyAt.cleer, line: tr.buyLineTravelSeller(amount), mirror: sees(tr.buySeesOnWayBuyer));
      }
      return isBuyer
          ? DealMoneyCopy(
              at: MoneyAt.cleer,
              line: tr.buyLineHeldBuyer(amount, seller),
              mirror: sees(tr.buySeesPaidHeldSeller(buyer, amount), physical ? tr.buyBtnSendItem : null))
          : DealMoneyCopy(at: MoneyAt.cleer, line: tr.buyLineHeldSeller(amount, buyer), mirror: sees(tr.buySeesPaidHeldBuyer(amount)));
    case AgreementStatus.readyForRelease:
      return isBuyer
          ? DealMoneyCopy(at: MoneyAt.cleer, line: tr.buyLineCheckBuyer(amount), mirror: sees(tr.buySeesDeliveredSeller(buyer)))
          : DealMoneyCopy(at: MoneyAt.cleer, line: tr.buyLineCheckSeller(amount, buyer), mirror: sees(tr.buySeesCheckBuyer, tr.buyBtnCheckRelease));
    case AgreementStatus.disputed:
      return DealMoneyCopy(at: MoneyAt.cleer, line: tr.buyLineDisputed(amount), mirror: sees(tr.buySeesDisputed));
    case AgreementStatus.processingRelease:
      return isBuyer
          ? DealMoneyCopy(at: MoneyAt.seller, line: tr.buyLineReleasingBuyer(amount, seller), mirror: sees(tr.buySeesReleasedSeller))
          : DealMoneyCopy(at: MoneyAt.seller, line: tr.buyLineReleasingSeller(amount), mirror: sees(tr.buySeesReleasedBuyer(seller)));
    case AgreementStatus.released:
      return isBuyer
          ? DealMoneyCopy(at: MoneyAt.seller, line: tr.buyLinePaidBuyer(amount, seller), mirror: sees(tr.buySeesReleasedSeller))
          : DealMoneyCopy(at: MoneyAt.seller, line: tr.buyLinePaidSeller(amount), mirror: sees(tr.buySeesReleasedBuyer(seller)));
    case AgreementStatus.cancelled:
    case AgreementStatus.rejected:
      return DealMoneyCopy(at: MoneyAt.buyer, line: paid > 0 ? tr.buyLineRefunded : tr.buyLineEndedUnpaid, mirror: sees(tr.buySeesEnded));
  }
}

/// "Where the money is": buyer → Cleer → seller, with the node that has the money filled in and one line under it.
/// Both people see the same strip, each with their own name marked "(you)".
class MoneyStrip extends StatelessWidget {
  const MoneyStrip({super.key, required this.at, required this.line, required this.buyerName, required this.sellerName, required this.isBuyer});
  final MoneyAt at;
  final String line, buyerName, sellerName;
  final bool isBuyer;

  @override
  Widget build(BuildContext context) {
    Widget node(MoneyAt who, IconData icon, String name, String role) {
      final on = who == at;
      return Expanded(
        child: Column(children: [
          Container(
            width: 40,
            height: 40,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: on ? AppColors.brand : AppColors.white,
              border: Border.all(color: on ? AppColors.brand : AppColors.surfaceSoft, width: 2),
            ),
            child: Icon(icon, size: 18, color: on ? AppColors.white : AppColors.grey500),
          ),
          const Gap(4),
          Text(name,
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              textAlign: TextAlign.center,
              style: context.typo.labelSmall.copyWith(fontSize: 12, fontWeight: FontWeight.w600, color: on ? AppColors.secondary : AppColors.grey800)),
          Text(role, textAlign: TextAlign.center, style: context.typo.labelSmall.copyWith(fontSize: 11, fontWeight: FontWeight.w400, color: AppColors.grey600)),
        ]),
      );
    }

    // The line between two nodes is blue once the money has passed along it.
    Widget link(bool passed) => Container(width: 34, height: 2, margin: const EdgeInsets.only(top: 19), color: passed ? AppColors.brand : AppColors.surfaceSoft);
    return Semantics(
      container: true,
      label: line,
      child: Container(
        key: const Key('money-strip'),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: AppColors.white, border: Border.all(color: AppColors.border), borderRadius: BorderRadius.circular(16)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
            Expanded(child: Text(tr.buyMoneyTitle, style: context.typo.labelMedium.copyWith(fontSize: 13, fontWeight: FontWeight.w600, color: AppColors.grey1000))),
            Text(tr.buyMoneyBothSee, style: context.typo.labelSmall.copyWith(fontSize: 11, fontWeight: FontWeight.w400, color: AppColors.grey600)),
          ]),
          const Gap(12),
          ExcludeSemantics(
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              node(MoneyAt.buyer, PhosphorIconsFill.user, isBuyer ? tr.buyMoneyYou(buyerName) : buyerName, tr.buyMoneyBuyer),
              link(at != MoneyAt.buyer),
              node(MoneyAt.cleer, PhosphorIconsFill.lockSimple, tr.buyMoneyCleer, tr.buyMoneyHolds),
              link(at == MoneyAt.seller),
              node(MoneyAt.seller, PhosphorIconsFill.storefront, isBuyer ? sellerName : tr.buyMoneyYou(sellerName), tr.buyMoneySeller),
            ]),
          ),
          const Gap(10),
          Text(line,
              textAlign: TextAlign.center,
              style: context.typo.bodySmall.copyWith(fontSize: 12, height: 1.4, fontWeight: FontWeight.w500, color: AppColors.grey800)),
        ]),
      ),
    );
  }
}

/// The dashed box that says what the other person sees on their screen right now.
class MirrorBox extends StatelessWidget {
  const MirrorBox(this.text, {super.key, this.onTap});
  final String text;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: AppColors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: const BorderSide(color: AppColors.brandLine)),
        child: InkWell(
          key: const Key('mirror-box'),
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Icon(PhosphorIconsRegular.eye, size: 16, color: AppColors.brand),
              const Gap(8),
              Expanded(child: Text(text, style: context.typo.bodySmall.copyWith(fontSize: 12, height: 1.4, color: AppColors.grey800))),
            ]),
          ),
        ),
      );
}

/// "You’re the buyer" / "You’re the seller".
class RolePill extends StatelessWidget {
  const RolePill({super.key, required this.isBuyer});
  final bool isBuyer;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
        decoration: BoxDecoration(color: AppColors.brandTint, borderRadius: BorderRadius.circular(20)),
        child: Text(isBuyer ? tr.buyRoleBuyer : tr.buyRoleSeller,
            style: context.typo.labelSmall.copyWith(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.secondary)),
      );
}

/// The buyer's and seller's first names on a deal, for the strip.
(String buyer, String seller) dealFirstNames(Agreement agreement) => (
      _first(agreement.senderName ?? agreement.sender?.firstName, tr.buyMoneyBuyer),
      _first(agreement.recipientName ?? agreement.recipient?.firstName, tr.buyMoneySeller),
    );
