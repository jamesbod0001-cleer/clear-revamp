import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/providers/guest/sample_svc.dart';
import 'package:cleer/domain/providers/service/service_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/domain/providers/v7/cancel_providers.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/agreements/agreement_details/view_model/mark_service_completed_view_model.dart';
import 'package:cleer/ui/cancel/cancel_widgets.dart' show RequestCancelSheet;
import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/common/flow_page.dart';
import 'package:cleer/ui/core/format/naira.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/service/service_common.dart';
import 'package:cleer/ui/service/service_staged_screens.dart';
import 'package:cleer_api/cleer_api.dart' show growthRepositoryProvider;
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_core/models/milestone/milestone_enums.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:share_plus/share_plus.dart';

// ---------------- Kinds of order ----------------

String orderKindName(OrderKind k) => switch (k) {
      OrderKind.cake => tr.svcKindCake,
      OrderKind.owambeFood => tr.svcKindOwambe,
      OrderKind.asoEbi => tr.svcKindAsoEbi,
      OrderKind.makeup => tr.svcKindMakeup,
      OrderKind.photoVideo => tr.svcKindPhoto,
      OrderKind.entertainment => tr.svcKindEntertainment,
      OrderKind.rentals => tr.svcKindRentals,
      OrderKind.hair => tr.svcKindHair,
      OrderKind.other => tr.svcKindOther,
    };

IconData orderKindIcon(OrderKind k) => switch (k) {
      OrderKind.cake => PhosphorIconsFill.cake,
      OrderKind.owambeFood => PhosphorIconsFill.forkKnife,
      OrderKind.asoEbi => PhosphorIconsFill.needle,
      OrderKind.makeup => PhosphorIconsFill.paintBrush,
      OrderKind.photoVideo => PhosphorIconsFill.camera,
      OrderKind.entertainment => PhosphorIconsFill.musicNotes,
      OrderKind.rentals => PhosphorIconsFill.armchair,
      OrderKind.hair => PhosphorIconsFill.scissors,
      OrderKind.other => PhosphorIconsFill.dotsThreeCircle,
    };

/// The usual deposit, read from the rules: "50% deposit", "In 3 parts", or "You choose".
String orderKindDeposit(OrderKind k) {
  final parts = k.partPercents;
  if (parts != null) return tr.svcInParts(parts.length);
  if (k.sellerChooses) return tr.svcYouChoose;
  return tr.svcPercentDeposit(k.depositPercent ?? CleerRules.depositPercentChoices.first);
}

// ---------------- Dep-1 · What is the order for? ----------------

class DepKindScreen extends HookWidget {
  const DepKindScreen({super.key, this.kinds});

  /// The kinds offered; every kind by default (the ones paid in parts open the staged set-up).
  final List<OrderKind>? kinds;

  @override
  Widget build(BuildContext context) {
    final picked = useState<OrderKind?>(null);
    final list = kinds ?? OrderKind.values;
    return FlowPage(
      title: tr.svcNewOrder,
      listenText: tr.svcKindListen,
      primaryLabel: tr.svcNext,
      primaryKey: const Key('svc-kind-next'),
      onPrimary: picked.value == null ? null : () => openOrderSetup(context, picked.value!),
      children: [
        FlowHeading(tr.svcKindQuestion, sub: tr.svcKindSub),
        for (final k in list)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: KitOptionTile(
              key: Key('svc-kind-${k.name}'),
              icon: orderKindIcon(k),
              title: orderKindName(k),
              subtitle: orderKindDeposit(k),
              selected: picked.value == k,
              onTap: () => picked.value = k,
            ),
          ),
        const Gap(6),
        KitNote(icon: PhosphorIconsFill.shieldCheck, text: tr.svcDepositWhy),
      ],
    );
  }
}

/// Where each kind of order is set up.
/// Deposit kinds go to the deposit set-up; kinds paid in parts (an event, a tailor's fittings) to the staged set-up.
void openOrderSetup(BuildContext context, OrderKind kind) =>
    svcPush<void>(context, kind.partPercents == null ? DepSetupScreen(kind: kind) : SvcQuoteScreen(kind: kind));

// ---------------- Dep-2 · Set the deposit ----------------

class DepSetupScreen extends HookConsumerWidget {
  const DepSetupScreen({super.key, required this.kind});
  final OrderKind kind;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final guest = ref.watch(guestModeProvider);
    final trust = ref.watch(storefrontEligibilityProvider).value?.trustScore;
    final today = svcToday();
    final name = useTextEditingController(text: guest ? 'Amaka' : '');
    final phone = useTextEditingController();
    final what = useTextEditingController(text: guest ? '3 tiers, red velvet' : '');
    final price = useTextEditingController(text: guest ? '45000' : '');
    useListenable(name);
    useListenable(what);
    useListenable(price);
    final day = useState<DateTime?>(guest ? today.add(const Duration(days: 11)) : null);
    final time = useState(const TimeOfDay(hour: 10, minute: 0));
    final percent = useState(kind.depositPercent ?? CleerRules.depositPercentChoices[1]);
    final otherPercent = useState(false);
    final startDays = useState(CleerRules.depositStartDayChoices.first);
    final otherDays = useState(false);
    final busy = useState(false);
    final sent = useState<String?>(null);

    final amount = double.tryParse(price.text.replaceAll(RegExp(r'[^0-9.]'), '')) ?? 0;
    final collection = day.value;
    final plan = collection == null ? null : DepositPlan(price: amount, percent: percent.value, collectionDay: collection, startDaysBefore: startDays.value);
    final problem = plan == null ? (amount > 0 ? DepositPlanProblem.collectionDay : DepositPlanProblem.price) : plan.problem(today: today, trustScore: trust);
    final who = name.text.trim().isEmpty ? tr.svcTheCustomer : name.text.trim();
    final maxDays = DepositPlan.maxStartDays(trustScore: trust);
    final title = name.text.trim().isEmpty ? orderKindName(kind) : tr.svcOrderFor(orderKindName(kind), name.text.trim());

    Future<void> pickDay() async {
      final d = await showDatePicker(
        context: context,
        firstDate: today.add(const Duration(days: 1)).toLocal(),
        lastDate: today.add(const Duration(days: 365)).toLocal(),
        initialDate: (collection ?? today.add(const Duration(days: 7))).toLocal(),
      );
      if (d != null) day.value = DateTime.utc(d.year, d.month, d.day);
    }

    Future<void> pickTime() async {
      final t = await showTimePicker(context: context, initialTime: time.value);
      if (t != null) time.value = t;
    }

    Future<void> send() async {
      final p = plan;
      if (p == null || problem != null || what.text.trim().isEmpty) return;
      if (guest) {
        svcSnack(context, tr.svcPreviewSent(who));
        await svcPush<void>(context, const DepOrderScreen(id: SvcSamples.cakeId));
        return;
      }
      busy.value = true;
      try {
        final hhmm = '${time.value.hour.toString().padLeft(2, '0')}:${time.value.minute.toString().padLeft(2, '0')}';
        final deal = await createOrderDeal(
          ref,
          description: name.text.trim().isEmpty ? what.text.trim() : tr.svcOrderDescription(what.text.trim(), name.text.trim()),
          total: p.price,
          phone: phone.text.trim(),
          stages: [
            (name: tr.svcStageDeposit, amount: p.deposit, day: p.startDay),
            (name: tr.svcStageBalance, amount: p.balance, day: p.collectionDay),
          ],
          terms: p.toTerms(kind, collectionTime: hhmm),
        );
        if (!context.mounted) return;
        sent.value = deal.shortCode;
        await Navigator.of(context).pushReplacement(MaterialPageRoute<void>(builder: (_) => DepOrderScreen(id: deal.id!)));
      } on NoPayoutAccount {
        if (context.mounted) svcSnack(context, tr.svcAddBankFirst);
      } catch (e) {
        if (context.mounted) svcSnack(context, failureText(e));
      } finally {
        if (context.mounted) busy.value = false;
      }
    }

    final problemText = switch (problem) {
      DepositPlanProblem.price => tr.svcProblemPrice,
      DepositPlanProblem.percent => tr.svcProblemPercent(CleerRules.depositPercentMin, CleerRules.depositPercentMax),
      DepositPlanProblem.collectionDay => tr.svcProblemDay,
      DepositPlanProblem.startDays => tr.svcProblemStartDays(maxDays),
      DepositPlanProblem.tooLate => tr.svcProblemTooLate,
      null => null,
    };

    return FlowPage(
      title: title,
      listenText: plan == null ? tr.svcSetupListenEmpty : tr.svcSetupListen(naira(plan.deposit), naira(plan.balance), svcDay(plan.startDay)),
      primaryLabel: tr.svcSendTo(who),
      primaryKey: const Key('svc-deposit-send'),
      onPrimary: busy.value || problem != null || what.text.trim().isEmpty ? null : send,
      children: [
        FlowLabel(tr.svcCustomer),
        TextField(key: const Key('svc-dep-name'), controller: name, textCapitalization: TextCapitalization.words, decoration: InputDecoration(labelText: tr.svcCustomerName)),
        const Gap(8),
        TextField(key: const Key('svc-dep-phone'), controller: phone, keyboardType: TextInputType.phone, decoration: InputDecoration(labelText: tr.svcCustomerPhone)),
        const Gap(14),
        FlowLabel(tr.svcWhatAndPrice(orderKindName(kind))),
        TextField(key: const Key('svc-dep-what'), controller: what, decoration: InputDecoration(labelText: tr.svcWhatExactly)),
        const Gap(8),
        TextField(
          key: const Key('svc-dep-price'),
          controller: price,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9]'))],
          decoration: InputDecoration(labelText: tr.svcPriceNaira),
        ),
        const Gap(8),
        Row(children: [
          Expanded(
            child: OutlinedButton.icon(
              key: const Key('svc-dep-day'),
              onPressed: pickDay,
              icon: const PhosphorIcon(PhosphorIconsBold.calendar, size: 16),
              label: Text(collection == null ? tr.svcPickCollectionDay : svcDay(collection)),
            ),
          ),
          const Gap(8),
          Expanded(
            child: OutlinedButton.icon(
              onPressed: pickTime,
              icon: const PhosphorIcon(PhosphorIconsBold.clock, size: 16),
              label: Text(time.value.format(context)),
            ),
          ),
        ]),
        const Gap(16),
        FlowLabel(tr.svcHowMuchDeposit),
        KitChips(children: [
          for (final p in CleerRules.depositPercentChoices)
            KitChip(key: Key('svc-pct-$p'), label: '$p%', selected: !otherPercent.value && percent.value == p, onTap: () {
              otherPercent.value = false;
              percent.value = p;
            }),
          KitChip(label: tr.svcOther, selected: otherPercent.value, onTap: () => otherPercent.value = true),
        ]),
        if (otherPercent.value)
          Slider(
            value: percent.value.toDouble(),
            min: CleerRules.depositPercentMin.toDouble(),
            max: CleerRules.depositPercentMax.toDouble(),
            divisions: (CleerRules.depositPercentMax - CleerRules.depositPercentMin) ~/ 5,
            label: '${percent.value}%',
            onChanged: (v) => percent.value = v.round(),
          ),
        if (plan != null && amount > 0) ...[
          const Gap(8),
          KitCard(
            child: Column(children: [
              FlowRow(tr.svcDepositNow, naira(plan.deposit), strong: true),
              Text(tr.svcDepositNowSub(who), style: context.typo.bodySmall.copyWith(color: AppColors.grey700)),
              const Divider(height: 18),
              FlowRow(tr.svcBalanceOnCollect, naira(plan.balance)),
              Text(tr.svcBalanceOnCollectSub, style: context.typo.bodySmall.copyWith(color: AppColors.grey700)),
              const Divider(height: 18),
              FlowRow(tr.svcTotal, naira(plan.price), strong: true),
            ]),
          ),
        ],
        const Gap(16),
        FlowLabel(tr.svcStartDaysQuestion),
        KitChips(children: [
          for (final d in CleerRules.depositStartDayChoices.where((d) => d <= maxDays))
            KitChip(key: Key('svc-days-$d'), label: tr.svcDays(d), selected: !otherDays.value && startDays.value == d, onTap: () {
              otherDays.value = false;
              startDays.value = d;
            }),
          KitChip(label: tr.svcOther, selected: otherDays.value, onTap: () => otherDays.value = true),
        ]),
        if (otherDays.value)
          Slider(
            value: startDays.value.clamp(1, maxDays).toDouble(),
            min: 1,
            max: maxDays.toDouble(),
            divisions: maxDays > 1 ? maxDays - 1 : null,
            label: tr.svcDays(startDays.value),
            onChanged: (v) => startDays.value = v.round(),
          ),
        const Gap(10),
        if (problemText != null && (amount > 0 || collection != null))
          KitBanner(key: const Key('svc-dep-problem'), tone: KitTone.warn, text: problemText)
        else if (plan != null && problem == null)
          KitBanner(
            key: const Key('svc-dep-explain'),
            tone: KitTone.info,
            icon: PhosphorIconsFill.calendarCheck,
            text: tr.svcStartExplain(svcDay(plan.startDay), naira(plan.deposit), who),
          ),
        if (maxDays < CleerRules.depositStartDaysMaxExcellent) ...[
          const Gap(8),
          KitNote(text: tr.svcEarlyStartNote(CleerRules.depositEarlyStartTrustMin, CleerRules.depositStartDaysMaxExcellent)),
        ],
      ],
    );
  }
}

// ---------------- Dep-3 · What the customer sees ----------------

/// The deposit order's terms, agreed before paying: what is paid when, and what happens if the customer cancels.
/// Shown to the buyer on the pay page and the deal page.
class OrderTermsCard extends ConsumerWidget {
  const OrderTermsCard({super.key, required this.agreement, this.canCancel = true});
  final Agreement agreement;
  final bool canCancel;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final plan = DepositPlan.fromTerms(agreement.orderTerms, agreement.amount);
    if (plan == null) return const SizedBox.shrink();
    final seller = (agreement.recipientName ?? agreement.recipient?.firstName ?? '').split(' ').first;
    final who = seller.isEmpty ? tr.svcTheSeller : seller;
    final time = agreement.orderTerms?['collectionTime'] as String?;
    final ended = const [AgreementStatus.cancelled, AgreementStatus.rejected, AgreementStatus.released].contains(agreement.status);
    return KitCard(
      key: const Key('svc-order-terms'),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(time == null ? tr.svcReadyOn(svcDay(plan.collectionDay)) : tr.svcReadyOnAt(svcDay(plan.collectionDay), time),
            style: context.typo.bodyMedium.copyWith(fontWeight: FontWeight.w600, color: AppColors.grey1000)),
        const Gap(8),
        SvcStageRow(lead: '1', title: tr.svcStageDeposit, sub: tr.svcBuyerDepositSub(who, svcDay(plan.startDay)), amount: plan.deposit),
        SvcStageRow(lead: '2', title: tr.svcStageBalance, sub: tr.svcBuyerBalanceSub, amount: plan.balance),
        FlowRow(tr.svcTotal, naira(plan.price), strong: true),
        const Gap(10),
        FlowLabel(tr.svcTermsAgreedNow),
        _Tier(title: tr.svcCancelBefore(svcDay(plan.startDay)), text: tr.svcCancelBeforeText(naira(plan.price))),
        _Tier(title: tr.svcCancelFrom(svcDay(plan.startDay)), text: tr.svcCancelFromText(who, naira(plan.deposit))),
        _Tier(title: tr.svcIfNotDelivered(who), text: tr.svcIfNotDeliveredText),
        if (canCancel && !ended && agreement.id != null)
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              key: const Key('svc-need-cancel'),
              onPressed: () => svcPush<void>(context, DepCancelScreen(id: agreement.id!)),
              child: Text(tr.svcNeedToCancel),
            ),
          ),
      ]),
    );
  }
}

class _Tier extends StatelessWidget {
  const _Tier({required this.title, required this.text});
  final String title, text;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Padding(padding: EdgeInsets.only(top: 3), child: PhosphorIcon(PhosphorIconsFill.circle, size: 8, color: AppColors.brandDeep)),
          const Gap(8),
          Expanded(
            child: Text.rich(TextSpan(children: [
              TextSpan(text: '$title  ', style: const TextStyle(fontWeight: FontWeight.w600)),
              TextSpan(text: text),
            ]), style: context.typo.bodySmall.copyWith(color: AppColors.grey800, height: 1.4)),
          ),
        ]),
      );
}

/// On a deal page: the buyer sees the agreed terms; the seller gets a way into the order's own screen.
class OrderDealEntry extends ConsumerWidget {
  const OrderDealEntry({super.key, required this.agreement, required this.isBuyer});
  final Agreement agreement;
  final bool isBuyer;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final terms = agreement.orderTerms;
    if (terms == null || agreement.id == null) return const SizedBox.shrink();
    if (isBuyer) return terms['kind'] == 'DEPOSIT' ? OrderTermsCard(agreement: agreement) : const SizedBox.shrink();
    return KitCard(
      key: const Key('svc-open-order'),
      onTap: () => openOrderDeal(context, agreement.id!, staged: terms['kind'] == 'STAGED'),
      child: Row(children: [
        const KitIconBox(PhosphorIconsFill.calendarCheck, size: 36),
        const Gap(12),
        Expanded(child: Text(tr.svcOpenOrder, style: context.typo.bodyMedium.copyWith(fontWeight: FontWeight.w600, color: AppColors.grey1000))),
        const PhosphorIcon(PhosphorIconsBold.caretRight, size: 16, color: AppColors.grey600),
      ]),
    );
  }
}

/// Opens the seller's screen for a made-to-order deal.
void openOrderDeal(BuildContext context, String id, {bool staged = false}) =>
    svcPush<void>(context, staged ? StagedJobScreen(id: id) : DepOrderScreen(id: id));

// ---------------- Dep-4 · Deposit paid: the seller's view ----------------

class DepOrderScreen extends HookConsumerWidget {
  const DepOrderScreen({super.key, required this.id});
  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final guest = ref.watch(guestModeProvider);
    final deal = ref.watch(orderDealProvider(id));
    final started = useState(false);
    final marking = guest ? null : ref.watch(markServiceCompletedViewModelProvider(id));
    final d = deal.value;
    final plan = d?.deposit;
    if (d == null || plan == null) {
      return FlowPage(title: tr.svcOrderTitle, children: [
        if (deal.isLoading) const Center(child: Padding(padding: EdgeInsets.all(20), child: CircularProgressIndicator(color: AppColors.brandDeep))),
        if (deal.hasError) KitBanner(tone: KitTone.bad, text: failureText(deal.error!), action: tr.tryAgain, onAction: () => ref.invalidate(orderDealProvider(id))),
        if (d != null && plan == null) KitNote(text: tr.svcNotADepositOrder),
      ]);
    }
    final a = d.agreement;
    final name = d.customer.isEmpty ? tr.svcTheCustomer : d.customer;
    final today = svcToday();
    final paid = !const [AgreementStatus.awaitingFunding, AgreementStatus.awaitingRecipient, AgreementStatus.cancelled, AgreementStatus.rejected].contains(a.status);
    final first = d.milestones.isEmpty ? null : d.milestones.first;
    final second = d.milestones.length > 1 ? d.milestones[1] : null;
    final depositReleased = first?.status == MilestoneStatus.released || first?.status == MilestoneStatus.processingRelease;
    final depositAsked = started.value || first?.status == MilestoneStatus.readyForRelease;
    final balanceAsked = second?.status == MilestoneStatus.readyForRelease;
    final time = d.terms?['collectionTime'] as String?;
    final collectionAt = time == null ? null : _lagosAt(plan.collectionDay, time);
    final late = collectionAt != null && DateTime.now().isAfter(collectionAt.add(CleerRules.collectionLateAfter)) && !balanceAsked && paid;
    final canStart = paid && !depositAsked && !depositReleased && !today.isBefore(plan.startDay);

    Future<void> markDone() async {
      if (guest) {
        started.value = true;
        return;
      }
      await ref.read(markServiceCompletedViewModelProvider(id).notifier).markCompleted();
      ref.invalidate(orderDealProvider(id));
      if (!depositReleased) started.value = true;
    }

    final (String? primary, VoidCallback? onPrimary) = !paid
        ? (tr.svcSharePayLink, () => SharePlus.instance.share(ShareParams(text: tr.svcPayLinkText(name, '${AppConfig.publicBaseUrl}/a/${a.shortCode}'))))
        : canStart
            ? (tr.svcIHaveStarted, markDone)
            : depositReleased && !balanceAsked && a.status != AgreementStatus.released
                ? (tr.svcHandedOver(naira(plan.balance)), markDone)
                : (null, null);

    return FlowPage(
      title: tr.svcOrderFor(orderKindName(d.kind ?? OrderKind.other), name),
      listenText: tr.svcOrderListen(name, naira(plan.deposit), svcDay(plan.startDay)),
      primaryLabel: primary,
      primaryKey: const Key('svc-order-primary'),
      onPrimary: marking?.isLoading == true ? null : onPrimary,
      secondaryLabel: guest || a.chatAccepted ? tr.svcMessage(name) : null,
      onSecondary: guest ? () => svcSnack(context, tr.svcPreviewOnly) : () => AgreementChatRoute(id: id).push(context),
      children: [
        FlowHeading(paid ? tr.svcPaidDeposit(name) : tr.svcWaitingToPay(name), sub: paid ? tr.svcPaidDepositSub : tr.svcWaitingToPaySub),
        if (late) ...[
          KitBanner(
            key: const Key('svc-late'),
            tone: KitTone.warn,
            title: tr.svcDidntCome(name),
            text: tr.svcLateText,
            action: tr.svcWhatCanIDo,
            onAction: () => svcPush<void>(context, DepNoShowScreen(id: id)),
          ),
          const Gap(10),
        ],
        KitCard(
          child: Column(children: [
            SvcStageRow(
              lead: '1',
              done: depositReleased,
              title: tr.svcStageDeposit,
              sub: depositReleased ? tr.svcDepositReleased : tr.svcDepositComes(svcDay(plan.startDay)),
              amount: plan.deposit,
              pill: depositReleased ? tr.svcYours : paid ? tr.svcHeld : null,
              pillTone: depositReleased ? KitTone.good : KitTone.info,
            ),
            SvcStageRow(
              lead: '2',
              done: a.status == AgreementStatus.released,
              title: tr.svcStageBalance,
              sub: tr.svcBalanceHeldSub(name),
              amount: plan.balance,
              pill: paid ? tr.svcHeld : null,
              pillTone: KitTone.info,
            ),
            FlowRow(tr.svcTotal, naira(plan.price), strong: true),
          ]),
        ),
        const Gap(14),
        FlowLabel(tr.svcWhatHappensWhen),
        SvcStageRow(lead: '·', title: tr.svcStartOn(svcDay(plan.startDay)), sub: tr.svcStartOnSub(naira(plan.deposit), name, _hours(CleerRules.milestoneSilence))),
        SvcStageRow(lead: '·', title: tr.svcRemindOn(svcDay(plan.reminderDay), name), sub: tr.svcRemindOnSub),
        SvcStageRow(
          lead: '·',
          title: time == null ? tr.svcCollectionOn(svcDay(plan.collectionDay)) : tr.svcCollectionOnAt(svcDay(plan.collectionDay), time),
          sub: tr.svcCollectionOnSub(name, naira(plan.balance)),
        ),
        if (depositAsked && !depositReleased) ...[
          const Gap(8),
          KitBanner(key: const Key('svc-started'), tone: KitTone.good, icon: PhosphorIconsFill.checkCircle, text: tr.svcStartedSent(name)),
        ],
        if (paid && !canStart && !depositAsked && !depositReleased) ...[
          const Gap(8),
          KitNote(text: tr.svcStartFrom(svcDay(plan.startDay))),
        ],
        if (marking?.hasError == true) ...[
          const Gap(8),
          KitBanner(tone: KitTone.bad, text: failureText(marking!.error!)),
        ],
        const Gap(10),
        KitNote(icon: PhosphorIconsFill.sealCheck, text: tr.svcEarlyStartNote(CleerRules.depositEarlyStartTrustMin, CleerRules.depositStartDaysMaxExcellent)),
        // From the collection day the seller can see what to do if the customer doesn't come (always in preview).
        if (paid && !late && !balanceAsked && (guest || !today.isBefore(plan.collectionDay)))
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              key: const Key('svc-no-show-link'),
              onPressed: () => svcPush<void>(context, DepNoShowScreen(id: id)),
              child: Text(tr.svcDidntCome(name)),
            ),
          ),
      ],
    );
  }
}

/// A Lagos wall-clock time ("10:00") on a calendar day, as a real instant.
DateTime? _lagosAt(DateTime day, String hhmm) {
  final m = RegExp(r'^(\d{2}):(\d{2})$').firstMatch(hhmm);
  if (m == null) return null;
  return DateTime.utc(day.year, day.month, day.day, int.parse(m.group(1)!), int.parse(m.group(2)!)).subtract(const Duration(hours: 1));
}

int _hours(Duration d) => d.inHours;

// ---------------- Dep-6 · The customer cancels ----------------

class DepCancelScreen extends HookConsumerWidget {
  const DepCancelScreen({super.key, required this.id});
  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final guest = ref.watch(guestModeProvider);
    final deal = ref.watch(orderDealProvider(id));
    final a = deal.value?.agreement;
    final plan = a == null ? null : DepositPlan.fromTerms(a.orderTerms, a.amount);
    if (a == null || plan == null) {
      return FlowPage(title: tr.svcCancelTitle, children: [
        if (deal.isLoading) const Center(child: Padding(padding: EdgeInsets.all(20), child: CircularProgressIndicator(color: AppColors.brandDeep))),
        if (deal.hasError) KitBanner(tone: KitTone.bad, text: failureText(deal.error!)),
      ]);
    }
    final seller = (a.recipientName ?? a.recipient?.firstName ?? '').split(' ').first;
    final who = seller.isEmpty ? tr.svcTheSeller : seller;
    final today = svcToday();
    final paidAll = !const [AgreementStatus.awaitingFunding, AgreementStatus.awaitingRecipient].contains(a.status);
    final outcome = plan.cancelOutcome(today: today, paid: paidAll ? plan.price : 0);
    final item = orderKindName(OrderKindRules.fromId(a.orderTerms?['order']) ?? OrderKind.other).toLowerCase();

    Future<void> cancelAnyway() async {
      try {
        final o = await ref.read(cancelOptionsProvider(id).future);
        if (context.mounted) await RequestCancelSheet.show(context, agreementId: id, options: o);
      } catch (e) {
        if (context.mounted) svcSnack(context, failureText(e));
      }
    }

    return FlowPage(
      title: '#${a.shortCode}',
      listenText: tr.svcCancelListen(naira(outcome.backToBuyer), naira(outcome.sellerKeeps)),
      primaryLabel: tr.svcKeepMyOrder,
      primaryKey: const Key('svc-keep-order'),
      onPrimary: () => Navigator.of(context).maybePop(),
      secondaryLabel: tr.svcCancelAnyway,
      onSecondary: guest ? () => svcSnack(context, tr.svcPreviewOnly) : cancelAnyway,
      children: [
        KitPill(tr.svcYouAreBuyer, tone: KitTone.neutral),
        const Gap(10),
        FlowHeading(
          tr.svcCancelQuestion(item),
          sub: outcome.started
              ? tr.svcCancelStartedSub(svcDay(today), who, svcDay(plan.startDay))
              : tr.svcCancelNotStartedSub(svcDay(today), who, svcDay(plan.startDay)),
        ),
        KitCard(
          key: const Key('svc-cancel-outcome'),
          child: Column(children: [
            FlowRow(tr.svcYouPaid, naira(paidAll ? plan.price : 0)),
            FlowRow(tr.svcBackToYou, naira(outcome.backToBuyer), strong: true, valueColor: AppColors.success),
            FlowRow(tr.svcSellerKeeps(who), naira(outcome.sellerKeeps)),
            if (outcome.notOwed > 0) FlowRow(tr.svcNoLongerOwe, naira(outcome.notOwed)),
          ]),
        ),
        const Gap(14),
        FlowLabel(tr.svcInsteadOfCancelling),
        KitOptionTile(
          icon: PhosphorIconsFill.calendarDots,
          title: tr.svcAskMoveDate,
          subtitle: tr.svcAskMoveDateSub(who),
          selected: false,
          onTap: guest ? () => svcSnack(context, tr.svcPreviewOnly) : () => AgreementChatRoute(id: id).push(context),
        ),
        const Gap(8),
        KitOptionTile(
          icon: PhosphorIconsFill.userSwitch,
          title: tr.svcSendSomeoneElse,
          subtitle: tr.svcSendSomeoneElseSub(a.shortCode),
          selected: false,
          onTap: () => Clipboard.setData(ClipboardData(text: a.shortCode)).then((_) {
            if (context.mounted) svcSnack(context, tr.svcCodeCopied(a.shortCode));
          }),
        ),
        const Gap(10),
        KitNote(text: tr.svcCancelHow(who)),
      ],
    );
  }
}

// ---------------- Dep-7 · The customer didn't come ----------------

/// The seller's page for a customer who hasn't collected: what Cleer did to reach them, that the deposit is theirs, and
/// the time the order stays open until. After that the seller closes it; the server closes it too if nobody answered.
class DepNoShowScreen extends HookConsumerWidget {
  const DepNoShowScreen({super.key, required this.id});
  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final guest = ref.watch(guestModeProvider);
    final deal = ref.watch(orderDealProvider(id));
    final state = ref.watch(depositNoShowProvider(id));
    final handed = useState(false);
    final closing = useState(false);
    final d = deal.value;
    final plan = d?.deposit;
    if (d == null || plan == null) {
      return FlowPage(title: tr.svcOrderTitle, children: [
        if (deal.isLoading) const Center(child: Padding(padding: EdgeInsets.all(20), child: CircularProgressIndicator(color: AppColors.brandDeep))),
        if (deal.hasError) KitBanner(tone: KitTone.bad, text: failureText(deal.error!)),
      ]);
    }
    final s = state.value ?? const <String, dynamic>{};
    final name = d.customer.isEmpty ? tr.svcTheCustomer : d.customer;
    final closeAt = s['closeAt'] is num ? DateTime.fromMillisecondsSinceEpoch((s['closeAt'] as num).toInt()) : null;
    // The server's time when it has answered; the rule's hour until then.
    final holdUntil = closeAt != null ? TimeOfDay.fromDateTime(closeAt).format(context) : TimeOfDay(hour: CleerRules.collectionHoldUntilHour, minute: 0).format(context);
    final nudges = [for (final n in (s['nudges'] as List? ?? const [])) '$n'].where((n) => n.isNotEmpty || guest).toList();
    final firstNudge = nudges.isEmpty ? null : DateTime.tryParse(nudges.first)?.toLocal();
    final replied = s['replied'] == true;
    final paidOut = s['depositPaidOut'] == true;
    final canClose = s['canClose'] == true;

    Future<void> sheCame() async {
      if (guest) {
        handed.value = true;
        return;
      }
      await ref.read(markServiceCompletedViewModelProvider(id).notifier).markCompleted();
      ref.invalidate(orderDealProvider(id));
      handed.value = true;
    }

    Future<void> close() async {
      if (guest) return svcSnack(context, tr.svcPreviewOnly);
      if (!canClose) return svcSnack(context, tr.svcCloseAfter(holdUntil));
      closing.value = true;
      try {
        await runGrowth(ref.read(growthRepositoryProvider), 'closeNoShow', {'agreementId': id});
        ref.invalidate(orderDealProvider(id));
        ref.invalidate(depositNoShowProvider(id));
        if (context.mounted) svcSnack(context, tr.svcOrderClosed);
      } catch (e) {
        if (context.mounted) svcSnack(context, failureText(e));
      } finally {
        closing.value = false;
      }
    }

    Widget row(IconData icon, String title, String sub, {Color bg = AppColors.grey100, Color fg = AppColors.grey1000, VoidCallback? onTap}) => KitCard(
          onTap: onTap,
          child: Row(children: [
            KitIconBox(icon, size: 36, bg: bg, fg: fg),
            const Gap(12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: context.typo.bodyMedium.copyWith(fontWeight: FontWeight.w600, color: AppColors.grey1000)),
                Text(sub, style: context.typo.bodySmall.copyWith(color: AppColors.grey700)),
              ]),
            ),
          ]),
        );

    final lateAt = s['lateAt'] is num ? DateTime.fromMillisecondsSinceEpoch((s['lateAt'] as num).toInt()) : null;
    final lateFrom = lateAt == null ? holdUntil : TimeOfDay.fromDateTime(lateAt).format(context);
    return FlowPage(
      title: tr.svcDidntComeTitle(name),
      listenText: tr.svcNoShowListen(name, holdUntil),
      primaryLabel: handed.value ? null : tr.svcSheCame,
      primaryKey: const Key('svc-she-came'),
      onPrimary: sheCame,
      secondaryLabel: tr.svcCloseOrder,
      onSecondary: closing.value ? null : close,
      children: [
        FlowHeading(tr.svcNotCollected(name), sub: tr.svcNotCollectedSub(_hours(CleerRules.collectionLateAfter))),
        if (handed.value) ...[
          KitBanner(key: const Key('svc-handed'), tone: KitTone.good, icon: PhosphorIconsFill.checkCircle, text: tr.svcHandedSent(name)),
          const Gap(10),
        ],
        // What Cleer did to reach the customer (the board's "We called and texted her"). An answer is shown first.
        KeyedSubtree(
          key: const Key('svc-no-show-contact'),
          child: replied
              ? row(PhosphorIconsFill.chatCircleDots, tr.svcNoShowReplied(name), tr.svcNoShowRepliedSub, bg: AppColors.successLight, fg: AppColors.success,
                  onTap: guest ? null : () => AgreementChatRoute(id: id).push(context))
              : nudges.isNotEmpty
                  ? row(PhosphorIconsFill.phoneCall, tr.svcNoShowMessaged(name, nudges.length),
                      firstNudge == null ? tr.svcReachOutSub : tr.svcNoShowNoAnswerSince(TimeOfDay.fromDateTime(firstNudge).format(context)),
                      onTap: guest ? null : () => AgreementChatRoute(id: id).push(context))
                  : row(PhosphorIconsFill.phoneCall, tr.svcNoShowWillMessage(name), tr.svcNoShowWillMessageSub(lateFrom, CleerRules.noShowNudges)),
        ),
        const Gap(8),
        row(PhosphorIconsFill.coins, tr.svcDepositIsYours, paidOut ? tr.svcDepositInBank(naira(plan.deposit)) : tr.svcDepositUnderTerms(naira(plan.deposit)),
            bg: AppColors.successLight, fg: AppColors.success),
        const Gap(8),
        row(PhosphorIconsFill.clock, tr.svcHoldUntil(holdUntil), tr.svcHoldUntilSub(name, naira(plan.balance))),
        const Gap(10),
        KitNote(key: const Key('svc-close-note'), text: tr.svcCloseOrderNote(holdUntil, naira(plan.deposit), naira(plan.balance), name)),
        if (state.hasError) ...[
          const Gap(8),
          KitBanner(tone: KitTone.bad, text: failureText(state.error!), action: tr.tryAgain, onAction: () => ref.invalidate(depositNoShowProvider(id))),
        ],
      ],
    );
  }
}
