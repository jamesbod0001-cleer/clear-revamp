import 'dart:async';

import 'package:cleer/ui/agreements/extensions/agreement_ui_extensions.dart';
import 'package:cleer/ui/core/localization/generated/app_localizations.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:intl/intl.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';

/// Gap 03 — surfaces Agreement.releaseEligibleAt (already driven by the
/// evaluate-deadlines function) as a live countdown.
class AutoReleaseCountdown extends HookWidget {
  const AutoReleaseCountdown({super.key, required this.agreement, this.onDark = true});

  final Agreement agreement;
  final bool onDark;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final now = useState(DateTime.now());
    useEffect(() {
      final t = Timer.periodic(const Duration(seconds: 1), (_) => now.value = DateTime.now());
      return t.cancel;
    }, const []);

    final left = agreement.autoReleaseRemaining(now.value);
    if (left == null) return const SizedBox.shrink();

    final h = left.inHours;
    final m = left.inMinutes.remainder(60).toString().padLeft(2, '0');
    final s = left.inSeconds.remainder(60).toString().padLeft(2, '0');
    final urgent = left.inHours < 6;

    final fg = onDark ? context.color.white : context.color.grey800;
    final accent = onDark
        ? (urgent ? context.color.warningLight : context.color.primary)
        : (urgent ? context.color.warning : context.color.success);
    final deadline = agreement.releaseEligibleAt!.toLocal();
    final locale = Localizations.localeOf(context).toString();
    final deadlineText = DateFormat.MMMd(locale).add_jm().format(deadline);

    return Container(
      padding: EdgeInsets.symmetric(horizontal: Dimens.padding.p12, vertical: Dimens.padding.p8),
      decoration: BoxDecoration(
        color: onDark ? context.color.white.withValues(alpha: .08) : context.color.white,
        borderRadius: BorderRadius.circular(Dimens.radius.r8),
      ),
      child: Row(
        children: [
          PhosphorIcon(PhosphorIconsDuotone.timer, color: accent, size: Dimens.size.s20),
          Gap(Dimens.spacing.sp8),
          Expanded(
            child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(l10n.autoReleaseIn, style: context.typo.bodySmall.copyWith(color: fg)),
                Text(deadlineText, style: context.typo.bodySmall.copyWith(color: fg)),
              ],
            ),
          ),
          Text(
            '${h}h ${m}m ${s}s',
            style: context.typo.titleSmall.copyWith(
              color: accent,
              fontFeatures: const [FontFeature.tabularFigures()],
            ),
          ),
        ],
      ),
    );
  }
}
