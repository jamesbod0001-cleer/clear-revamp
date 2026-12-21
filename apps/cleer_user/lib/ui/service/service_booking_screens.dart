import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/providers/guest/sample_svc.dart';
import 'package:cleer/domain/providers/service/service_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/agreements/agreement_details/view_model/mark_service_completed_view_model.dart';
import 'package:cleer/ui/business/tools/open_store_first.dart';
import 'package:cleer/ui/business/tools/real_tools.dart' show realRuleProvider;
import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/common/flow_page.dart';
import 'package:cleer/ui/core/format/naira.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/service/service_common.dart';
import 'package:cleer/ui/service/service_deposit_screens.dart';
import 'package:cleer/ui/service/service_help_screens.dart';
import 'package:cleer/ui/service/service_staged_screens.dart';
import 'package:cleer/ui/service/service_setup_screens.dart';
import 'package:cleer_api/cleer_api.dart' show growthRepositoryProvider, storefrontRepositoryProvider;
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:cleer/ui/core/widgets/share_text.dart';

// ---------------- Shared pieces ----------------

(String, KitTone) deskStateLabel(DeskRow r) => switch (r.state) {
      DeskState.waiting => (tr.svcStateWaiting, KitTone.warn),
      DeskState.confirmed => (tr.svcStateConfirmed, KitTone.good),
      DeskState.reminded => (tr.svcStateReminded, KitTone.info),
      DeskState.finished => (tr.svcStateFinished, KitTone.info),
      DeskState.done => (tr.svcStateDone, KitTone.neutral),
    };

String deskName(DeskRow r) => (r.customer ?? '').isEmpty ? '#${r.code}' : r.customer!;

void openDeskRow(BuildContext context, WidgetRef ref, DeskRow r) {
  final guest = ref.read(guestModeProvider);
  if (!r.isBooking) {
    openOrderDeal(context, r.id, staged: r.terms == 'STAGED');
    return;
  }
  if (r.paid) {
    svcPush<void>(context, SvcCollectScreen(row: r));
  } else if (guest) {
    svcSnack(context, tr.svcAskToPayFirst(deskName(r)));
  } else {
    AgreementChatRoute(id: r.id).push(context);
  }
}

class _DeskRowTile extends ConsumerWidget {
  const _DeskRowTile({required this.row});
  final DeskRow row;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final r = row;
    final (label, tone) = r.isBooking
        ? (r.state == DeskState.waiting ? (tr.svcNotPaid, KitTone.warn) : r.state.index >= DeskState.finished.index ? deskStateLabel(r) : (tr.svcPaid, KitTone.good))
        : deskStateLabel(r);
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: KitCard(
        key: Key('svc-desk-${r.id}'),
        onTap: () => openDeskRow(context, ref, r),
        child: Row(children: [
          SizedBox(
            width: 64,
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(svcTime(r.at), style: context.typo.titleSmall.copyWith(fontWeight: FontWeight.w700, color: AppColors.grey1000)),
              Text(tr.svcTodayTag, style: context.typo.labelSmall.copyWith(color: AppColors.grey600)),
            ]),
          ),
          const Gap(10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(deskName(r), style: context.typo.bodyLarge.copyWith(fontWeight: FontWeight.w600, color: AppColors.grey1000)),
              Text('${r.item} · ${naira(r.amount)}', maxLines: 1, overflow: TextOverflow.ellipsis, style: context.typo.bodySmall.copyWith(color: AppColors.grey700)),
            ]),
          ),
          const Gap(8),
          KitPill(label, tone: tone, icon: r.paid ? PhosphorIconsBold.check : null),
        ]),
      ),
    );
  }
}

// ---------------- Svc-5 · Today ----------------

/// Svc-5 · Today's customers: who is coming, who has paid, and the money waiting today.
class SvcTodayScreen extends ConsumerWidget {
  const SvcTodayScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final desk = ref.watch(serviceDeskProvider(DeskWindow.today));
    final rows = [for (final r in desk.value ?? const <DeskRow>[]) if (r.state != DeskState.done) r];
    final waiting = rows.fold<double>(0, (t, r) => t + r.amount);
    final next = rows.where((r) => r.isBooking && r.paid && r.state != DeskState.finished).firstOrNull;
    return FlowPage(
      title: tr.svcTodayTitle,
      listenText: tr.svcTodayListen(naira(waiting), rows.length),
      primaryLabel: next == null ? null : tr.svcIsHereStart(deskName(next)),
      primaryKey: const Key('svc-today-start'),
      onPrimary: next == null ? null : () => svcPush<void>(context, SvcCollectScreen(row: next)),
      secondaryLabel: tr.svcWalkedIn,
      onSecondary: () => svcPush<void>(context, const SvcPosterScreen()),
      children: [
        KitCard(
          color: AppColors.brandTint,
          child: Row(children: [
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(tr.svcMoneyWaitingToday, style: context.typo.bodySmall.copyWith(color: AppColors.grey800)),
                const Gap(4),
                Text(naira(waiting), key: const Key('svc-today-waiting'), style: context.typo.headlineSmall.copyWith(fontWeight: FontWeight.w800, color: AppColors.grey1000)),
              ]),
            ),
            Column(children: [
              Text('${rows.length}', style: context.typo.headlineSmall.copyWith(fontWeight: FontWeight.w800, color: AppColors.brandDeep)),
              Text(tr.svcCustomers(rows.length), style: context.typo.labelSmall.copyWith(color: AppColors.grey700)),
            ]),
          ]),
        ),
        const Gap(10),
        KitChips(children: [
          KitChip(key: const Key('svc-open-bookings'), label: tr.svcBookingsTitle, icon: PhosphorIconsBold.calendarCheck, selected: false, onTap: () => svcPush<void>(context, const SvcBookingsScreen())),
          KitChip(key: const Key('svc-open-money'), label: tr.svcMoneyTitle, icon: PhosphorIconsBold.wallet, selected: false, onTap: () => svcPush<void>(context, const SvcMoneyScreen())),
        ]),
        const Gap(10),
        if (desk.isLoading && rows.isEmpty) const Center(child: Padding(padding: EdgeInsets.all(20), child: CircularProgressIndicator(color: AppColors.brandDeep))),
        if (desk.hasError) KitBanner(tone: KitTone.bad, text: failureText(desk.error!), action: tr.tryAgain, onAction: () => ref.invalidate(serviceDeskProvider(DeskWindow.today))),
        if (!desk.isLoading && !desk.hasError && rows.isEmpty) KitNote(text: tr.svcNoCustomersToday),
        for (final r in rows) _DeskRowTile(row: r),
        if (rows.isNotEmpty) KitNote(icon: PhosphorIconsFill.checkCircle, text: tr.svcTickNote),
        const Gap(10),
        FlowLabel(tr.svcMadeToOrder),
        KitOptionTile(
          key: const Key('svc-today-deposit'),
          icon: PhosphorIconsFill.handCoins,
          title: tr.svcTakeDeposit,
          subtitle: tr.svcTakeDepositSub,
          selected: false,
          onTap: () => svcPush<void>(context, const DepKindScreen()),
        ),
        const Gap(8),
        KitOptionTile(
          key: const Key('svc-today-staged'),
          icon: PhosphorIconsFill.stack,
          title: tr.svcJobInStages,
          subtitle: tr.svcJobInStagesSub,
          selected: false,
          onTap: () => svcPush<void>(context, const SvcQuoteScreen(kind: OrderKind.asoEbi)),
        ),
        const Gap(8),
        KitOptionTile(
          key: const Key('svc-today-event'),
          icon: PhosphorIconsFill.confetti,
          title: tr.svcPartyEvent,
          subtitle: tr.svcPartyEventSub,
          selected: false,
          onTap: () => svcPush<void>(context, const SvcQuoteScreen(kind: OrderKind.owambeFood)),
        ),
        const Gap(8),
        KitOptionTile(
          key: const Key('svc-today-quote'),
          icon: PhosphorIconsFill.filePlus,
          title: tr.svcQuoteJob,
          subtitle: tr.svcQuoteJobSub,
          selected: false,
          onTap: () => svcPush<void>(context, const SvcQuoteScreen()),
        ),
        const Gap(10),
        Wrap(spacing: 4, children: [
          TextButton.icon(
            key: const Key('svc-today-help'),
            onPressed: () => svcPush<void>(context, const SvcHelpScreen()),
            icon: const PhosphorIcon(PhosphorIconsBold.headset, size: 16),
            label: Text(tr.svcGetHelp),
          ),
          TextButton.icon(
            key: const Key('svc-today-voice'),
            onPressed: () => svcPush<void>(context, const SvcVoiceNoteScreen()),
            icon: const PhosphorIcon(PhosphorIconsBold.microphone, size: 16),
            label: Text(tr.svcOrVoiceNote),
          ),
        ]),
      ],
    );
  }
}

// ---------------- Svc-6 · Finished, get paid ----------------

/// Svc-6 · The work is done. The customer shows the seller their 4-digit service code when they are happy; the seller
/// types it and the customer's short check starts (shared/service-code.ts). With no code, the seller can still mark it
/// finished: the customer is asked to confirm, and with no problem reported the money is released when their check ends.
class SvcCollectScreen extends HookConsumerWidget {
  const SvcCollectScreen({super.key, required this.row});
  final DeskRow row;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final guest = ref.watch(guestModeProvider);
    final sentInPreview = useState(false);
    final state = guest ? null : ref.watch(markServiceCompletedViewModelProvider(row.id));
    final asked = useState(false);
    final code = useTextEditingController();
    useListenable(code);
    final checking = useState(false);
    final codeDone = useState(false);
    final codeError = useState<String?>(null);
    final name = deskName(row);
    final finished = row.state == DeskState.finished || sentInPreview.value || (asked.value && state != null && !state.isLoading && !state.hasError);
    final paidOut = row.state == DeskState.done;

    Future<void> finish() async {
      if (guest) {
        sentInPreview.value = true;
        return;
      }
      asked.value = true;
      await ref.read(markServiceCompletedViewModelProvider(row.id).notifier).markCompleted();
      ref.invalidate(serviceDeskProvider);
    }

    Future<void> enterCode() async {
      final typed = code.text.trim();
      if (!RegExp(r'^\d{4}$').hasMatch(typed)) {
        codeError.value = tr.svcCodeEnterAll;
        return;
      }
      codeError.value = null;
      if (guest) {
        if (typed == SvcSamples.serviceCode) {
          codeDone.value = true;
        } else {
          codeError.value = tr.svcCodeWrong(name);
        }
        return;
      }
      checking.value = true;
      try {
        await runGrowth(ref.read(growthRepositoryProvider), 'enterServiceCode', {'agreementId': row.id, 'code': typed});
        codeDone.value = true;
        ref.invalidate(serviceDeskProvider);
      } catch (e) {
        if (context.mounted) codeError.value = failureText(e);
      } finally {
        if (context.mounted) checking.value = false;
      }
    }

    final open = !finished && !paidOut && !codeDone.value;
    return FlowPage(
      title: tr.svcFinishedTitle,
      listenText: tr.svcFinishedListen(name, naira(row.amount)),
      primaryLabel: open ? tr.svcGetMyMoney(naira(row.amount)) : null,
      primaryKey: const Key('svc-collect'),
      onPrimary: checking.value || state?.isLoading == true ? null : enterCode,
      secondaryLabel: open ? tr.svcNoCode : null,
      onSecondary: checking.value || state?.isLoading == true ? null : finish,
      children: [
        FlowHeading(tr.svcFinishedWith(name), sub: '${row.item} · ${naira(row.amount)}'),
        if (paidOut)
          KitBanner(tone: KitTone.good, icon: PhosphorIconsFill.checkCircle, text: tr.svcAlreadyPaid)
        else if (codeDone.value)
          KitBanner(key: const Key('svc-code-accepted'), tone: KitTone.good, icon: PhosphorIconsFill.checkCircle, text: tr.svcCodeAccepted(name))
        else if (finished)
          KitBanner(key: const Key('svc-collect-sent'), tone: KitTone.good, icon: PhosphorIconsFill.checkCircle, text: tr.svcFinishedSent(name))
        else ...[
          KitNote(icon: PhosphorIconsFill.handTap, text: tr.svcCodeHow(name)),
          const Gap(10),
          TextField(
            key: const Key('svc-code-field'),
            controller: code,
            keyboardType: TextInputType.number,
            textAlign: TextAlign.center,
            maxLength: 4,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly],
            style: context.typo.headlineSmall.copyWith(fontWeight: FontWeight.w800, letterSpacing: 12, color: AppColors.grey1000),
            decoration: InputDecoration(labelText: tr.svcCodeLabel, counterText: '', errorText: codeError.value),
            onSubmitted: (_) => enterCode(),
          ),
          const Gap(10),
          KitRule(tr.svcFinishedAuto(name)),
        ],
        if (state?.hasError == true) ...[
          const Gap(10),
          KitBanner(tone: KitTone.bad, text: failureText(state!.error!)),
        ],
        if (row.isBooking && !paidOut && row.noShowMinutes != null) ...[
          const Gap(14),
          FlowLabel(tr.svcDidntCome(name)),
          KitNote(text: tr.svcNoShowHow(CleerRules.bookingNoShowPercent, row.noShowMinutes!)),
          if (!guest)
            Align(
              alignment: Alignment.centerLeft,
              child: TextButton(onPressed: () => AgreementDetailsRoute(id: row.id).push(context), child: Text(tr.svcOpenBooking)),
            ),
        ],
      ],
    );
  }
}

// ---------------- Biz-Bookings ----------------

/// Biz-Bookings · Today, this week, or everything coming up, with reminders and the no-show rule.
class SvcBookingsScreen extends HookConsumerWidget {
  const SvcBookingsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final guest = ref.watch(guestModeProvider);
    final window = useState(DeskWindow.today);
    final desk = ref.watch(serviceDeskProvider(window.value));
    final rows = [for (final r in desk.value ?? const <DeskRow>[]) if (r.isBooking) r];
    final reminders = guest ? const AsyncValue.data(true) : ref.watch(realRuleProvider('bookingReminderSettings'));
    final previewReminders = useState(true);
    final savingReminders = useState(false);
    final shop = ref.watch(svcShopProvider).value;

    Future<void> setReminders(bool on) async {
      if (guest) {
        previewReminders.value = on;
        return;
      }
      savingReminders.value = true;
      try {
        await runGrowth(ref.read(growthRepositoryProvider), 'setBookingReminders', {'enabled': on});
        ref.invalidate(realRuleProvider('bookingReminderSettings'));
      } catch (e) {
        if (context.mounted) svcSnack(context, failureText(e));
      } finally {
        if (context.mounted) savingReminders.value = false;
      }
    }

    Future<void> shareLink() async {
      final s = shop;
      if (s == null) {
        await withStorefront(context, () {});
        return;
      }
      await shareText(context, tr.svcBookingLinkText(s.name, s.url));
    }

    return FlowPage(
      title: tr.svcBookingsTitle,
      listenText: tr.svcBookingsListen(rows.length),
      primaryLabel: tr.svcShareBookingLink,
      primaryKey: const Key('svc-share-booking'),
      onPrimary: shareLink,
      children: [
        KitSegments<DeskWindow>(
          items: [
            (DeskWindow.today, tr.svcWindowToday, null),
            (DeskWindow.week, tr.svcWindowWeek, null),
            (DeskWindow.upcoming, tr.svcWindowAll, null),
          ],
          value: window.value,
          onChanged: (v) => window.value = v,
        ),
        const Gap(12),
        if (desk.isLoading && rows.isEmpty) const Center(child: Padding(padding: EdgeInsets.all(20), child: CircularProgressIndicator(color: AppColors.brandDeep))),
        if (desk.hasError) KitBanner(tone: KitTone.bad, text: failureText(desk.error!), action: tr.tryAgain, onAction: () => ref.invalidate(serviceDeskProvider(window.value))),
        if (!desk.isLoading && !desk.hasError && rows.isEmpty) KitNote(text: tr.svcNoBookings),
        for (final r in rows)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: KitCard(
              key: Key('svc-booking-${r.id}'),
              onTap: () => openDeskRow(context, ref, r),
              child: Row(children: [
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(
                      window.value == DeskWindow.today ? '${svcTime(r.at)} · ${r.item}' : '${svcDay(lagosDay(r.at))}, ${svcTime(r.at)} · ${r.item}',
                      style: context.typo.bodyLarge.copyWith(fontWeight: FontWeight.w600, color: AppColors.grey1000),
                    ),
                    const Gap(2),
                    Text(r.paid ? tr.svcBookingHeld(deskName(r), naira(r.amount)) : tr.svcBookingNotPaid(deskName(r)),
                        style: context.typo.bodySmall.copyWith(color: AppColors.grey700)),
                  ]),
                ),
                KitPill(deskStateLabel(r).$1, tone: deskStateLabel(r).$2),
              ]),
            ),
          ),
        const Gap(10),
        KitSwitchRow(
          title: tr.svcRemindDayBefore,
          subtitle: tr.svcRemindDayBeforeSub,
          value: guest ? previewReminders.value : reminders.value == true,
          onChanged: savingReminders.value || reminders.isLoading ? null : setReminders,
        ),
        const Gap(8),
        const SvcNoShowSetting(),
        const Gap(8),
        KitNote(icon: PhosphorIconsFill.scales, text: tr.svcNoShowDecided),
      ],
    );
  }
}

/// Biz-Bookings · the shop's no-show rule: keep the rules' share of the price when a booked customer doesn't come, from
/// the rules' wait after the start time. Saved on the shop (storefront-action update); each booking keeps the terms its
/// customer agreed to. In preview it changes only on screen.
class SvcNoShowSetting extends HookConsumerWidget {
  const SvcNoShowSetting({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final guest = ref.watch(guestModeProvider);
    final store = guest ? null : ref.watch(myStorefrontProvider).value;
    final previewOn = useState(true);
    final saving = useState(false);
    final on = guest ? previewOn.value : !(store?.bookingNoShowOff ?? false);

    Future<void> save(bool keep) async {
      if (guest) {
        previewOn.value = keep;
        return;
      }
      if (store == null) {
        await withStorefront(context, () {});
        return;
      }
      saving.value = true;
      try {
        (await ref.read(storefrontRepositoryProvider).action('update', {'bookingNoShowOff': !keep})).getOrThrow();
        ref.invalidate(myStorefrontProvider);
        if (context.mounted) svcSnack(context, tr.svcNoShowSaved);
      } catch (e) {
        if (context.mounted) svcSnack(context, failureText(e));
      } finally {
        if (context.mounted) saving.value = false;
      }
    }

    return KitCard(
      key: const Key('svc-no-show-setting'),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const KitIconBox(PhosphorIconsFill.calendarX, size: 36),
        const Gap(12),
        Expanded(
          child: KitSwitchRow(
            key: const Key('svc-no-show-switch'),
            title: tr.svcNoShowKeep(CleerRules.bookingNoShowPercent),
            subtitle: on ? tr.svcNoShowKeepSub(CleerRules.bookingNoShowWait.inMinutes) : tr.svcNoShowOffSub,
            value: on,
            onChanged: saving.value ? null : save,
          ),
        ),
      ]),
    );
  }
}

// ---------------- Svc-8 · My money ----------------

/// Svc-8 · What the seller made today and this week, what went to the bank, and what is still held.
class SvcMoneyScreen extends ConsumerWidget {
  const SvcMoneyScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final money = ref.watch(serviceMoneyProvider);
    final m = money.value;
    final days = [tr.svcMon, tr.svcTue, tr.svcWed, tr.svcThu, tr.svcFri, tr.svcSat, tr.svcSun];
    final top = m == null || m.days.isEmpty ? 0.0 : m.days.reduce((a, b) => a > b ? a : b);
    final last = m?.lastPayout;
    return FlowPage(
      title: tr.svcMoneyTitle,
      listenText: m == null ? null : tr.svcMoneyListen(naira(m.madeToday), naira(m.madeWeek)),
      children: [
        if (money.isLoading && m == null) const Center(child: Padding(padding: EdgeInsets.all(20), child: CircularProgressIndicator(color: AppColors.brandDeep))),
        if (money.hasError) KitBanner(tone: KitTone.bad, text: failureText(money.error!), action: tr.tryAgain, onAction: () => ref.invalidate(serviceMoneyProvider)),
        if (m != null) ...[
          Text(tr.svcMadeToday, style: context.typo.bodyMedium.copyWith(color: AppColors.grey700)),
          Text(naira(m.madeToday), key: const Key('svc-made-today'), style: context.typo.headlineLarge.copyWith(fontWeight: FontWeight.w800, color: AppColors.grey1000)),
          Text(tr.svcThisWeekLine(naira(m.madeWeek), m.customersWeek), style: context.typo.bodyMedium.copyWith(color: AppColors.grey800)),
          const Gap(16),
          KitCard(
            child: Row(children: [
              const KitIconBox(PhosphorIconsFill.bank, size: 36, bg: AppColors.successLight, fg: AppColors.success),
              const Gap(12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(tr.svcSentToBank, style: context.typo.bodyMedium.copyWith(fontWeight: FontWeight.w600, color: AppColors.grey1000)),
                  Text(
                    last == null
                        ? tr.svcNothingSentYet
                        : tr.svcSentTo('${last.bankName ?? ''}${last.last4 == null ? '' : ' •••• ${last.last4}'}'.trim(), svcDay(lagosDay(last.at)), svcTime(last.at)),
                    style: context.typo.bodySmall.copyWith(color: AppColors.grey700),
                  ),
                ]),
              ),
              if (last != null) Text(naira(last.amount), style: context.typo.bodyLarge.copyWith(fontWeight: FontWeight.w700, color: AppColors.grey1000)),
            ]),
          ),
          const Gap(8),
          KitCard(
            child: Row(children: [
              const KitIconBox(PhosphorIconsFill.lockKey, size: 36),
              const Gap(12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(tr.svcStillHeld, style: context.typo.bodyMedium.copyWith(fontWeight: FontWeight.w600, color: AppColors.grey1000)),
                  Text(tr.svcStillHeldSub(m.heldCount), style: context.typo.bodySmall.copyWith(color: AppColors.grey700)),
                ]),
              ),
              Text(naira(m.held), style: context.typo.bodyLarge.copyWith(fontWeight: FontWeight.w700, color: AppColors.grey1000)),
            ]),
          ),
          const Gap(16),
          FlowLabel(tr.svcThisWeek),
          SizedBox(
            height: 130,
            child: Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
              for (var i = 0; i < days.length; i++)
                Expanded(
                  child: Padding(
                    padding: const EdgeInsets.symmetric(horizontal: 4),
                    child: Column(mainAxisAlignment: MainAxisAlignment.end, children: [
                      Container(
                        height: 4 + (top <= 0 || i >= m.days.length ? 0 : 96 * m.days[i] / top),
                        decoration: BoxDecoration(
                          color: i < m.days.length && m.days[i] > 0 ? AppColors.brandDeep : AppColors.grey200,
                          borderRadius: BorderRadius.circular(6),
                        ),
                      ),
                      const Gap(6),
                      Text(days[i], style: context.typo.labelSmall.copyWith(color: AppColors.grey700)),
                    ]),
                  ),
                ),
            ]),
          ),
          const Gap(12),
          KitNote(icon: PhosphorIconsFill.info, text: tr.svcMoneyNote),
        ],
      ],
    );
  }
}

// ---------------- Svc-4 · The customer books ----------------

/// Svc-4 · On a shop page: pick a style, then a time. Each time is one of the shop's appointment slots; choosing one
/// hands over to that slot's own Book button, which shows the booking terms before anything is paid.
class ServiceBookingPicker extends HookWidget {
  const ServiceBookingPicker({super.key, required this.listings, required this.seller, required this.slotCard});
  final List<StoreListing> listings;
  final String seller;

  /// Draws the chosen slot with its own Book button.
  final Widget Function(StoreListing slot) slotCard;

  /// The appointment slots a customer can still book.
  static List<StoreListing> openSlots(List<StoreListing> all, DateTime now) => [
        for (final l in all)
          if (l.active && l.stock == 1 && (DateTime.tryParse(l.bookingStartsAt ?? '')?.isAfter(now) ?? false)) l,
      ]..sort((a, b) => a.bookingStartsAt!.compareTo(b.bookingStartsAt!));

  @override
  Widget build(BuildContext context) {
    final slots = openSlots(listings, DateTime.now());
    final styles = <String, double>{};
    for (final s in slots) {
      styles.putIfAbsent(s.title, () => s.price);
    }
    final style = useState<String?>(null);
    final slotId = useState<String?>(null);
    final walkIn = useState(false);
    if (slots.isEmpty) return const SizedBox.shrink();
    final times = [for (final s in slots) if (s.title == style.value) s];
    final chosen = times.where((s) => s.id == slotId.value).firstOrNull;
    final today = lagosDay(DateTime.now());
    return KitCard(
      key: const Key('svc-book-picker'),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        FlowLabel(tr.svcPickStyle),
        for (final e in styles.entries)
          Padding(
            padding: const EdgeInsets.only(bottom: 6),
            child: KitOptionTile(
              key: Key('svc-style-${e.key}'),
              icon: PhosphorIconsFill.scissors,
              title: e.key,
              trailing: Text(naira(e.value), style: context.typo.bodyLarge.copyWith(fontWeight: FontWeight.w700, color: AppColors.grey1000)),
              selected: style.value == e.key,
              onTap: () {
                style.value = e.key;
                slotId.value = null;
                walkIn.value = false;
              },
            ),
          ),
        if (style.value != null) ...[
          const Gap(6),
          FlowLabel(tr.svcPickTime),
          KitChips(children: [
            for (final s in times)
              KitChip(
                key: Key('svc-slot-${s.id}'),
                label: lagosDay(DateTime.parse(s.bookingStartsAt!)) == today
                    ? svcTime(DateTime.parse(s.bookingStartsAt!))
                    : '${svcDay(lagosDay(DateTime.parse(s.bookingStartsAt!)))}, ${svcTime(DateTime.parse(s.bookingStartsAt!))}',
                selected: slotId.value == s.id,
                onTap: () => slotId.value = s.id,
              ),
          ]),
        ],
        if (chosen != null) ...[
          const Gap(10),
          KitNote(icon: PhosphorIconsFill.shieldCheck, text: tr.svcBookPayNote(naira(chosen.price), seller)),
          const Gap(8),
          slotCard(chosen),
        ],
        const Gap(4),
        TextButton(key: const Key('svc-walk-in'), onPressed: () => walkIn.value = !walkIn.value, child: Text(tr.svcJustWalkIn)),
        if (walkIn.value) KitNote(text: tr.svcWalkInNote(seller)),
      ]),
    );
  }
}

/// What customers see when they open the poster, with the sample shop in preview. A signed-in seller sees their
/// own shop page.
class SvcBookPreviewScreen extends ConsumerWidget {
  const SvcBookPreviewScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return FlowPage(
      title: SvcSamples.storeName,
      showLanguage: false,
      children: [
        KitBanner(tone: KitTone.good, icon: PhosphorIconsFill.shieldCheck, text: tr.svcNoAppNeeded),
        const Gap(12),
        ServiceBookingPicker(
          listings: SvcSamples.appointments(),
          seller: SvcSamples.storeName,
          slotCard: (s) => KitPrimaryButton(
            key: const Key('svc-book-pay'),
            label: tr.svcBookAndPay(naira(s.price)),
            onPressed: () => svcSnack(context, tr.svcPreviewOnly),
          ),
        ),
      ],
    );
  }
}
