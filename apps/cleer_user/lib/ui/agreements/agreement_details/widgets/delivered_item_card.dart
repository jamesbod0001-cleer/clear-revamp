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
import 'package:phosphor_flutter/phosphor_flutter.dart';

/// v6 · Delivered-item card with buyer urgency (design: "Delivered · inspect").
/// Green > ½ window, amber ½→⅙, red < ⅙. Shows deadline (Lagos + device time when different),
/// live countdown, shrinking bar, reminder chips, a 3-item quick check, Release / Report.
/// Literal colours only (no Dimens/context.color tokens that may not exist).
class DeliveredItemCard extends HookConsumerWidget {
  const DeliveredItemCard({super.key, required this.agreement, this.sellerFirstName});

  final Agreement agreement;
  final String? sellerFirstName;

  static const _palette = {
    UrgencyPhase.calm: _Pal('Needs you today', 'Check your item today', Color(0xFFEEFDF3), Color(0xFFBFF5D3), Color(0xFF04190C), Color(0xFF296B42), Color(0xFF005833), Color(0xFF3B935C)),
    UrgencyPhase.soon: _Pal('Time’s running', 'Check your item soon', Color(0xFFFDF0E1), Color(0xFFEBDBC7), Color(0xFF3D2300), Color(0xFF563105), Color(0xFFB86E00), Color(0xFFE8A317)),
    UrgencyPhase.urgent: _Pal('Last chance', 'Report now or it releases', Color(0xFFFBEEF2), Color(0xFFF2C4CF), Color(0xFF3D0A0B), Color(0xFF5C0F11), Color(0xFF9F1B1D), Color(0xFF9F1B1D)),
    UrgencyPhase.paused: _Pal('Paused by Cleer', 'Release is on hold', Color(0xFFEBF1FC), Color(0xFFC2CBDE), Color(0xFF030551), Color(0xFF1D3B75), Color(0xFF365287), Color(0xFF365287)),
    UrgencyPhase.closed: _Pal('Releasing', 'The window has ended', Color(0xFFF2F3F2), Color(0xFFE2E3E4), Color(0xFF1C211C), Color(0xFF424742), Color(0xFF424742), Color(0xFF9B9E9B)),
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

    final serverState = ref.watch(cancelOptionsProvider(agreement.id!)).value;
    final paused = serverState?.autoReleaseBlocked ?? false;
    final window = Duration(seconds: serverState?.inspectionWindowSec ?? CleerRules.inspectionStandard.inSeconds);
    final left = agreement.autoReleaseRemaining(now.value) ?? Duration.zero;
    final phase = urgencyPhase(left: left, window: window, paused: paused);
    final p = _palette[phase]!;
    final urgent = phase == UrgencyPhase.urgent;
    final seller = (sellerFirstName?.trim().isNotEmpty ?? false) ? sellerFirstName!.trim() : 'the seller';
    final amount = NumberFormat.currency(locale: 'en_NG', symbol: '₦', decimalDigits: 0).format(agreement.amount);

    final deadlineAt = agreement.releaseEligibleAt;
    final lagos = deadlineAt == null ? null : toLagos(deadlineAt);
    final lagosNow = toLagos(now.value);
    String fmt(DateTime t, DateTime ref) {
      final sameDay = t.year == ref.year && t.month == ref.month && t.day == ref.day;
      final tomorrow = ref.add(const Duration(days: 1));
      final isTomorrow = t.year == tomorrow.year && t.month == tomorrow.month && t.day == tomorrow.day;
      final day = sameDay ? 'Today' : isTomorrow ? 'Tomorrow' : DateFormat('EEE d MMM').format(t);
      return '$day, ${DateFormat('h:mma').format(t).toLowerCase()}';
    }
    final local = deadlineAt?.toLocal();
    final showLocal = local != null && local.timeZoneOffset != const Duration(hours: 1);

    final h = left.inHours, m = left.inMinutes.remainder(60), s = left.inSeconds.remainder(60);
    final clock = paused ? 'Paused' : '${h}h ${m.toString().padLeft(2, '0')}m ${s.toString().padLeft(2, '0')}s';
    final reminders = CleerRules.remindersFor(window);
    String remLabel(Duration d) => d.inHours >= 1 ? '${d.inHours}h' : '${d.inMinutes}m';

    final body = switch (phase) {
      UrgencyPhase.paused => 'Cleer is checking the delivery. Nothing will be released until we update you.',
      UrgencyPhase.urgent => 'Little time left. If something’s wrong, report it now. After the deadline $amount goes to $seller automatically.',
      UrgencyPhase.soon => 'Open it and run the quick check below. Most problems show up in the first few minutes.',
      UrgencyPhase.closed => 'No problem was reported in time, so the money is being released.',
      UrgencyPhase.calm => window <= CleerRules.inspectionPerishable
          ? 'Perishables have 2 hours from delivery. Checking now protects you if anything’s off.'
          : 'You have ${window.inHours} hours from delivery. Checking now protects you if anything’s off.',
    };

    const items = ['Matches the listing (model, colour, size)', 'Powers on and works as described', 'No damage, missing parts or swaps'];
    final allChecked = checks.value.length == items.length;

    TextStyle ts(double size, {FontWeight w = FontWeight.w400, Color c = const Color(0xFF1C211C), double? h}) =>
        TextStyle(fontSize: size, fontWeight: w, color: c, height: h);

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
            Text(p.title, style: ts(16, w: FontWeight.w600, c: p.fg)),
            const SizedBox(height: 2),
            Text(body, style: ts(13, c: p.sub, h: 1.45)),
          ])),
        ]),
        const SizedBox(height: 12),
        _white(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Report a problem by', style: ts(12, c: const Color(0xFF6D716D))),
              Text(paused || lagos == null ? 'No deadline while paused' : '${fmt(lagos, lagosNow)} (Lagos)', style: ts(17, w: FontWeight.w600)),
              if (showLocal && !paused)
                Text('That’s ${fmt(local!, now.value)} where you are', style: ts(12, c: const Color(0xFF6D716D))),
            ])),
            Text(clock, style: ts(15, w: FontWeight.w600, c: p.accent).copyWith(fontFamily: 'JetBrains Mono', fontFeatures: const [FontFeature.tabularFigures()])),
          ]),
          const SizedBox(height: 8),
          ClipRRect(
            borderRadius: BorderRadius.circular(6),
            child: LinearProgressIndicator(
              value: paused ? 1 : windowFractionLeft(left: left, window: window).clamp(0.02, 1.0),
              minHeight: 6, backgroundColor: const Color(0xFFF0F1F3), valueColor: AlwaysStoppedAnimation(p.bar),
            ),
          ),
          const SizedBox(height: 8),
          Wrap(spacing: 6, runSpacing: 6, crossAxisAlignment: WrapCrossAlignment.center, children: [
            Text('Reminders', style: ts(11, c: const Color(0xFF6D716D))),
            for (final r in reminders)
              _chip(remLabel(r), sent: !paused && left <= r),
          ]),
        ])),
        const SizedBox(height: 12),
        _white(Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Expanded(child: Text('Quick check before you release', style: ts(13, w: FontWeight.w600))),
            Text(allChecked ? 'All good ✓' : '${checks.value.length} of ${items.length}',
                style: ts(12, w: FontWeight.w600, c: allChecked ? const Color(0xFF005833) : const Color(0xFF6D716D))),
          ]),
          for (var i = 0; i < items.length; i++)
            InkWell(
              onTap: () => checks.value = {...checks.value}..toggle(i),
              child: Padding(
                padding: const EdgeInsets.symmetric(vertical: 9),
                child: Row(children: [
                  PhosphorIcon(checks.value.contains(i) ? PhosphorIcons.checkSquare(PhosphorIconsStyle.fill) : PhosphorIcons.square(),
                      size: 20, color: checks.value.contains(i) ? const Color(0xFF3B935C) : const Color(0xFFB3B5B3)),
                  const SizedBox(width: 10),
                  Expanded(child: Text(items[i], style: ts(13, c: const Color(0xFF424742)))),
                ]),
              ),
            ),
        ]), padding: const EdgeInsets.fromLTRB(12, 10, 12, 2)),
        const SizedBox(height: 12),
        if (releasing)
          const Padding(padding: EdgeInsets.symmetric(vertical: 12), child: Center(child: CircularProgressIndicator()))
        else
          Row(children: [
            Expanded(
              child: SizedBox(
                height: 46,
                child: FilledButton(
                  style: FilledButton.styleFrom(
                    backgroundColor: urgent ? Colors.white : const Color(0xFF60E491),
                    foregroundColor: const Color(0xFF04190C),
                    shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                    textStyle: ts(15, w: FontWeight.w600),
                  ),
                  onPressed: phase == UrgencyPhase.closed ? null : () => ReleaseFundsBottomSheet.show(context, agreement: agreement),
                  child: const Text('Release funds'),
                ),
              ),
            ),
            const SizedBox(width: 8),
            SizedBox(
              height: 46,
              child: OutlinedButton(
                style: OutlinedButton.styleFrom(
                  backgroundColor: urgent ? const Color(0xFF9F1B1D) : Colors.transparent,
                  foregroundColor: urgent ? Colors.white : const Color(0xFF365287),
                  side: BorderSide(color: urgent ? const Color(0xFF9F1B1D) : const Color(0xFF365287)),
                  padding: const EdgeInsets.symmetric(horizontal: 16),
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(10)),
                  textStyle: ts(15, w: FontWeight.w600),
                ),
                onPressed: phase == UrgencyPhase.closed ? null : () => ReportIssueRoute(id: agreement.id!, $extra: agreement).push(context),
                child: const Text('Report issue'),
              ),
            ),
          ]),
        const SizedBox(height: 10),
        Text(
          paused ? 'You can still report a problem while the release is paused.' : 'After the deadline, $amount is released to $seller and Cleer can’t reverse it.',
          textAlign: TextAlign.center,
          style: ts(12, c: p.sub, h: 1.45),
        ),
      ]),
    );
  }

  static PhosphorIconData _icon(UrgencyPhase ph) => switch (ph) {
        UrgencyPhase.calm => PhosphorIcons.package(PhosphorIconsStyle.fill),
        UrgencyPhase.soon => PhosphorIcons.hourglassMedium(PhosphorIconsStyle.fill),
        UrgencyPhase.urgent => PhosphorIcons.warning(PhosphorIconsStyle.fill),
        UrgencyPhase.paused => PhosphorIcons.pauseCircle(PhosphorIconsStyle.fill),
        UrgencyPhase.closed => PhosphorIcons.lockSimpleOpen(PhosphorIconsStyle.fill),
      };

  static Widget _white(Widget child, {EdgeInsets padding = const EdgeInsets.all(12)}) => Container(
        padding: padding,
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12)),
        child: child,
      );

  static Widget _chip(String label, {required bool sent}) => Container(
        height: 20,
        padding: const EdgeInsets.symmetric(horizontal: 7),
        decoration: BoxDecoration(color: sent ? const Color(0xFFF2F3F2) : const Color(0xFFEBF1FC), borderRadius: BorderRadius.circular(10)),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          PhosphorIcon(sent ? PhosphorIcons.check(PhosphorIconsStyle.bold) : PhosphorIcons.clock(PhosphorIconsStyle.bold),
              size: 11, color: sent ? const Color(0xFF6D716D) : const Color(0xFF1D3B75)),
          const SizedBox(width: 3),
          Text(label, style: TextStyle(fontSize: 11, fontWeight: FontWeight.w600, color: sent ? const Color(0xFF6D716D) : const Color(0xFF1D3B75))),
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
