import 'package:cleer/ui/core/format/naira.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/domain/providers/v7/cancel_providers.dart';
import 'dart:async';

import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/agreements/agreement_details/view_model/release_funds_view_model.dart';
import 'package:cleer/ui/agreements/agreement_details/widgets/release_funds_bottom_sheet.dart';
import 'package:cleer/ui/agreements/extensions/agreement_ui_extensions.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_core/config/cleer_rules.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/ui/preview/guest_gate.dart';
import 'package:cleer/ui/agreements/agreement_details/widgets/inspection_checks.dart';
import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/ui/agreements/item_identity/item_identity.dart';
import 'package:cleer/ui/agreements/item_identity/item_identity_widgets.dart';

/// v6 · Delivered-item card with buyer urgency (design: "Delivered · inspect").
/// Green > ½ window, amber ½→⅙, red < ⅙. Shows deadline (Lagos + device time when different),
/// live countdown, shrinking bar, reminder chips, a 3-item quick check, Release / Report.
/// Literal colours only (no Dimens/context.color tokens that may not exist).
class DeliveredItemCard extends HookConsumerWidget {
  DeliveredItemCard({super.key, required this.agreement, this.sellerFirstName});

  final Agreement agreement;
  final String? sellerFirstName;

  static final _palette = {
    UrgencyPhase.calm: _Pal(tr.needsYouToday, tr.checkYourItemToday, AppColors.successLight, AppColors.green200, AppColors.green1000, AppColors.green800, AppColors.success, AppColors.green700),
    UrgencyPhase.soon: _Pal(tr.timeSRunning, tr.checkYourItemSoon, AppColors.amberTint, AppColors.warningLight, AppColors.cFF3D2300, AppColors.warning, AppColors.amberStrong, AppColors.amberBright),
    UrgencyPhase.urgent: _Pal(tr.lastChance, tr.reportNowOrItReleases, AppColors.errorLight, AppColors.cFFF2C4CF, AppColors.cFF3D0A0B, AppColors.cFF5C0F11, AppColors.error, AppColors.error),
    UrgencyPhase.paused: _Pal(tr.pausedByCleer, tr.releaseIsOnHold, AppColors.infoLight, AppColors.blue200, AppColors.secondary, AppColors.blue800, AppColors.blue700, AppColors.blue700),
    UrgencyPhase.closed: _Pal(tr.releasing, tr.theWindowHasEnded, AppColors.grayComponent, AppColors.outline, AppColors.grey1000, AppColors.grey800, AppColors.grey800, AppColors.grey400),
  };

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = useState(DateTime.now());
    useEffect(() {
      final t = Timer.periodic(const Duration(seconds: 1), (_) => now.value = DateTime.now());
      return t.cancel;
    }, const []);
    final checks = useState<Set<int>>({});
    final releasing = ref.watch(releaseFundsViewModelProvider(agreement.id!)).isLoading;
    final identity = ref.watch(itemIdentityProvider(agreement.id!)).value;

    final serverState = ref.watch(cancelOptionsProvider(agreement.id!)).value;
    final paused = serverState?.autoReleaseBlocked ?? false;
    final window = Duration(seconds: serverState?.inspectionWindowSec ?? CleerRules.inspectionStandard.inSeconds);
    final left = agreement.autoReleaseRemaining(now.value) ?? Duration.zero;
    final phase = urgencyPhase(left: left, window: window, paused: paused);
    final p = _palette[phase]!;
    final urgent = phase == UrgencyPhase.urgent;
    final seller = (sellerFirstName?.trim().isNotEmpty ?? false) ? sellerFirstName!.trim() : tr.theSeller;
    final amount = naira(agreement.amount);

    final deadlineAt = agreement.releaseEligibleAt;
    final lagos = deadlineAt == null ? null : toLagos(deadlineAt);
    final lagosNow = toLagos(now.value);
    String fmt(DateTime t, DateTime ref) {
      final sameDay = t.year == ref.year && t.month == ref.month && t.day == ref.day;
      final tomorrow = ref.add(const Duration(days: 1));
      final isTomorrow = t.year == tomorrow.year && t.month == tomorrow.month && t.day == tomorrow.day;
      final day = sameDay ? tr.today : isTomorrow ? tr.tomorrow : DateFormat('EEE d MMM').format(t);
      return '$day, ${DateFormat('h:mma').format(t).toLowerCase()}';
    }
    final local = deadlineAt?.toLocal();
    final showLocal = local != null && local.timeZoneOffset != Duration(hours: 1);

    final h = left.inHours, m = left.inMinutes.remainder(60), s = left.inSeconds.remainder(60);
    final clock = paused ? tr.paused : '${h}h ${m.toString().padLeft(2, '0')}m ${s.toString().padLeft(2, '0')}s';
    final reminders = CleerRules.remindersFor(window);
    String remLabel(Duration d) => d.inHours >= 1 ? '${d.inHours}h' : '${d.inMinutes}m';

    final perishable = window <= CleerRules.inspectionPerishable;
    final (items, tip) = inspectionChecks(inspectionKind(category: agreement.category, itemName: agreement.description.split(',').first, perishable: perishable));
    final body = switch (phase) {
      UrgencyPhase.paused => tr.cleerIsCheckingTheDeliveryNothing,
      UrgencyPhase.urgent => tr.littleTimeLeftIfSomethingS('${amount}', '${seller}'),
      UrgencyPhase.soon => tip ?? tr.openItAndRunTheQuick,
      UrgencyPhase.closed => tr.noProblemWasReportedInTime,
      UrgencyPhase.calm => perishable
          ? tr.perishablesHave2HoursFromDelivery
          : tr.youHaveHoursFromDeliveryChecking('${window.inHours}'),
    };

    final allChecked = checks.value.length == items.length;

    TextStyle ts(double size, {FontWeight w = FontWeight.w400, Color c = AppColors.grey1000, double? h}) =>
        TextStyle(fontSize: size, fontWeight: w, color: c, height: h);
    final itemName = agreement.description.split(',').first.trim();
    final namedItem = itemName.isNotEmpty && itemName.length <= 28;
    final title = switch (phase) {
      UrgencyPhase.soon when namedItem => tr.checkYourNamedItemSoon(itemName),
      UrgencyPhase.calm when namedItem => tr.checkYourNamedItemToday(itemName),
      _ => p.title,
    };
    final delivery = ref.watch(agreementDeliveryProvider(agreement.id!)).value;
    final canExtend = delivery?.canExtendInspection == true;
    Future<void> moreTime() async {
      if (!canExtend) {
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr.detailsMoreTimeUsed)));
        return;
      }
      final confirmed = await showDialog<bool>(
        context: context,
        builder: (context) => AlertDialog(
          title: Text(tr.detailsMoreTimeTitle),
          content: Text(tr.detailsMoreTimeBody),
          actions: [
            TextButton(onPressed: () => Navigator.pop(context, false), child: Text(tr.cancel)),
            FilledButton(onPressed: () => Navigator.pop(context, true), child: Text(tr.detailsMoreTimeConfirm)),
          ],
        ),
      );
      if (confirmed != true || !context.mounted) return;
      try {
        await ref.read(agreementDeliveryProvider(agreement.id!).notifier).run('extendInspection');
      } catch (e) {
        if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(e))));
      }
    }

    final later = <(IconData, String, String, VoidCallback, bool)>[
      (PhosphorIconsBold.clockClockwise, tr.detailsMoreTime, tr.detailsMoreTimeSub(seller), moreTime, canExtend || ref.watch(guestModeProvider)),
      (PhosphorIconsBold.userCirclePlus, tr.detailsAskSomeone, tr.detailsAskSomeoneSub, () => TrustedPersonRoute(id: agreement.id!, $extra: agreement).push(context), true),
      (PhosphorIconsBold.package, tr.detailsNotArrived, tr.detailsNotArrivedSub(seller), () => DisputeRoute(id: agreement.id!).push(context), true),
    ];

    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: p.bg, borderRadius: BorderRadius.circular(16), border: Border.all(color: p.bd)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            width: 36, height: 36,
            decoration: BoxDecoration(color: p.accent, shape: BoxShape.circle),
            child: PhosphorIcon(_icon(phase), color: Colors.white, size: 19),
          ),
          const SizedBox(width: 10),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(p.eyebrow.toUpperCase(), style: ts(11, w: FontWeight.w700, c: p.accent).copyWith(letterSpacing: .9)),
            const SizedBox(height: 2),
            Text(title, style: ts(16, w: FontWeight.w600, c: p.fg)),
            const SizedBox(height: 2),
            Text(body, style: ts(13, c: p.sub, h: 1.45)),
          ])),
        ]),
        const SizedBox(height: 12),
        _white(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(tr.reportAProblemBy, style: ts(12, c: AppColors.grey600)),
              Text(paused || lagos == null ? tr.noDeadlineWhilePaused : (showLocal ? '${fmt(lagos, lagosNow)} (Lagos)' : fmt(lagos, lagosNow)), style: ts(17, w: FontWeight.w600)),
              if (showLocal && !paused)
                Text(tr.thatSWhereYouAre('${fmt(local, now.value)}'), style: ts(12, c: AppColors.grey600)),
            ])),
            Text(clock, style: ts(15, w: FontWeight.w600, c: p.accent).copyWith(fontFeatures: const [FontFeature.tabularFigures()])),
          ]),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: paused ? 1 : windowFractionLeft(left: left, window: window).clamp(0.02, 1.0),
              minHeight: 6, backgroundColor: AppColors.surfaceSoft, valueColor: AlwaysStoppedAnimation(p.bar),
            ),
          ),
          const SizedBox(height: 8),
          Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
            const PhosphorIcon(PhosphorIconsBold.bellRinging, size: 13, color: AppColors.grey600),
            Text(tr.reminders, style: ts(11, c: AppColors.grey600)),
            for (final r in reminders)
              _chip(remLabel(r), sent: !paused && left <= r),
          ]),
        ])),
        const SizedBox(height: 12),
        _white(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(12, 10, 12, 6),
            child: Row(children: [
              Expanded(child: Text(tr.quickCheckBeforeYouRelease, style: ts(13, w: FontWeight.w600))),
              Text(allChecked ? tr.allGood : '${checks.value.length} of ${items.length}',
                  style: ts(12, w: FontWeight.w600, c: allChecked ? AppColors.success : AppColors.grey600)),
            ]),
          ),
          for (var i = 0; i < items.length; i++)
            InkWell(
              onTap: () => checks.value = {...checks.value}..toggle(i),
              child: Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                decoration: const BoxDecoration(border: Border(top: BorderSide(color: AppColors.surfaceSoft))),
                child: Row(children: [
                  PhosphorIcon(checks.value.contains(i) ? PhosphorIconsFill.checkSquare : PhosphorIconsRegular.square,
                      size: 20, color: checks.value.contains(i) ? AppColors.green700 : AppColors.grey300),
                  const SizedBox(width: 10),
                  Expanded(child: Text(items[i], style: ts(13, c: AppColors.grey800))),
                ]),
              ),
            ),
        ]), padding: EdgeInsets.zero),
        // The seller recorded an IMEI or VIN: the buyer checks it against the phone (*#06#) or the car.
        if (identity?.identity case final recorded? when identity!.canAnswer) ...[
          const SizedBox(height: 12),
          _white(ItemIdentityCheck(agreementId: agreement.id!, identity: recorded)),
        ],
        if (phase != UrgencyPhase.closed && !paused) ...[
          const SizedBox(height: 12),
          _white(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Padding(padding: const EdgeInsets.fromLTRB(12, 10, 12, 6), child: Text(tr.detailsCantCheck, style: ts(13, w: FontWeight.w600))),
            for (final lt in later)
              InkWell(
                onTap: () => guestGuard(context, ref, lt.$4),
                child: Opacity(
                  opacity: lt.$5 ? 1 : .5,
                  child: Container(
                    padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                    decoration: const BoxDecoration(border: Border(top: BorderSide(color: AppColors.surfaceSoft))),
                    child: Row(children: [
                      PhosphorIcon(lt.$1, size: 18, color: AppColors.brandDeep),
                      const SizedBox(width: 10),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(lt.$2, style: ts(13, w: FontWeight.w600)),
                          const SizedBox(height: 1),
                          Text(lt.$3, style: ts(11, c: AppColors.grey600, h: 1.4)),
                        ]),
                      ),
                      const SizedBox(width: 10),
                      const PhosphorIcon(PhosphorIconsBold.caretRight, size: 12, color: AppColors.grey300),
                    ]),
                  ),
                ),
              ),
          ]), padding: EdgeInsets.zero),
        ],
        const SizedBox(height: 12),
        if (releasing)
          const Padding(padding: EdgeInsets.symmetric(vertical: 12), child: Center(child: CircularProgressIndicator(color: AppColors.brandDeep)))
        else
          Row(children: [
            Expanded(
              child: SizedBox(
                height: 46,
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: urgent ? Colors.white : AppColors.primary,
                    foregroundColor: AppColors.green1000,
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  ),
                  onPressed: phase == UrgencyPhase.closed ? null : () => ReleaseFundsBottomSheet.show(context, agreement: agreement),
                  child: Text(tr.releaseFundsaa89e, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                ),
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              height: 46,
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(
                  backgroundColor: urgent ? AppColors.error : Colors.transparent,
                  foregroundColor: urgent ? Colors.white : AppColors.brandDeep,
                  side: BorderSide(color: urgent ? AppColors.error : AppColors.brandDeep),
                  minimumSize: const Size(0, 46),
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                ),
                onPressed: phase == UrgencyPhase.closed ? null : () => DisputeRoute(id: agreement.id!).push(context),
                child: Text(tr.reportIssue, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
              ),
            ),
          ]),
        const SizedBox(height: 10),
        Text(
          paused ? tr.youCanStillReportAProblem : tr.afterTheDeadlineIsReleasedTo('${amount}', '${seller}'),
          textAlign: TextAlign.center,
          style: ts(12, c: p.sub, h: 1.45),
        ),
      ]),
    );
  }

  static PhosphorIconData _icon(UrgencyPhase ph) => switch (ph) {
        UrgencyPhase.calm => PhosphorIconsFill.package,
        UrgencyPhase.soon => PhosphorIconsFill.hourglassMedium,
        UrgencyPhase.urgent => PhosphorIconsFill.warning,
        UrgencyPhase.paused => PhosphorIconsFill.pauseCircle,
        UrgencyPhase.closed => PhosphorIconsFill.lockSimpleOpen,
      };

  static Widget _white(Widget child, {EdgeInsets padding = const EdgeInsets.all(12)}) => Container(
        padding: padding,
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12)),
        child: child,
      );

  static Widget _chip(String label, {required bool sent}) => Container(
        height: 20,
        padding: const EdgeInsets.symmetric(horizontal: 7),
        decoration: BoxDecoration(color: sent ? AppColors.grayComponent : AppColors.brandTint, borderRadius: BorderRadius.circular(10)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          PhosphorIcon(sent ? PhosphorIconsBold.check : PhosphorIconsBold.clock,
              size: 11, color: sent ? AppColors.grey600 : AppColors.blue800),
          const SizedBox(width: 3),
          Text(label, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: sent ? AppColors.grey600 : AppColors.blue800)),
        ]),
      );
}

class _Pal {
  const _Pal(this.eyebrow, this.title, this.bg, this.bd, this.fg, this.sub, this.accent, this.bar);
  final String eyebrow, title;
  final Color bg, bd, fg, sub, accent, bar;
}

extension on Set<int> {
  void toggle(int i) => contains(i) ? remove(i) : add(i);
}
