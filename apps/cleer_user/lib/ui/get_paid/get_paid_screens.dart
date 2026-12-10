import 'package:amplify_flutter/amplify_flutter.dart' show Amplify;
import 'package:cleer/domain/providers/agreement/agreement_provider.dart';
import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/providers/seller_cash/seller_cash_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart' show failureText;
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/agreements/create_agreement/widgets/linked_bank_accounts_bottom_sheet.dart';
import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/common/flow_page.dart';
import 'package:cleer/ui/core/format/naira.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/core/widgets/request_failure_view.dart';
import 'package:cleer/ui/agreements/create_agreement/models/agreement_type.dart';
import 'package:cleer_api/cleer_api.dart' show sendClientWriteForResult;
import 'package:cleer_ui/themes/theme_utils.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer/ui/service/service_deposit_screens.dart' show DepKindScreen;
import 'package:cleer/ui/service/service_staged_screens.dart' show SvcQuoteScreen;
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';

void _push(BuildContext context, Widget page) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));

String _pct(double share) => '${(share * 100).round()}%';

enum PaidWhen { atDoor, afterCheck, deposit, stages }

/// Cash-1-Options: the ways a seller can be paid, each opening where that kind of deal starts:
/// - At the door: a deal delivered by a Cleer rider or in person; the buyer's code at the handover releases the money
///   after Cleer's cool-off (DoorReleaseCard).
/// - After the buyer checks: the standard deal.
/// - Deposit first: the order set-up (Dep-1), where part is paid when the seller starts.
/// - In stages: the staged quote (Svc-5), each part paid when it's approved.
class PaidWhenScreen extends HookWidget {
  const PaidWhenScreen({super.key});

  static bool available(PaidWhen w) => true;

  /// Where each way starts.
  static void start(BuildContext context, PaidWhen w) => switch (w) {
        PaidWhen.atDoor || PaidWhen.afterCheck => CreateAgreementRoute(type: AgreementType.request).push(context),
        PaidWhen.deposit => _push(context, const DepKindScreen()),
        PaidWhen.stages => _push(context, const SvcQuoteScreen()),
      };

  @override
  Widget build(BuildContext context) {
    final picked = useState(PaidWhen.afterCheck);
    final options = <(PaidWhen, IconData, String, String, String)>[
      (PaidWhen.atDoor, PhosphorIconsDuotone.doorOpen, tr.sellPaidAtDoor, tr.sellPaidAtDoorSub(CleerRules.releaseCoolOff.inHours), tr.sellPaidAtDoorTag),
      (PaidWhen.afterCheck, PhosphorIconsDuotone.package, tr.sellPaidAfterCheck, tr.sellPaidAfterCheckSub('${CleerRules.inspectionStandard.inHours}'), tr.sellPaidAfterCheckTag),
      (PaidWhen.deposit, PhosphorIconsDuotone.basket, tr.sellPaidDeposit, tr.sellPaidDepositSub, tr.sellPaidDepositTag),
      (PaidWhen.stages, PhosphorIconsDuotone.stairs, tr.sellPaidStages, tr.sellPaidStagesSub, tr.sellPaidStagesTag),
    ];
    final ok = available(picked.value);
    return FlowPage(
      title: tr.sellPaidTitle,
      listenText: tr.sellPaidSub,
      primaryKey: const Key('paid-primary'),
      primaryLabel: ok ? tr.sellPaidStart : null,
      onPrimary: ok ? () => start(context, picked.value) : null,
      children: [
        FlowHeading(tr.sellPaidHeading, sub: tr.sellPaidSub),
        for (final (w, icon, title, sub, tag) in options) ...[
          KitOptionTile(
            key: Key('paid-${w.name}'),
            icon: icon,
            title: title,
            subtitle: '$sub\n$tag',
            selected: picked.value == w,
            trailing: available(w) ? null : KitPill(tr.sellNotYet, tone: KitTone.warn),
            onTap: () => picked.value = w,
          ),
          const Gap(8),
        ],
        if (!ok) KitNote(key: const Key('paid-not-yet'), text: tr.sellPaidNotYetNote, caution: true),
        const Gap(4),
        KitCard(
          key: const Key('paid-early'),
          onTap: () => _push(context, const EarlyPayoutScreen()),
          child: _LinkRow(icon: PhosphorIconsDuotone.lightning, title: tr.sellEarlyTitle, sub: tr.sellPaidEarlySub),
        ),
        const Gap(8),
        KitCard(
          key: const Key('paid-coming'),
          onTap: () => _push(context, const MoneyComingScreen()),
          child: _LinkRow(icon: PhosphorIconsDuotone.calendarDots, title: tr.sellComingTitle, sub: tr.sellPaidComingSub),
        ),
      ],
    );
  }
}

class _LinkRow extends StatelessWidget {
  const _LinkRow({required this.icon, required this.title, required this.sub});
  final IconData icon;
  final String title, sub;
  @override
  Widget build(BuildContext context) => Row(children: [
        KitIconBox(icon),
        const Gap(12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: context.typo.labelLarge.copyWith(fontWeight: FontWeight.w600, color: AppColors.grey1000)),
            Text(sub, style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
          ]),
        ),
        const PhosphorIcon(PhosphorIconsBold.caretRight, size: 16, color: AppColors.grey500),
      ]);
}

/// Cash-3-Early: whether this seller qualifies for part of a courier deal at pickup, on their own figures.
/// Paying early is not switched on in Cleer yet (needs backend), so the page explains the rules and the seller's standing.
class EarlyPayoutScreen extends ConsumerWidget {
  const EarlyPayoutScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(earlyPayoutStatusProvider);
    return FlowPage(
      title: tr.sellEarlyTitle,
      listenText: tr.sellEarlySub,
      secondaryLabel: tr.sellComingTitle,
      onSecondary: () => _push(context, const MoneyComingScreen()),
      children: [
        FlowHeading(tr.sellEarlyTitle, sub: tr.sellEarlySub),
        ...async.when(
          loading: () => [const Center(child: Padding(padding: EdgeInsets.all(32), child: CircularProgressIndicator(color: AppColors.brandDeep)))],
          error: (e, _) => [RequestFailureView(error: e, onRetry: () => ref.invalidate(earlyPayoutStatusProvider))],
          data: (s) => [
            KitBanner(
              key: const Key('early-standing'),
              tone: s.eligible || s.blockers.every((b) => b == EarlyPayoutBlocker.notBookedInCleer) ? KitTone.good : KitTone.warn,
              title: s.trust == null ? null : tr.sellEarlyTrust('${s.trust}'),
              text: s.blockers.contains(EarlyPayoutBlocker.score)
                  ? tr.sellEarlyScoreLow('${CleerRules.earlyPayoutMinTrust}')
                  : s.blockers.contains(EarlyPayoutBlocker.recentLostDispute)
                      ? tr.sellEarlyLostDispute('${CleerRules.earlyPayoutCleanDisputeDays}')
                      : tr.sellEarlyQualify,
            ),
            const Gap(12),
            if (s.dealAmount != null) ...[
              FlowLabel(tr.sellEarlyOnDeal(naira(s.dealAmount!))),
              KitCard(
                key: const Key('early-split'),
                child: Column(children: [
                  FlowRow(tr.sellEarlyAtPickup(_pct(CleerRules.earlyPayoutShare)), naira(s.early)),
                  FlowRow(tr.sellEarlyRest, naira(s.rest)),
                  FlowRow(tr.sellEarlyTotal, naira(s.dealAmount!), strong: true),
                ]),
              ),
              const Gap(12),
            ],
            FlowLabel(tr.sellEarlyRules),
            KitRule(tr.sellEarlyRule1),
            KitRule(tr.sellEarlyRule2(naira(s.cap))),
            KitRule(tr.sellEarlyRule3),
            const Gap(8),
            KitNote(text: tr.sellEarlyOff('${CleerRules.earlyPayoutMinTrust}', '${CleerRules.earlyPayoutCleanDisputeDays}')),
            const Gap(8),
            KitNote(key: const Key('early-not-yet'), text: tr.sellEarlyNotYet, caution: true),
          ],
        ),
      ],
    );
  }
}

/// Cash-4-Coming: money held for the seller, by the day it is expected, from their real deals.
class MoneyComingScreen extends ConsumerWidget {
  const MoneyComingScreen({super.key});

  static String dayLabel(DateTime? d, DateTime now) {
    if (d == null) return tr.sellComingNoDate;
    final today = DateTime(now.year, now.month, now.day);
    final f = DateFormat('EEE d MMM').format(d);
    if (d == today) return tr.sellComingToday(f);
    return DateFormat('EEEE d MMM').format(d);
  }

  static String kindLine(ComingItem i) => switch (i.kind) {
        ComingKind.stage => tr.sellComingStage(i.title, i.stage ?? ''),
        ComingKind.autoRelease => tr.sellComingAuto(i.title),
        ComingKind.afterConfirm => tr.sellComingConfirm(i.title),
      };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(moneyComingProvider);
    final guest = ref.watch(guestModeProvider);
    return FlowPage(
      title: tr.sellComingTitle,
      listenText: tr.sellComingNote,
      children: async.when(
        loading: () => [const Center(child: Padding(padding: EdgeInsets.all(32), child: CircularProgressIndicator(color: AppColors.brandDeep)))],
        error: (e, _) => [RequestFailureView(error: e, onRetry: () => ref.invalidate(moneyComingProvider))],
        data: (m) => [
          KitCard(
            key: const Key('coming-total'),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(tr.sellComingNext7, style: context.typo.bodySmall.copyWith(color: AppColors.grey700)),
              Text(naira(m.nextDaysTotal), style: context.typo.headlineMedium.copyWith(fontWeight: FontWeight.w700, color: AppColors.grey1000)),
              Text(tr.sellComingFrom(m.nextDaysDeals), style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
            ]),
          ),
          const Gap(12),
          if (m.items.isEmpty) KitNote(key: const Key('coming-empty'), text: tr.sellComingEmpty),
          for (final (day, items) in m.byDay) ...[
            FlowLabel('${dayLabel(day, DateTime.now())} · ${naira(items.fold<double>(0, (t, i) => t + i.amount))}'),
            KitCard(
              child: Column(children: [
                for (final i in items)
                  InkWell(
                    key: Key('coming-${i.id}-${i.amount.round()}'),
                    onTap: guest ? null : () => AgreementDetailsRoute(id: i.id).push(context),
                    child: FlowRow(kindLine(i), naira(i.amount)),
                  ),
              ]),
            ),
            const Gap(8),
          ],
          if (m.items.isNotEmpty) KitNote(text: tr.sellComingNote),
        ],
      ),
    );
  }
}

/// Edge-Payout-Failed: the bank refused the transfer. Says why, when Cleer tries again, and lets the seller pick
/// another account or (once the automatic tries are used up) ask for this one again.
class PayoutFailedScreen extends HookConsumerWidget {
  const PayoutFailedScreen({super.key, required this.agreementId});
  final String agreementId;

  static String retryText(PayoutFailure f) => f.nextTryAt != null
      ? tr.sellPayoutRetryAt(DateFormat('EEE h:mm a').format(f.nextTryAt!.toLocal()))
      : tr.sellPayoutWaitingForYou;

  /// The board's "We'll try again · Automatically, in 2 hours" row.
  static String nextTryText(PayoutFailure f) => f.nextTryAt != null
      ? tr.sellPayoutAutoAt(DateFormat('EEE h:mm a').format(f.nextTryAt!.toLocal()))
      : tr.sellPayoutWaitingForYou;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(payoutFailureProvider(agreementId));
    final busy = useState(false);
    final guest = ref.watch(guestModeProvider);
    Future<void> run(Future<void> Function() job, String done) async {
      busy.value = true;
      try {
        await job();
        if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(done)));
      } catch (e) {
        if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(e))));
      } finally {
        if (context.mounted) busy.value = false;
      }
    }

    Future<void> another() async {
      final d = await LinkedBankAccountsBottomSheet.show(context);
      if (d == null || !context.mounted || guest) return;
      await run(() async {
        await sendClientWriteForResult(Amplify.API, 'useAnotherPayoutAccount', {'agreementId': agreementId, 'accountNumber': d.accountNumber, 'bankCode': d.bankCode});
        ref.invalidate(payoutFailureProvider(agreementId));
        ref.invalidate(agreementDetailsProvider(agreementId));
      }, tr.payoutAccountChanged);
    }

    final f = async.value;
    return FlowPage(
      title: tr.sellPayoutTitle,
      primaryKey: const Key('payout-another'),
      primaryLabel: f?.failed == true ? tr.sellPayoutUseAnotherBank : null,
      onPrimary: busy.value ? null : another,
      secondaryLabel: f?.failed == true ? (busy.value ? tr.sellPayoutTrying : tr.sellPayoutTryAgain) : null,
      onSecondary: f?.mayRetry == true && !busy.value ? () => run(() => retryPayout(ref, agreementId), tr.sellPayoutRetrying) : null,
      children: async.when(
        loading: () => [const Center(child: Padding(padding: EdgeInsets.all(32), child: CircularProgressIndicator(color: AppColors.brandDeep)))],
        error: (e, _) => [RequestFailureView(error: e, onRetry: () => ref.invalidate(payoutFailureProvider(agreementId)))],
        data: (f) => !f.failed
            ? [KitBanner(key: const Key('payout-ok'), tone: KitTone.good, text: tr.sellPayoutNotFailed)]
            : [
                if (f.code != null) KitPill(tr.sellPayoutDeal(f.code!), icon: PhosphorIconsBold.hash),
                const Gap(8),
                KitBanner(
                  key: const Key('payout-failed'),
                  tone: KitTone.bad,
                  title: tr.sellPayoutHeading,
                  text: tr.sellPayoutBody(f.bankName ?? tr.sellPayoutYourBank, f.last4 ?? '', naira(f.amount ?? 0)),
                ),
                const Gap(12),
                KitCard(
                  child: Column(children: [
                    FlowRow(tr.sellPayoutAmount, naira(f.amount ?? 0), strong: true),
                    FlowRow(tr.sellPayoutReason, f.reason ?? '–'),
                    FlowRow(tr.sellPayoutNextTry, nextTryText(f)),
                  ]),
                ),
                const Gap(12),
                if (f.payoutName != null) KitNote(text: tr.sellPayoutOwnName(f.payoutName!)),
                if (f.waitingForYou && !f.mayRetry) ...[const Gap(8), KitNote(text: tr.sellPayoutAskedRecently, caution: true)],
              ],
      ),
    );
  }
}

/// On a seller's deal page: shows only when the payout failed, and leads to [PayoutFailedScreen].
class PayoutFailedBanner extends ConsumerWidget {
  const PayoutFailedBanner({super.key, required this.agreementId});
  final String agreementId;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final f = ref.watch(payoutFailureProvider(agreementId)).value;
    if (f == null || !f.failed) return const SizedBox.shrink();
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: KitBanner(
        key: const Key('deal-payout-failed'),
        tone: KitTone.bad,
        title: tr.sellPayoutHeading,
        text: '${f.reason ?? ''} · ${PayoutFailedScreen.retryText(f)}',
        action: tr.sellDetailSeeWhat,
        onAction: () => _push(context, PayoutFailedScreen(agreementId: agreementId)),
      ),
    );
  }
}
