import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/l10n/generated/ui_localizations.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

/// Gap 07 — badge is now tappable ([onTap] opens TrustScoreExplainerSheet)
/// and has an [onDark] variant for the new hero card.
class TrustScoreBadge extends StatelessWidget {
  const TrustScoreBadge({super.key, required this.score, this.onTap, this.onDark = false});

  final int score;
  final VoidCallback? onTap;
  final bool onDark;

  @override
  Widget build(BuildContext context) {
    final l10n = UiLocalizations.of(context)!;
    final bg = onDark ? context.color.primary.withValues(alpha: .14) : context.color.successLight;
    final fg = onDark ? context.color.primary : context.color.success;

    final pill = Material(
      color: bg,
      borderRadius: BorderRadius.circular(Dimens.radius.r20),
      child: InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(Dimens.radius.r20),
        child: Padding(
          padding: EdgeInsets.symmetric(horizontal: Dimens.padding.p8, vertical: Dimens.padding.p4),
          child: Row(
            mainAxisSize: MainAxisSize.min,
            children: [
              PhosphorIcon(PhosphorIcons.shootingStar(PhosphorIconsStyle.duotone), color: fg, size: Dimens.size.s16),
              Gap(Dimens.spacing.sp4),
              Text('$score', style: context.typo.bodySmall.copyWith(color: fg, letterSpacing: 0, height: 1.5)),
              if (onTap != null) ...[
                Gap(Dimens.spacing.sp4),
                PhosphorIcon(PhosphorIcons.info(PhosphorIconsStyle.bold), color: fg.withValues(alpha: .7), size: 12),
              ],
            ],
          ),
        ),
      ),
    );

    if (onDark) return Semantics(button: onTap != null, label: '${l10n.trustScore} $score', child: pill);

    return Row(
      mainAxisSize: MainAxisSize.min,
      children: [
        Text('${l10n.trustScore}:', style: context.typo.bodySmall.copyWith(color: context.color.grey600)),
        Gap(Dimens.spacing.sp4),
        pill,
      ],
    );
  }
}
