import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/providers/service/service_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/agreements/agreement_details/view_model/mark_service_completed_view_model.dart';
import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/common/flow_page.dart';
import 'package:cleer/ui/core/format/naira.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/service/service_common.dart';
import 'package:cleer/ui/service/service_deposit_screens.dart';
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

String triggerName(StageTrigger t) => switch (t) {
      StageTrigger.onStart => tr.svcWhenIStart,
      StageTrigger.onApproval => tr.svcWhenApproves,
      StageTrigger.onDate => tr.svcOnADate,
    };

/// When a stage becomes the seller's, in words, for the quote and the job screens.
String triggerLine(StageTrigger t, String customer, DateTime day) => switch (t) {
      StageTrigger.onStart => tr.svcReleasedWhenStart,
      StageTrigger.onApproval => tr.svcReleasedWhenApproves(customer),
      StageTrigger.onDate => tr.svcReleasedFrom(svcDay(day)),
    };

/// The tailor's usual measurements, as labels the seller fills in.
List<String> get tailorMeasurements => [tr.svcBust, tr.svcWaist, tr.svcHip, tr.svcLength];

// ---------------- Stage-Edit ----------------

/// Stage-Edit · name, amount, and when it is released: when I start, when the customer approves, or on a date.
class StageEditSheet extends HookWidget {
  const StageEditSheet({super.key, required this.stage, required this.today});
  final StageDraft stage;
  final DateTime today;

  static Future<StageDraft?> show(BuildContext context, StageDraft stage) => showModalBottomSheet<StageDraft>(
        context: context,
        isScrollControlled: true,
        showDragHandle: true,
        builder: (_) => StageEditSheet(stage: stage, today: svcToday()),
      );

  @override
  Widget build(BuildContext context) {
    final name = useTextEditingController(text: stage.name);
    final amount = useTextEditingController(text: stage.amount > 0 ? stage.amount.toStringAsFixed(0) : '');
    final trigger = useState(stage.trigger);
    final day = useState(stage.day);
    useListenable(name);
    useListenable(amount);
    final value = double.tryParse(amount.text) ?? 0;
    final ok = name.text.trim().isNotEmpty && value > 0 && !day.value.isBefore(today);
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 16 + MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(tr.svcEditStage, style: context.typo.titleLarge.copyWith(fontWeight: FontWeight.w700, color: AppColors.grey1000)),
          const Gap(12),
          TextField(key: const Key('svc-stage-name'), controller: name, decoration: InputDecoration(labelText: tr.svcWhatIsStage)),
          const Gap(8),
          TextField(
            key: const Key('svc-stage-amount'),
            controller: amount,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9]'))],
            decoration: InputDecoration(labelText: tr.svcPriceNaira),
          ),
          const Gap(12),
          FlowLabel(tr.svcWhenReleased),
          for (final t in StageTrigger.values)
            Padding(
              padding: const EdgeInsets.only(bottom: 6),
              child: KitOptionTile(
                key: Key('svc-trigger-${t.id}'),
                icon: switch (t) {
                  StageTrigger.onStart => PhosphorIconsFill.play,
                  StageTrigger.onApproval => PhosphorIconsFill.thumbsUp,
                  StageTrigger.onDate => PhosphorIconsFill.calendar,
                },
                title: triggerName(t),
                selected: trigger.value == t,
                onTap: () => trigger.value = t,
              ),
            ),
          OutlinedButton.icon(
            key: const Key('svc-stage-day'),
            onPressed: () async {
              final d = await showDatePicker(
                context: context,
                firstDate: today.toLocal(),
                lastDate: today.add(const Duration(days: 365)).toLocal(),
                initialDate: day.value.isBefore(today) ? today.toLocal() : day.value.toLocal(),
              );
              if (d != null) day.value = DateTime.utc(d.year, d.month, d.day);
            },
            icon: const PhosphorIcon(PhosphorIconsBold.calendar, size: 16),
            label: Text(tr.svcStageDue(svcDay(day.value))),
          ),
          const Gap(12),
          KitPrimaryButton(
            key: const Key('svc-stage-save'),
            label: tr.svcSaveStage,
            onPressed: ok ? () => Navigator.pop(context, StageDraft(name: name.text.trim(), amount: value, trigger: trigger.value, day: day.value)) : null,
          ),
        ]),
      ),
    );
  }
}

// ---------------- Biz-Quote · a job paid in stages ----------------

/// Biz-Quote, and the set-up for kinds paid in parts: a tailor job with measurements (Svc-7), a party or event in
/// three dated parts (Dep-5), or any job in stages. Sends a request; the customer pays the whole price, held safely,
/// and each stage is released as it is done.
class SvcQuoteScreen extends HookConsumerWidget {
  const SvcQuoteScreen({super.key, this.kind, this.draft});
  final OrderKind? kind;

  /// A job heard in a voice note (Svc-9), filled in for the seller to check.
  final SvcJobDraft? draft;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final guest = ref.watch(guestModeProvider);
    final today = svcToday();
    final event = kind?.isEvent == true;
    final fitting = kind?.isFitting == true;
    final v = draft;
    final heardPrice = v?.price == null ? '' : v!.price!.toStringAsFixed(0);
    final name = useTextEditingController(text: v != null ? (v.name ?? '') : guest ? (event ? 'Mrs Adebayo' : 'Ngozi') : '');
    final phone = useTextEditingController(text: v?.phone ?? '');
    final job = useTextEditingController(text: v != null ? v.job : guest ? (event ? 'Food for 200 guests' : fitting ? 'Off-shoulder mermaid gown' : 'Paint 3-bedroom flat, two coats') : '');
    final materials = useTextEditingController(text: v == null && guest && kind == null ? '140000' : '');
    final labour = useTextEditingController(text: v != null ? (kind == null ? heardPrice : '') : guest && kind == null ? '160000' : '');
    final price = useTextEditingController(text: v != null ? (kind == null ? '' : heardPrice) : guest ? (event ? '850000' : fitting ? '25000' : '') : '');
    final sizes = {for (final m in tailorMeasurements) m: useTextEditingController(text: guest && fitting ? '36' : '')};
    final day = useState<DateTime?>(v != null ? v.day : guest && kind != null ? today.add(Duration(days: event ? 18 : 11)) : null);
    final custom = useState<List<StageDraft>?>(null);
    final busy = useState(false);
    for (final c in [name, job, materials, labour, price]) {
      useListenable(c);
    }

    double num(TextEditingController c) => double.tryParse(c.text.replaceAll(RegExp(r'[^0-9.]'), '')) ?? 0;
    final total = kind == null ? num(materials) + num(labour) : num(price);
    final who = name.text.trim().isEmpty ? tr.svcTheCustomer : name.text.trim().split(' ').first;
    final eventPlan = event && day.value != null && total > 0 ? EventPlan(total: total, eventDay: day.value!, paidDay: today) : null;

    // The usual stages for this kind of work, until the seller edits them.
    List<StageDraft> usual() {
      final d = day.value;
      if (event) {
        final p = eventPlan;
        if (p == null) return const [];
        final names = [tr.svcPartDeposit, tr.svcPartShopping, tr.svcPartBalance];
        return [
          for (final (i, part) in p.parts.indexed)
            StageDraft(name: names[i], amount: part.amount, trigger: part.trigger, day: part.release ?? d!),
        ];
      }
      if (fitting) {
        if (d == null || total <= 0) return const [];
        final split = splitByPercents(total, CleerRules.tailorStagePercents);
        final fit = today.add(Duration(days: d.difference(today).inDays ~/ 2));
        return [
          StageDraft(name: tr.svcTailorStart, amount: split[0], trigger: StageTrigger.onStart, day: today),
          StageDraft(name: tr.svcTailorFitting, amount: split[1], trigger: StageTrigger.onApproval, day: fit),
          StageDraft(name: tr.svcTailorCollect, amount: split[2], trigger: StageTrigger.onApproval, day: d),
        ];
      }
      final end = d ?? today.add(const Duration(days: 14));
      return [
        if (kind == null && num(materials) > 0) StageDraft(name: tr.svcQuoteMaterials, amount: num(materials), trigger: StageTrigger.onStart, day: today),
        if (kind == null ? num(labour) > 0 : total > 0)
          StageDraft(name: tr.svcQuoteWorkDone, amount: kind == null ? num(labour) : total, trigger: StageTrigger.onApproval, day: end),
      ];
    }

    final stages = custom.value ?? usual();
    final problem = event && day.value != null && eventPlan != null && !eventPlan.possible(today: today)
        ? StagedJobProblem.dates
        : stagedJobProblem(total: total, stages: stages, today: today);
    final sum = stages.fold<double>(0, (t, s) => t + s.amount);

    Future<void> pickDay() async {
      final d = await showDatePicker(
        context: context,
        firstDate: today.add(const Duration(days: 1)).toLocal(),
        lastDate: today.add(const Duration(days: 365)).toLocal(),
        initialDate: (day.value ?? today.add(const Duration(days: 14))).toLocal(),
      );
      if (d != null) {
        day.value = DateTime.utc(d.year, d.month, d.day);
        custom.value = null;
      }
    }

    Future<void> edit(int i) async {
      final s = await StageEditSheet.show(context, stages[i]);
      if (s != null) custom.value = [...stages]..[i] = s;
    }

    Future<void> add() async {
      final s = await StageEditSheet.show(context, StageDraft(name: '', amount: total - sum > 0 ? total - sum : 0, trigger: StageTrigger.onApproval, day: day.value ?? today));
      if (s != null) custom.value = [...stages, s];
    }

    Future<void> send() async {
      if (problem != null || job.text.trim().isEmpty) return;
      if (guest) {
        svcSnack(context, tr.svcPreviewSent(who));
        await svcPush<void>(context, StagedJobScreen(id: sampleDealFor(kind)));
        return;
      }
      busy.value = true;
      try {
        final terms = stagedTerms(
          kind: kind,
          stages: stages,
          materials: kind == null ? num(materials) : null,
          labour: kind == null ? num(labour) : null,
          measurements: fitting ? {for (final e in sizes.entries) if (e.value.text.trim().isNotEmpty) e.key: e.value.text.trim()} : null,
          style: fitting ? job.text.trim() : null,
          readyDay: event ? null : day.value,
          eventDay: event ? day.value : null,
        );
        final deal = await createOrderDeal(
          ref,
          description: name.text.trim().isEmpty ? job.text.trim() : tr.svcOrderDescription(job.text.trim(), name.text.trim()),
          total: total,
          phone: phone.text.trim(),
          stages: [for (final s in stages) (name: s.name, amount: s.amount, day: s.day)],
          terms: terms,
        );
        if (!context.mounted) return;
        await Navigator.of(context).pushReplacement(MaterialPageRoute<void>(builder: (_) => StagedJobScreen(id: deal.id!)));
      } on NoPayoutAccount {
        if (context.mounted) svcSnack(context, tr.svcAddBankFirst);
      } catch (e) {
        if (context.mounted) svcSnack(context, failureText(e));
      } finally {
        if (context.mounted) busy.value = false;
      }
    }

    final problemText = switch (problem) {
      StagedJobProblem.total => tr.svcProblemPrice,
      StagedJobProblem.stages => tr.svcProblemStages,
      StagedJobProblem.dates => event ? tr.svcProblemEventDay : tr.svcProblemStageDay,
      StagedJobProblem.sum => tr.svcProblemSum(naira(sum), naira(total)),
      null => null,
    };

    return FlowPage(
      title: kind == null ? tr.svcNewQuote : tr.svcOrderFor(orderKindName(kind!), who),
      listenText: tr.svcQuoteListen(naira(total), stages.length),
      primaryLabel: kind == null ? tr.svcSendQuote : tr.svcSendTo(who),
      primaryKey: const Key('svc-quote-send'),
      onPrimary: busy.value || problem != null || job.text.trim().isEmpty ? null : send,
      children: [
        FlowLabel(tr.svcCustomer),
        TextField(key: const Key('svc-q-name'), controller: name, textCapitalization: TextCapitalization.words, decoration: InputDecoration(labelText: tr.svcCustomerName)),
        const Gap(8),
        TextField(controller: phone, keyboardType: TextInputType.phone, decoration: InputDecoration(labelText: tr.svcCustomerPhone)),
        const Gap(14),
        FlowLabel(fitting ? tr.svcStyleSheWants : tr.svcJob),
        TextField(key: const Key('svc-q-job'), controller: job, decoration: InputDecoration(labelText: fitting ? tr.svcStyleHint : event ? tr.svcEventHint : tr.svcJobHint)),
        if (fitting) ...[
          const Gap(10),
          Row(children: [
            for (final e in sizes.entries) ...[
              Expanded(
                child: TextField(
                  controller: e.value,
                  keyboardType: TextInputType.number,
                  decoration: InputDecoration(labelText: e.key),
                ),
              ),
              if (e.key != sizes.keys.last) const Gap(8),
            ],
          ]),
        ],
        const Gap(14),
        if (kind == null) ...[
          FlowRowField(label: tr.svcMaterials, controller: materials, fieldKey: const Key('svc-q-materials')),
          FlowRowField(label: tr.svcLabour, controller: labour, fieldKey: const Key('svc-q-labour')),
          FlowRow(tr.svcTotal, naira(total), strong: true),
        ] else
          FlowRowField(label: tr.svcTotalPrice, controller: price, fieldKey: const Key('svc-q-price')),
        const Gap(8),
        OutlinedButton.icon(
          key: const Key('svc-q-day'),
          onPressed: pickDay,
          icon: const PhosphorIcon(PhosphorIconsBold.calendar, size: 16),
          label: Text(day.value == null ? (event ? tr.svcEventDay : tr.svcReadyBy) : (event ? tr.svcEventOn(svcDay(day.value!)) : tr.svcReadyOnDay(svcDay(day.value!)))),
        ),
        const Gap(16),
        FlowLabel(tr.svcPaidInStages(naira(total))),
        for (final (i, s) in stages.indexed)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: KitCard(
              key: Key('svc-stage-$i'),
              onTap: () => edit(i),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(s.name, style: context.typo.bodyLarge.copyWith(fontWeight: FontWeight.w600, color: AppColors.grey1000)),
                    Text(triggerLine(s.trigger, who, s.day), style: context.typo.bodySmall.copyWith(color: AppColors.grey700)),
                  ]),
                ),
                Text(naira(s.amount), style: context.typo.bodyLarge.copyWith(fontWeight: FontWeight.w700, color: AppColors.grey1000)),
                const Gap(6),
                const PhosphorIcon(PhosphorIconsBold.pencilSimple, size: 14, color: AppColors.grey600),
              ]),
            ),
          ),
        Align(
          alignment: Alignment.centerLeft,
          child: TextButton.icon(key: const Key('svc-add-stage'), onPressed: add, icon: const PhosphorIcon(PhosphorIconsBold.plus, size: 16), label: Text(tr.svcAddStage)),
        ),
        if (eventPlan != null) ...[
          const Gap(8),
          _EventCancelTerms(plan: eventPlan, customer: who),
        ],
        const Gap(8),
        if (problemText != null && total > 0)
          KitBanner(key: const Key('svc-q-problem'), tone: KitTone.warn, text: problemText)
        else
          KitNote(icon: PhosphorIconsFill.shieldCheck, text: tr.svcQuoteNote(naira(total))),
      ],
    );
  }
}

/// A label with an amount field on the right, for a quote's lines.
class FlowRowField extends StatelessWidget {
  const FlowRowField({super.key, required this.label, required this.controller, this.fieldKey});
  final String label;
  final TextEditingController controller;
  final Key? fieldKey;

  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 4),
        child: Row(children: [
          Expanded(child: Text(label, style: context.typo.bodyMedium.copyWith(color: AppColors.grey800, fontWeight: FontWeight.w500))),
          SizedBox(
            width: 140,
            child: TextField(
              key: fieldKey,
              controller: controller,
              textAlign: TextAlign.end,
              keyboardType: TextInputType.number,
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9]'))],
              decoration: const InputDecoration(isDense: true),
            ),
          ),
        ]),
      );
}

class _EventCancelTerms extends StatelessWidget {
  const _EventCancelTerms({required this.plan, required this.customer});
  final EventPlan plan;
  final String customer;

  @override
  Widget build(BuildContext context) {
    final tiers = plan.cancelTiers;
    return KitCard(
      key: const Key('svc-event-terms'),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(tr.svcIfCustomerCancels, style: context.typo.bodyMedium.copyWith(fontWeight: FontWeight.w700, color: AppColors.grey1000)),
        const Gap(8),
        FlowRow(tr.svcBefore(svcDay(tiers[0].until!)), tr.svcAllBackExcept(naira(tiers[0].sellerKeeps))),
        FlowRow(tr.svcBetween(svcDay(tiers[1].from!), svcDay(tiers[1].until!.subtract(const Duration(days: 1)))), tr.svcYouKeep(naira(tiers[1].sellerKeeps))),
        FlowRow(tr.svcFrom(svcDay(tiers[2].from!)), tr.svcYouKeep(naira(tiers[2].sellerKeeps))),
        const Gap(6),
        Text(tr.svcSameTermsSeen(customer), style: context.typo.bodySmall.copyWith(color: AppColors.grey700, height: 1.4)),
      ]),
    );
  }
}

// ---------------- Svc-7 / Dep-5 · The job in stages ----------------

/// The seller's view of a job in stages: the tailor's measurements and style, an event's three dated parts and
/// cancel terms, or a quoted job. Each stage shows when it becomes the seller's.
class StagedJobScreen extends HookConsumerWidget {
  const StagedJobScreen({super.key, required this.id});
  final String id;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final guest = ref.watch(guestModeProvider);
    final deal = ref.watch(orderDealProvider(id));
    final asked = useState(false);
    final marking = guest ? null : ref.watch(markServiceCompletedViewModelProvider(id));
    final d = deal.value;
    if (d == null) {
      return FlowPage(title: tr.svcOrderTitle, children: [
        if (deal.isLoading) const Center(child: Padding(padding: EdgeInsets.all(20), child: CircularProgressIndicator(color: AppColors.brandDeep))),
        if (deal.hasError) KitBanner(tone: KitTone.bad, text: failureText(deal.error!), action: tr.tryAgain, onAction: () => ref.invalidate(orderDealProvider(id))),
      ]);
    }
    final a = d.agreement;
    final name = d.customer.isEmpty ? tr.svcTheCustomer : d.customer;
    final paid = !const [AgreementStatus.awaitingFunding, AgreementStatus.awaitingRecipient, AgreementStatus.cancelled, AgreementStatus.rejected].contains(a.status);
    final triggers = d.triggers;
    final eventDay = d.eventDay;
    final event = d.kind?.isEvent == true && eventDay != null;
    // The event's plan was made on the day the request was set up; its deposit stage is released a set number of
    // days after that, so the set-up day is read back from the first stage.
    final plan = event && d.milestones.isNotEmpty
        ? EventPlan(
            total: a.amount,
            eventDay: eventDay,
            paidDay: lagosDay(d.milestones.first.expectedReleaseDate).subtract(const Duration(days: CleerRules.eventDepositHoldDays)),
          )
        : null;
    final active = d.milestones.where((m) => m.status == MilestoneStatus.inProgress || m.status == MilestoneStatus.pending).firstOrNull;
    final waiting = d.milestones.where((m) => m.status == MilestoneStatus.readyForRelease).firstOrNull;
    final today = svcToday();
    final activeIndex = active == null ? -1 : d.milestones.indexOf(active);
    final activeTrigger = activeIndex < 0 ? null : triggers[activeIndex];
    final activeDay = active == null ? null : lagosDay(active.expectedReleaseDate);
    final tooEarly = activeTrigger == StageTrigger.onDate && activeDay != null && today.isBefore(activeDay);

    Future<void> markDone() async {
      if (guest) {
        asked.value = true;
        return;
      }
      await ref.read(markServiceCompletedViewModelProvider(id).notifier).markCompleted();
      ref.invalidate(orderDealProvider(id));
      asked.value = true;
    }

    final (String? primary, VoidCallback? onPrimary) = !paid
        ? (tr.svcSharePayLink, () => SharePlus.instance.share(ShareParams(text: tr.svcJobPayLinkText(name, '${AppConfig.publicBaseUrl}/a/${a.shortCode}'))))
        : active != null && waiting == null && !asked.value && !tooEarly
            ? (tr.svcStageDoneAsk(active.name, name), markDone)
            : (null, null);

    return FlowPage(
      title: event ? tr.svcEventTitle(a.shortCode) : a.description,
      listenText: tr.svcJobListen(name, naira(a.amount), d.milestones.length),
      primaryLabel: primary,
      primaryKey: const Key('svc-job-primary'),
      onPrimary: marking?.isLoading == true ? null : onPrimary,
      secondaryLabel: guest || a.chatAccepted ? (event ? tr.svcRemindAboutNext(name) : tr.svcMessage(name)) : null,
      onSecondary: guest ? () => svcSnack(context, tr.svcPreviewOnly) : () => AgreementChatRoute(id: id).push(context),
      children: [
        Row(children: [
          KitPill('#${a.shortCode}', tone: KitTone.neutral),
          const Gap(6),
          KitPill(tr.svcYouAreSeller, tone: KitTone.info),
        ]),
        const Gap(10),
        if (event) FlowHeading(a.description, sub: tr.svcEventSub(name, svcDay(eventDay), naira(a.amount))),
        if (d.style != null) ...[
          FlowLabel(tr.svcStyleSheWants),
          Text(d.style!, style: context.typo.bodyLarge.copyWith(fontWeight: FontWeight.w600, color: AppColors.grey1000)),
          const Gap(10),
        ],
        if (d.measurements.isNotEmpty) ...[
          KitStats(items: [for (final e in d.measurements.entries) (e.value, e.key)]),
          const Gap(12),
        ],
        if (d.materials != null && d.labour != null)
          KitCard(
            child: Column(children: [
              FlowRow(tr.svcMaterials, naira(d.materials!)),
              FlowRow(tr.svcLabour, naira(d.labour!)),
              FlowRow(tr.svcTotal, naira(a.amount), strong: true),
            ]),
          ),
        const Gap(10),
        FlowLabel(tr.svcMoneyStepByStep(naira(a.amount))),
        KitCard(
          key: const Key('svc-job-stages'),
          child: Column(children: [
            for (final (i, m) in d.milestones.indexed)
              SvcStageRow(
                lead: '${i + 1}',
                done: m.status == MilestoneStatus.released || m.status == MilestoneStatus.processingRelease,
                title: m.name,
                sub: _stageSub(m, triggers[i], name, paid),
                amount: m.amount,
                pill: _stagePill(m, paid),
                pillTone: m.status == MilestoneStatus.released ? KitTone.good : m.status == MilestoneStatus.readyForRelease ? KitTone.warn : KitTone.info,
              ),
          ]),
        ),
        // Svc-7: the ready date, and what Cleer does about it (shared/job-reminders.ts sends both messages).
        if (d.readyDay != null) ...[
          const Gap(10),
          KitCard(
            key: const Key('svc-ready-by'),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const KitIconBox(PhosphorIconsFill.calendarCheck, size: 36),
              const Gap(12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(tr.svcReadyByTitle(svcDay(d.readyDay!)), style: context.typo.bodyMedium.copyWith(fontWeight: FontWeight.w600, color: AppColors.grey1000)),
                  Text(tr.svcReadyByRemind(CleerRules.jobReminderDaysBefore, name), style: context.typo.bodySmall.copyWith(color: AppColors.grey700)),
                ]),
              ),
            ]),
          ),
        ],
        if (asked.value || waiting != null) ...[
          const Gap(10),
          KitBanner(key: const Key('svc-job-asked'), tone: KitTone.good, icon: PhosphorIconsFill.checkCircle, text: tr.svcStageAsked(name, _hours(CleerRules.milestoneSilence))),
        ],
        if (tooEarly && paid) ...[
          const Gap(10),
          KitNote(text: tr.svcStageFrom(svcDay(activeDay))),
        ],
        if (marking?.hasError == true) ...[
          const Gap(8),
          KitBanner(tone: KitTone.bad, text: failureText(marking!.error!)),
        ],
        if (plan != null) ...[
          const Gap(12),
          _EventCancelTerms(plan: plan, customer: name),
        ],
        const Gap(10),
        KitNote(icon: PhosphorIconsFill.shieldCheck, text: tr.svcDisputeFreezes),
      ],
    );
  }

  static int _hours(Duration d) => d.inHours;

  static String _stageSub(Milestone m, StageTrigger t, String customer, bool paid) {
    final day = lagosDay(m.expectedReleaseDate);
    return switch (m.status) {
      MilestoneStatus.released || MilestoneStatus.processingRelease => tr.svcStagePaidToYou,
      MilestoneStatus.readyForRelease => tr.svcStageWaitingFor(customer),
      MilestoneStatus.disputed => tr.svcStageDisputed,
      _ => paid ? '${tr.svcHeldDot} ${triggerLine(t, customer, day)}' : triggerLine(t, customer, day),
    };
  }

  static String? _stagePill(Milestone m, bool paid) => switch (m.status) {
        MilestoneStatus.released || MilestoneStatus.processingRelease => tr.svcYours,
        MilestoneStatus.readyForRelease => tr.svcAsked,
        MilestoneStatus.disputed => tr.svcStageDisputedPill,
        _ => paid ? tr.svcHeld : null,
      };
}
