import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/core/localization/generated/app_localizations.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:cleer/ui/core/format/naira.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:skeletonizer/skeletonizer.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';

/// Home summary: the amount held sits on the mint hero (the theme colour) with the trust pill; the two tappable
/// counts and the one-line reassurance sit on white below it. Navy is for text only.
class EscrowSummaryCard extends StatelessWidget {
  const EscrowSummaryCard({
    super.key,
    required this.currentlyProtectedAmount,
    required this.trustScore,
    required this.needsActionCount,
    required this.awaitingOtherPartyCount,
    this.isNewAccount = false,
    this.isLoading = false,
    this.hasError = false,
    this.onRetry,
    this.onNeedsActionTap,
    this.onAwaitingTap,
    this.onTrustScoreTap,
    this.levelName,
    this.onWalletTap,
    this.onLevelTap,
  });

  final double currentlyProtectedAmount;
  /// Null while the score is unknown: the pill then reads "Trust –".
  final int? trustScore;
  final int needsActionCount;
  final int awaitingOtherPartyCount;
  final bool isNewAccount;
  final bool isLoading;
  final bool hasError;
  /// Shown with the error, so the figures can be read again without pulling to refresh (a mouse cannot).
  final VoidCallback? onRetry;
  final VoidCallback? onNeedsActionTap;
  final VoidCallback? onAwaitingTap;
  final VoidCallback? onTrustScoreTap;

  /// When set, a second row shows the Cleer Level.
  final String? levelName;

  /// Not shown on the card any more: a "coming soon" wallet beside real figures read like a balance.
  /// The wallet page is still reached from Profile.
  final VoidCallback? onWalletTap;
  final VoidCallback? onLevelTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    const divider = AppColors.border;
    const label = AppColors.grey700;
    const ink = AppColors.secondary;

    Widget stat(String n, String text, Color iconColor, VoidCallback? onTap, PhosphorIconData icon) => Expanded(
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Row(children: [
                PhosphorIcon(icon, size: 18, color: iconColor),
                const Gap(10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(text, style: context.typo.bodySmall.copyWith(color: label, fontSize: 11, height: 1.3)),
                    const Gap(1),
                    Text(n,
                        maxLines: 1,
                        overflow: TextOverflow.ellipsis,
                        style: context.typo.bodyMedium.copyWith(color: ink, fontSize: 15, fontWeight: FontWeight.w600, height: 1.3)),
                  ]),
                ),
                const PhosphorIcon(PhosphorIconsBold.caretRight, size: 12, color: AppColors.grey600),
              ]),
            ),
          ),
        );

    return Skeletonizer(
      enabled: isLoading && !hasError,
      child: Material(
        color: Colors.white,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20), side: const BorderSide(color: AppColors.brandLine)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          Container(
            decoration: const BoxDecoration(gradient: AppColors.heroGradient),
            padding: const EdgeInsets.fromLTRB(16, 18, 16, 18),
            child: OnMint(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(
                  child: Text(l10n.currentlyProtected, style: context.typo.bodySmall.copyWith(color: AppColors.onHeroSoft, fontSize: 13, fontWeight: FontWeight.w500, height: 1.3)),
                ),
                _TrustPill(label: isNewAccount ? tr.newAccount : tr.trust(trustScore == null ? '–' : '$trustScore'), onTap: onTrustScoreTap),
              ]),
              const Gap(6),
              if (hasError) ...[
                Text(l10n.pleaseCheckYourInternetConnectionAndTryAgain, style: context.typo.bodySmall.copyWith(color: AppColors.onHeroSoft)),
                if (onRetry != null)
                  TextButton(
                    onPressed: onRetry,
                    style: TextButton.styleFrom(foregroundColor: AppColors.onHero, padding: EdgeInsets.zero),
                    child: Text(tr.tryAgain),
                  ),
              ] else
                FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(naira(currentlyProtectedAmount),
                      style: context.typo.headlineMedium
                          .copyWith(color: AppColors.onHero, fontSize: 36, fontWeight: FontWeight.w600, letterSpacing: -1.08, height: 1.1)),
                ),
            ])),
          ),
          if (!hasError)
            DecoratedBox(
              decoration: const BoxDecoration(border: Border(top: BorderSide(color: divider))),
              child: IntrinsicHeight(
                child: Row(children: [
                  stat('$needsActionCount', tr.needsYourActionTitle, AppColors.brandDeep, onNeedsActionTap, PhosphorIconsFill.bellRinging),
                  const VerticalDivider(width: 1, thickness: 1, color: divider),
                  stat('$awaitingOtherPartyCount', tr.awaitingOthers, AppColors.amberStrong, onAwaitingTap, PhosphorIconsFill.hourglassMedium),
                ]),
              ),
            ),
          if (!hasError && levelName != null)
            DecoratedBox(
              decoration: const BoxDecoration(border: Border(top: BorderSide(color: divider))),
              child: Row(children: [stat(levelName!, tr.cleerLevel, AppColors.brandDeep, onLevelTap, PhosphorIconsFill.medal)]),
            ),
          Container(
            decoration: const BoxDecoration(color: AppColors.surfaceMuted, border: Border(top: BorderSide(color: divider))),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Row(children: [
              const PhosphorIcon(PhosphorIconsFill.lockSimple, size: 11, color: AppColors.success),
              const Gap(6),
              Expanded(
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  alignment: Alignment.centerLeft,
                  child: Text(tr.heldInEscrowUntilYouApprove, style: context.typo.bodySmall.copyWith(color: label, fontSize: 11, height: 1.3)),
                ),
              ),
            ]),
          ),
        ]),
      ),
    );
  }
}

class _TrustPill extends StatelessWidget {
  const _TrustPill({required this.label, this.onTap});
  final String label;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: AppColors.onHeroTile,
        shape: const StadiumBorder(),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              PhosphorIcon(PhosphorIconsFill.sealCheck, size: 12, color: AppColors.onHero),
              const Gap(5),
              Text(label, style: context.typo.bodySmall.copyWith(color: AppColors.onHero, fontSize: 12, fontWeight: FontWeight.w600, height: 1.3)),
            ]),
          ),
        ),
      );
}
