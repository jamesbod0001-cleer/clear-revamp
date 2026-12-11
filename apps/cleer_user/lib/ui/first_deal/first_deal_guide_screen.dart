import 'package:cleer/domain/policies/first_deal.dart';
import 'package:cleer/domain/providers/agreement/agreement_provider.dart';
import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/domain/providers/v6/v6_providers.dart' show trustedPersonProvider;
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/agreements/agreement_details/widgets/agreement_details_screen.dart' show nextStepCopy;
import 'package:cleer/ui/agreements/agreement_details/widgets/deal_money_strip.dart';
import 'package:cleer/ui/agreements/agreement_details/widgets/inspection_checks.dart';
import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/core/format/naira.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/first_deal/first_deal_done_screen.dart';
import 'package:cleer/ui/home/home/widgets/needs_action_copy.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer_ui/widgets/bottom_sheets/custom_bottom_sheet.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// First-2-Guide: someone's first deal, one step at a time. It shows the five steps, where this deal is, what this
/// person does now, who has the money, and how to reach Cleer Support. Every line comes from the deal itself: no
/// named helper and no reply time is promised.

/// A first name, or "the buyer" / "the seller" when the deal has no name.
String _first(String? name, String fallback) => name == null || name.trim().isEmpty ? fallback : name.trim().split(' ').first;

/// The short names under the five circles. A meetup is never "on its way", and a job is "in progress".
List<String> firstDealStepNames(Agreement a, {Shipment? shipment}) => [
      tr.guideStepAgreed,
      tr.guideStepPaid,
      a.category != AgreementCategory.physicalGoods
          ? tr.guideStepWork
          : shipment?.kind == DeliveryKind.meetup
              ? tr.guideStepMeet
              : tr.guideStepOnWay,
      tr.guideStepCheck,
      tr.guideStepDone,
    ];

/// What the "You are here" card says for [a] as this person sees it. [trustedName] is the person in Nigeria a buyer
/// asked to check the item for them. Text between ** ** is shown bold.
({String title, String body}) firstDealHereCopy(Agreement a, {required String? me, Shipment? shipment, String? trustedName}) {
  final isBuyer = (a.senderId ?? a.sender?.id) == me;
  final buyer = _first(a.senderName ?? a.sender?.firstName, tr.theBuyer);
  final seller = _first(a.recipientName ?? a.recipient?.firstName, tr.theSeller);
  final other = isBuyer ? seller : buyer;
  final physical = a.category == AgreementCategory.physicalGoods;
  final step = firstDealStep(a, shipment: shipment);
  switch (step) {
    case 0:
      final maker = a.initiatorId ?? a.initiator?.id;
      final iMadeIt = maker != null ? maker == me : (a.initiatorRole == InitiatorRole.sender) == isBuyer;
      if (iMadeIt) return (title: tr.guideWaitAcceptTitle(other), body: isBuyer ? tr.guideWaitAcceptBuyerBody(other) : tr.guideWaitAcceptSellerBody(other));
      return (title: tr.guideAcceptTitle, body: isBuyer ? tr.guideAcceptBuyerBody : tr.guideAcceptSellerBody(other));
    case 1:
      if (!isBuyer) return (title: tr.guideWaitPayTitle(other), body: tr.guideWaitPayBody);
      // Before paying, a buyer may first have to say where it goes, or wait for the seller's delivery price.
      if (a.needsDeliveryAddress || (a.hasDeliveryAddress && a.deliveryChoice == null)) {
        final (head, sub) = needsActionCopy(a, me);
        return (title: head, body: sub);
      }
      return (title: tr.guidePayTitle(naira(a.amount)), body: tr.guidePayBody(other));
    case 2 || 3 when physical:
      final (title, body, _, _) = nextStepCopy(a, isBuyer: isBuyer, shipment: shipment);
      if (!isBuyer || step == 3) return (title: title, body: body);
      final s = shipment != null && shipment.isActive ? shipment : null;
      final moving = s != null &&
          const {ShipmentStatus.pickedUp, ShipmentStatus.inTransit, ShipmentStatus.outForDelivery, ShipmentStatus.atPark}.contains(s.status);
      // A parcel leaving Nigeria: longer on the road, and customs is the receiver's to pay, to the carrier only.
      if (a.shippedAbroad && moving) return (title: title, body: tr.guideAbroadParcelBody);
      if (trustedName != null && trustedName.trim().isNotEmpty) return (title: title, body: tr.guideTrustedBody(_first(trustedName, other)));
      if (moving && s.kind == DeliveryKind.rider) return (title: title, body: tr.guideRiderBody);
      if (moving && s.kind != DeliveryKind.meetup && s.method == DeliveryMethod.courier) return (title: title, body: tr.guideCourierBody);
      return (title: title, body: body);
    case 2:
      return isBuyer
          ? (title: tr.guideWorkBuyerTitle(other), body: tr.guideWorkBuyerBody)
          : (title: tr.guideWorkSellerTitle(other), body: tr.guideWorkSellerBody(other));
    case 3:
      return isBuyer
          ? (title: tr.guideCheckWorkTitle, body: tr.guideCheckWorkBody(other))
          : (title: tr.guideWorkCheckingTitle(other), body: tr.guideWorkCheckingBody(other));
    case null:
      // A dispute or a deal that ended: no step is the current one. The page says what happened and where the money is.
      final line = dealMoneyCopy(a, isBuyer: isBuyer, shipment: shipment).line;
      return a.status == AgreementStatus.disputed ? (title: tr.tlIssue, body: tr.tlIssueSub) : (title: tr.tlCancelled, body: line);
    default:
      return (title: tr.guideDoneTitle, body: dealMoneyCopy(a, isBuyer: isBuyer, shipment: shipment).line);
  }
}

/// [text] with the parts between ** ** in semibold.
List<InlineSpan> _emphasis(String text) => [
      for (final (i, part) in text.split('**').indexed)
        TextSpan(text: part, style: i.isOdd ? const TextStyle(fontWeight: FontWeight.w600) : null),
    ];

class FirstDealGuideScreen extends ConsumerWidget {
  const FirstDealGuideScreen({super.key, required this.agreement});

  /// The deal as the page that opened this one had it; the page then follows the deal as it changes.
  final Agreement agreement;

  static Future<void> open(BuildContext context, Agreement agreement) =>
      Navigator.of(context).push<void>(MaterialPageRoute<void>(builder: (_) => FirstDealGuideScreen(agreement: agreement)));

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = agreement.id!;
    final a = ref.watch(agreementDetailsProvider(id)).value ?? agreement;
    final user = ref.watch(userProfileProvider).value;
    final me = user?.id;
    final isBuyer = (a.senderId ?? a.sender?.id) == me;
    final physical = a.category == AgreementCategory.physicalGoods;
    const paid = [AgreementStatus.funded, AgreementStatus.inProgress, AgreementStatus.readyForRelease];
    final shipment = physical && paid.contains(a.status) ? ref.watch(agreementDeliveryProvider(id)).value?.shipment : null;
    final step = firstDealStep(a, shipment: shipment);
    final waiting = step == 2 || step == 3;
    // Someone the buyer asked to receive and check it for them.
    final trusted = isBuyer && waiting && !ref.watch(guestModeProvider) ? ref.watch(trustedPersonProvider(id)).value : null;
    final copy = firstDealHereCopy(a, me: me, shipment: shipment, trustedName: trusted?.name);
    final money = dealMoneyCopy(a, isBuyer: isBuyer, shipment: shipment);
    final names = firstDealStepNames(a, shipment: shipment);
    final finished = step == firstDealSteps;
    final (_, _, cta, _) = physical && waiting ? nextStepCopy(a, isBuyer: isBuyer, shipment: shipment) : (null, null, null, null);
    // A buyer who isn't in Nigeria can't be at the door: they can ask someone they trust to check it for them.
    final offerTrusted = isBuyer && physical && step == 2 && !a.shippedAbroad && trusted == null && phoneOutsideNigeria(user?.phoneNumber);

    return Scaffold(
      backgroundColor: AppColors.surfaceMuted,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600),
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.stretch,
              children: [
                Padding(
                  padding: const EdgeInsets.fromLTRB(10, 0, 18, 0),
                  child: SizedBox(
                    height: 56,
                    child: Row(
                      children: [
                        IconButton(
                          key: const Key('guide-back'),
                          tooltip: tr.back,
                          onPressed: () => Navigator.of(context).maybePop(),
                          icon: const PhosphorIcon(PhosphorIconsBold.arrowLeft, size: 20, color: AppColors.secondary),
                        ),
                        const Gap(4),
                        Expanded(
                          child: Text(
                            tr.guideBar(a.shortCode),
                            maxLines: 1,
                            overflow: TextOverflow.ellipsis,
                            style: context.typo.labelMedium.copyWith(fontSize: 14, height: 1.3, fontWeight: FontWeight.w600, color: AppColors.grey800),
                          ),
                        ),
                        if (a.participants?.contains(me) ?? false) RolePill(isBuyer: isBuyer),
                      ],
                    ),
                  ),
                ),
                Expanded(
                  child: ListView(
                    padding: const EdgeInsets.fromLTRB(18, 12, 18, 28),
                    children: [
                      _StepStrip(names: names, current: step ?? 0, live: step != null),
                      const Gap(12),
                      _HereCard(
                        pill: step == null ? null : finished ? tr.guideAllDone(firstDealSteps) : tr.guideHere(step + 1, firstDealSteps),
                        title: copy.title,
                        body: copy.body,
                        links: [
                          if (isBuyer && waiting)
                            (
                              const Key('guide-how-to-check'),
                              PhosphorIconsFill.checkCircle,
                              physical ? tr.guideHowToCheck : tr.guideHowToCheckWork,
                              () => _showChecks(context, a, physical: physical),
                            ),
                          if (offerTrusted)
                            (
                              const Key('guide-add-trusted'),
                              PhosphorIconsFill.userPlus,
                              tr.guideAddTrusted,
                              () => TrustedPersonRoute(id: id, $extra: a).push<void>(context),
                            ),
                        ],
                      ),
                      const Gap(12),
                      _MoneyRow(at: money.at, line: money.line),
                      const Gap(12),
                      KitCard(
                        child: Column(
                          crossAxisAlignment: CrossAxisAlignment.stretch,
                          children: [
                            Row(
                              children: [
                                Container(
                                  width: 44,
                                  height: 44,
                                  decoration: const BoxDecoration(color: AppColors.brandTint, shape: BoxShape.circle),
                                  child: const Center(child: PhosphorIcon(PhosphorIconsDuotone.chatsCircle, size: 20, color: AppColors.brandDeep)),
                                ),
                                const Gap(12),
                                Expanded(
                                  child: Column(
                                    crossAxisAlignment: CrossAxisAlignment.start,
                                    children: [
                                      Text(tr.guideSupportTitle, style: context.typo.labelMedium.copyWith(fontSize: 14, height: 1.3, fontWeight: FontWeight.w600, color: AppColors.grey1000)),
                                      Text(tr.guideSupportBody, style: context.typo.bodySmall.copyWith(fontSize: 12, height: 1.4, fontWeight: FontWeight.w400, color: AppColors.grey600)),
                                    ],
                                  ),
                                ),
                              ],
                            ),
                            const Gap(10),
                            SizedBox(
                              height: 42,
                              child: OutlinedButton.icon(
                                key: const Key('guide-ask-support'),
                                onPressed: () => HelpSupportRoute().push<void>(context),
                                style: OutlinedButton.styleFrom(
                                  foregroundColor: AppColors.secondary,
                                  side: const BorderSide(color: AppColors.border),
                                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12)),
                                ),
                                icon: const PhosphorIcon(PhosphorIconsFill.chatCircleDots, size: 16, color: AppColors.secondary),
                                label: Text(tr.guideAskSupport, style: context.typo.labelMedium.copyWith(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.secondary)),
                              ),
                            ),
                          ],
                        ),
                      ),
                      if (!finished && step != null) ...[
                        const Gap(12),
                        KitCard(
                          key: const Key('guide-what-next'),
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                          onTap: () => FirstDealDoneScreen.open(context, a, preview: true),
                          child: Row(
                            children: [
                              const KitIconBox(PhosphorIconsDuotone.confetti, fg: AppColors.secondary),
                              const Gap(12),
                              Expanded(
                                child: Column(
                                  crossAxisAlignment: CrossAxisAlignment.start,
                                  children: [
                                    Text(tr.guideWhatNext, style: context.typo.labelMedium.copyWith(fontSize: 14, height: 1.3, fontWeight: FontWeight.w600, color: AppColors.grey1000)),
                                    Text(tr.guideWhatNextSub(firstDealSteps), style: context.typo.bodySmall.copyWith(fontSize: 12, height: 1.35, fontWeight: FontWeight.w400, color: AppColors.grey600)),
                                  ],
                                ),
                              ),
                              const Gap(8),
                              const PhosphorIcon(PhosphorIconsBold.caretRight, size: 14, color: AppColors.grey600),
                            ],
                          ),
                        ),
                      ],
                    ],
                  ),
                ),
                Padding(
                  padding: const EdgeInsets.fromLTRB(18, 10, 18, 18),
                  child: KeyedSubtree(
                    key: const Key('guide-primary'),
                    child: KitPrimaryButton(
                      label: finished ? tr.guideSeeDone : cta ?? tr.guideBackToDeal,
                      onPressed: finished
                          ? () => FirstDealDoneScreen.open(context, a)
                          : cta != null
                              ? () => DeliveryRoute(id: id).push<void>(context)
                              : () => Navigator.of(context).maybePop(),
                    ),
                  ),
                ),
              ],
            ),
          ),
        ),
      ),
    );
  }
}

/// The three checks for this kind of item or job, the same list the buyer gets when it arrives.
Future<void> _showChecks(BuildContext context, Agreement a, {required bool physical}) {
  final (checks, _) = inspectionChecks(inspectionKind(category: a.category, itemName: a.description.split(',').first, perishable: false));
  return CustomBottomSheet.show<void>(
    context: context,
    scrollable: true,
    child: Builder(
      builder: (context) => Column(
        key: const Key('guide-checks'),
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(physical ? tr.guideHowToCheck : tr.guideHowToCheckWork, style: context.typo.titleMedium.copyWith(fontWeight: FontWeight.w600, color: AppColors.secondary)),
          const Gap(4),
          Text(tr.guideHowToCheckSub, style: context.typo.bodySmall.copyWith(fontSize: 13, height: 1.45, color: AppColors.grey600)),
          const Gap(12),
          for (final (i, check) in checks.indexed)
            Padding(
              padding: const EdgeInsets.symmetric(vertical: 6),
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Container(
                    width: 22,
                    height: 22,
                    decoration: const BoxDecoration(color: AppColors.brandTint, shape: BoxShape.circle),
                    child: Center(child: Text('${i + 1}', style: context.typo.labelSmall.copyWith(fontSize: 11, fontWeight: FontWeight.w700, color: AppColors.brandDeep))),
                  ),
                  const Gap(10),
                  Expanded(child: Text(check, style: context.typo.bodyMedium.copyWith(fontSize: 14, height: 1.45, color: AppColors.grey1000))),
                ],
              ),
            ),
          const Gap(14),
          KitPrimaryButton(label: tr.gotIt, onPressed: () => Navigator.of(context).maybePop()),
        ],
      ),
    ),
  );
}

/// The five circles: a tick on each finished step, the number on the current one in blue, the rest in outline.
class _StepStrip extends StatelessWidget {
  const _StepStrip({required this.names, required this.current, required this.live});
  final List<String> names;
  final int current;
  /// False for a deal in a dispute or ended: no step is marked as the current one.
  final bool live;

  @override
  Widget build(BuildContext context) => KitCard(
        key: const Key('guide-steps'),
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 14),
        child: Row(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            for (final (i, name) in names.indexed)
              Expanded(
                child: Builder(builder: (context) {
                  final done = live && i < current;
                  final here = live && i == current;
                  final fill = done ? AppColors.success : here ? AppColors.brandDeep : AppColors.white;
                  return Semantics(
                    key: Key('guide-step-${i + 1}-${done ? 'done' : here ? 'here' : 'later'}'),
                    container: true,
                    child: Column(
                      children: [
                        Container(
                          width: 28,
                          height: 28,
                          decoration: BoxDecoration(shape: BoxShape.circle, color: fill, border: Border.all(color: done || here ? fill : AppColors.border, width: 2)),
                          child: Center(
                            child: done
                                ? const PhosphorIcon(PhosphorIconsBold.check, size: 14, color: AppColors.white)
                                : Text('${i + 1}', style: context.typo.labelSmall.copyWith(fontSize: 12, height: 1, fontWeight: FontWeight.w700, color: here ? AppColors.white : AppColors.grey600)),
                          ),
                        ),
                        const Gap(4),
                        Text(
                          name,
                          textAlign: TextAlign.center,
                          style: context.typo.labelSmall.copyWith(fontSize: 10, height: 1.25, fontWeight: FontWeight.w600, color: done || here ? AppColors.grey800 : AppColors.grey600),
                        ),
                      ],
                    ),
                  );
                }),
              ),
          ],
        ),
      );
}

/// "You are here · step 3 of 5", what is happening and what this person does, with any links under it.
class _HereCard extends StatelessWidget {
  const _HereCard({required this.pill, required this.title, required this.body, required this.links});
  /// Null for a deal in a dispute or ended, which is on no step.
  final String? pill;
  final String title, body;
  final List<(Key, IconData, String, VoidCallback)> links;

  @override
  Widget build(BuildContext context) => Container(
        key: const Key('guide-here'),
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: AppColors.brandTint, borderRadius: BorderRadius.circular(16), border: Border.all(color: AppColors.brandLine)),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (pill case final pill?) ...[
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                decoration: BoxDecoration(color: AppColors.white, borderRadius: BorderRadius.circular(20)),
                child: Text(pill, style: context.typo.labelSmall.copyWith(fontSize: 11, height: 1.3, fontWeight: FontWeight.w700, color: AppColors.brandDeep)),
              ),
              const Gap(8),
            ],
            Text(title, style: context.typo.titleMedium.copyWith(fontSize: 17, height: 1.3, fontWeight: FontWeight.w600, color: AppColors.secondary)),
            const Gap(4),
            Text.rich(
              TextSpan(children: _emphasis(body)),
              key: const Key('guide-here-body'),
              style: context.typo.bodyMedium.copyWith(fontSize: 14, height: 1.5, fontWeight: FontWeight.w400, color: AppColors.grey800),
            ),
            for (final (key, icon, label, onTap) in links) ...[
              const Gap(10),
              InkWell(
                key: key,
                onTap: onTap,
                borderRadius: BorderRadius.circular(8),
                child: Row(
                  children: [
                    PhosphorIcon(icon, size: 16, color: AppColors.brandDeep),
                    const Gap(6),
                    Expanded(child: Text(label, style: context.typo.labelMedium.copyWith(fontSize: 13, height: 1.3, fontWeight: FontWeight.w600, color: AppColors.brandDeep))),
                  ],
                ),
              ),
            ],
          ],
        ),
      );
}

/// Buyer, Cleer, seller, with the one that has the money filled in, and the line that says so.
class _MoneyRow extends StatelessWidget {
  const _MoneyRow({required this.at, required this.line});
  final MoneyAt at;
  final String line;

  @override
  Widget build(BuildContext context) {
    Widget node(MoneyAt who, IconData icon, String label) {
      final on = who == at;
      return Expanded(
        child: Column(
          children: [
            Container(
              width: 36,
              height: 36,
              decoration: BoxDecoration(shape: BoxShape.circle, color: on ? AppColors.brandDeep : AppColors.white, border: Border.all(color: on ? AppColors.brandDeep : AppColors.border, width: 2)),
              child: Center(child: PhosphorIcon(icon, size: 16, color: on ? AppColors.white : AppColors.grey600)),
            ),
            const Gap(4),
            Text(label, textAlign: TextAlign.center, style: context.typo.labelSmall.copyWith(fontSize: 11, height: 1.3, fontWeight: FontWeight.w600, color: on ? AppColors.secondary : AppColors.grey700)),
          ],
        ),
      );
    }

    Widget link() => Container(width: 30, height: 2, margin: const EdgeInsets.only(top: 17), color: AppColors.border);
    return Semantics(
      container: true,
      label: line,
      child: KitCard(
        key: Key('guide-money-${at.name}'),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        child: Column(
          children: [
            ExcludeSemantics(
              child: Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  node(MoneyAt.buyer, PhosphorIconsFill.user, tr.firstBuyer),
                  link(),
                  node(MoneyAt.cleer, PhosphorIconsFill.lockSimple, tr.firstCleerHolds),
                  link(),
                  node(MoneyAt.seller, PhosphorIconsFill.storefront, tr.firstSeller),
                ],
              ),
            ),
            const Gap(8),
            Text(line, textAlign: TextAlign.center, style: context.typo.bodySmall.copyWith(fontSize: 12, height: 1.4, fontWeight: FontWeight.w500, color: AppColors.grey800)),
          ],
        ),
      ),
    );
  }
}

/// On the deal page, for someone's first deal only: one row that opens the guide (or, once it is finished, what the
/// first deal started). Shows nothing for anyone who has finished a deal before, and nothing in the preview.
class FirstDealGuideEntry extends ConsumerWidget {
  const FirstDealGuideEntry({super.key, required this.agreement});
  final Agreement agreement;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (watchIsFirstDeal(ref, agreement) != true) return const SizedBox.shrink();
    final step = firstDealStep(agreement);
    if (step == null) return const SizedBox.shrink();
    final done = step == firstDealSteps;
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: KitCard(
        key: const Key('deal-first-guide'),
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        borderColor: AppColors.brandLine,
        color: AppColors.brandTint,
        onTap: () => done ? FirstDealDoneScreen.open(context, agreement) : FirstDealGuideScreen.open(context, agreement),
        child: Row(
          children: [
            const KitIconBox(PhosphorIconsDuotone.listChecks, bg: AppColors.white, fg: AppColors.secondary),
            const Gap(12),
            Expanded(
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(done ? tr.guideDoneTitle : tr.guideEntryTitle(step + 1, firstDealSteps),
                      style: context.typo.labelMedium.copyWith(fontSize: 14, height: 1.3, fontWeight: FontWeight.w600, color: AppColors.secondary)),
                  Text(done ? tr.guideSeeDone : tr.guideEntrySub, style: context.typo.bodySmall.copyWith(fontSize: 12, height: 1.35, fontWeight: FontWeight.w400, color: AppColors.grey800)),
                ],
              ),
            ),
            const Gap(8),
            const PhosphorIcon(PhosphorIconsBold.caretRight, size: 14, color: AppColors.brandDeep),
          ],
        ),
      ),
    );
  }
}
