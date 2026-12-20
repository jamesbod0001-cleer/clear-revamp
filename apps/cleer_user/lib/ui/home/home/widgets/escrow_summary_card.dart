import 'package:cleer/ui/trust/trust_band_ui.dart';
import 'package:cleer_core/config/trust_bands.dart';
import 'package:cleer/domain/policies/home_deal_summary.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/core/localization/generated/app_localizations.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:cleer/ui/core/format/naira.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:skeletonizer/skeletonizer.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';

/// Home summary. The hero carries what the user paid that is still held, with the trust pill, the line saying how
/// many deals it covers, and a strip for money held for them as a seller. Below it on white: the two tappable counts,
/// the open deals by stage, the level beside how much of the account limit is used, and the one-line reassurance.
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
    this.paidDealCount = 0,
    this.comingToYouAmount = 0,
    this.onComingToYouTap,
    this.stageCounts = const {},
    this.onStageTap,
    this.onAllDealsTap,
    this.limitUsedFraction,
    this.limitUsedLabel,
    this.onLimitTap,
    this.amountsHidden = false,
    this.onAmountsToggle,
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

  /// How many deals [currentlyProtectedAmount] is spread over. Above zero, the hero says so in one line.
  final int paidDealCount;

  /// Money held for deals the user is selling in. Above zero, the hero shows it on its own strip.
  final double comingToYouAmount;
  final VoidCallback? onComingToYouTap;

  /// Open deals by stage. With at least one open deal the card shows all four stages, so the row never jumps about.
  final Map<HomeDealStage, int> stageCounts;
  final ValueChanged<HomeDealStage>? onStageTap;
  final VoidCallback? onAllDealsTap;

  /// Share of the account limit already used, 0 to 1. Null while the limit is unknown: the tile is then left out.
  final double? limitUsedFraction;

  /// Read out for the limit bar, such as "₦708,000 of ₦1,000,000".
  final String? limitUsedLabel;

  /// "Hide amounts on Home" is on and the eye has not been tapped: every amount on the card reads as dots.
  final bool amountsHidden;

  /// Set only while "Hide amounts on Home" is on: the eye that shows or hides them.
  final VoidCallback? onAmountsToggle;
  final VoidCallback? onLimitTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    // The whole card is navy (prototype v2): its lines, labels and figures are the on-hero colours.
    const divider = AppColors.onHeroFaint;
    const label = AppColors.onHeroSoft;
    const ink = AppColors.onHero;
    final openDeals = stageCounts.values.fold(0, (total, count) => total + count);
    final limitUsed = limitUsedFraction?.clamp(0.0, 1.0).toDouble();

    Widget stagePill(HomeDealStage stage, String text, Color bg, Color fg) => Expanded(
          child: Material(
            color: bg,
            borderRadius: BorderRadius.circular(10),
            clipBehavior: Clip.antiAlias,
            child: InkWell(
              key: ValueKey('home-stage-${stage.name}'),
              onTap: onStageTap == null ? null : () => onStageTap!(stage),
              child: Padding(
                padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 6),
                child: FittedBox(
                  fit: BoxFit.scaleDown,
                  child: Text(text,
                      maxLines: 1,
                      style: context.typo.bodySmall.copyWith(color: fg, fontSize: 11, fontWeight: FontWeight.w600, height: 1.3)),
                ),
              ),
            ),
          ),
        );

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
                const PhosphorIcon(PhosphorIconsBold.caretRight, size: 12, color: AppColors.onHeroSoft),
              ]),
            ),
          ),
        );

    return Skeletonizer(
      enabled: isLoading && !hasError,
      child: Material(
        color: AppColors.heroBottom,
        elevation: 6,
        shadowColor: AppColors.heroShadow,
        clipBehavior: Clip.antiAlias,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(20)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
          Container(
            decoration: const BoxDecoration(gradient: AppColors.heroGradient),
            padding: const EdgeInsets.fromLTRB(16, 18, 16, 18),
            child: OnMint(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(
                  child: Text(l10n.currentlyProtected, style: context.typo.bodySmall.copyWith(color: AppColors.onHeroSoft, fontSize: 13, fontWeight: FontWeight.w500, height: 1.3)),
                ),
                _TrustPill(
                  // "Trust 82 · Excellent": the band's word and icon go with the number (the colour alone never says it).
                  label: isNewAccount
                      ? tr.newAccount
                      : trustScore == null
                          ? tr.trust('–')
                          : tr.xtraTrustPill('$trustScore', trustBandLook(TrustBands.of(trustScore)).label),
                  icon: isNewAccount || trustScore == null ? PhosphorIconsFill.sealCheck : trustBandLook(TrustBands.of(trustScore)).icon,
                  onTap: onTrustScoreTap),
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
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    Text(amountsHidden ? tr.amountHidden : naira(currentlyProtectedAmount),
                        key: const ValueKey('home-held-amount'),
                        style: context.typo.headlineMedium
                            .copyWith(color: AppColors.onHero, fontSize: 36, fontWeight: FontWeight.w600, letterSpacing: -1.08, height: 1.1)),
                    if (onAmountsToggle != null) ...[
                      const Gap(4),
                      IconButton(
                        key: const ValueKey('home-amounts-eye'),
                        onPressed: onAmountsToggle,
                        tooltip: amountsHidden ? tr.showAmounts : tr.hideAmounts,
                        constraints: const BoxConstraints(minWidth: 44, minHeight: 44),
                        icon: PhosphorIcon(amountsHidden ? PhosphorIconsBold.eye : PhosphorIconsBold.eyeSlash, size: 22, color: AppColors.onHero),
                      ),
                    ],
                  ]),
                ),
              if (!hasError && paidDealCount > 0) ...[
                const Gap(4),
                Text(tr.homePaidForDeals(paidDealCount),
                    style: context.typo.bodySmall.copyWith(color: AppColors.onHeroSoft, fontSize: 12, fontWeight: FontWeight.w500, height: 1.4)),
              ],
              if (!hasError && comingToYouAmount > 0) ...[
                const Gap(12),
                Material(
                  color: AppColors.onHeroTile,
                  borderRadius: BorderRadius.circular(12),
                  clipBehavior: Clip.antiAlias,
                  child: InkWell(
                    key: const ValueKey('home-coming-to-you'),
                    onTap: onComingToYouTap,
                    child: Padding(
                      padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
                      child: Row(children: [
                        const PhosphorIcon(PhosphorIconsBold.arrowDownLeft, size: 14, color: AppColors.onHero),
                        const Gap(8),
                        Expanded(
                          child: Text(tr.homeComingToYou,
                              style: context.typo.bodySmall.copyWith(color: AppColors.onHeroSoft, fontSize: 12, fontWeight: FontWeight.w500, height: 1.3)),
                        ),
                        const Gap(8),
                        Text(amountsHidden ? tr.amountHidden : naira(comingToYouAmount),
                            style: context.typo.bodyMedium.copyWith(color: AppColors.onHero, fontSize: 14, fontWeight: FontWeight.w600, height: 1.3)),
                      ]),
                    ),
                  ),
                ),
              ],
            ])),
          ),
          if (!hasError)
            DecoratedBox(
              decoration: const BoxDecoration(border: Border(top: BorderSide(color: divider))),
              child: IntrinsicHeight(
                child: Row(children: [
                  stat('$needsActionCount', tr.needsYourActionTitle, AppColors.primary, onNeedsActionTap, PhosphorIconsFill.bellRinging),
                  const VerticalDivider(width: 1, thickness: 1, color: divider),
                  stat('$awaitingOtherPartyCount', tr.awaitingOthers, AppColors.primaryBlue, onAwaitingTap, PhosphorIconsFill.hourglassMedium),
                ]),
              ),
            ),
          if (!hasError && openDeals > 0)
            DecoratedBox(
              decoration: const BoxDecoration(border: Border(top: BorderSide(color: divider))),
              child: Padding(
                padding: const EdgeInsets.fromLTRB(12, 10, 12, 12),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Padding(
                    padding: const EdgeInsets.fromLTRB(4, 0, 4, 8),
                    child: Row(crossAxisAlignment: CrossAxisAlignment.baseline, textBaseline: TextBaseline.alphabetic, children: [
                      Expanded(
                        child: Text(tr.homeOpenDealsByStage(openDeals),
                            style: context.typo.bodySmall.copyWith(color: label, fontSize: 11, fontWeight: FontWeight.w500, height: 1.3)),
                      ),
                      GestureDetector(
                        key: const ValueKey('home-all-deals'),
                        onTap: onAllDealsTap,
                        child: Text(tr.homeAllDeals,
                            style: context.typo.bodySmall.copyWith(color: AppColors.onHero, fontSize: 11, fontWeight: FontWeight.w600, height: 1.3)),
                      ),
                    ]),
                  ),
                  Row(children: [
                    stagePill(HomeDealStage.agreed, tr.homeStageAgreed(stageCounts[HomeDealStage.agreed] ?? 0), AppColors.amberTint, AppColors.amberText),
                    const Gap(6),
                    stagePill(HomeDealStage.held, tr.homeStageHeld(stageCounts[HomeDealStage.held] ?? 0), AppColors.brandTint, AppColors.secondary),
                    const Gap(6),
                    stagePill(HomeDealStage.toCheck, tr.homeStageToCheck(stageCounts[HomeDealStage.toCheck] ?? 0), AppColors.successLight, AppColors.success),
                    const Gap(6),
                    stagePill(HomeDealStage.dispute, tr.homeStageDispute(stageCounts[HomeDealStage.dispute] ?? 0), AppColors.errorLight, AppColors.error),
                  ]),
                ]),
              ),
            ),
          if (!hasError && (levelName != null || limitUsed != null))
            DecoratedBox(
              decoration: const BoxDecoration(border: Border(top: BorderSide(color: divider))),
              child: IntrinsicHeight(
                child: Row(children: [
                  if (levelName != null) stat(levelName!, tr.cleerLevel, AppColors.primary, onLevelTap, PhosphorIconsFill.medal),
                  if (levelName != null && limitUsed != null) const VerticalDivider(width: 1, thickness: 1, color: divider),
                  if (limitUsed != null)
                    Expanded(
                      child: InkWell(
                        key: const ValueKey('home-limit-used'),
                        onTap: onLimitTap,
                        child: Padding(
                          padding: const EdgeInsets.all(12),
                          child: Row(children: [
                            const PhosphorIcon(PhosphorIconsFill.gauge, size: 18, color: AppColors.primary),
                            const Gap(8),
                            Expanded(
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisAlignment: MainAxisAlignment.center, children: [
                                Text(tr.homeLimitUsed('${(limitUsed * 100).round()}'),
                                    maxLines: 1,
                                    overflow: TextOverflow.ellipsis,
                                    style: context.typo.bodySmall.copyWith(color: label, fontSize: 11, fontWeight: FontWeight.w500, height: 1.3)),
                                const Gap(7),
                                Semantics(
                                  label: limitUsedLabel,
                                  child: ClipRRect(
                                    borderRadius: BorderRadius.circular(5),
                                    child: LinearProgressIndicator(value: limitUsed, minHeight: 5, color: AppColors.primary, backgroundColor: AppColors.onHeroFaint),
                                  ),
                                ),
                              ]),
                            ),
                            if (onLimitTap != null) ...[
                              const Gap(8),
                              const PhosphorIcon(PhosphorIconsBold.caretRight, size: 12, color: AppColors.onHeroSoft),
                            ],
                          ]),
                        ),
                      ),
                    ),
                ]),
              ),
            ),
          Container(
            decoration: const BoxDecoration(color: AppColors.blackA20, border: Border(top: BorderSide(color: divider))),
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
            child: Row(children: [
              const PhosphorIcon(PhosphorIconsFill.lockSimple, size: 11, color: AppColors.primary),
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
  const _TrustPill({required this.label, this.onTap, this.icon = PhosphorIconsFill.sealCheck});
  final String label;
  final IconData icon;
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
              PhosphorIcon(icon, size: 12, color: AppColors.onHero),
              const Gap(5),
              Text(label, style: context.typo.bodySmall.copyWith(color: AppColors.onHero, fontSize: 12, fontWeight: FontWeight.w600, height: 1.3)),
            ]),
          ),
        ),
      );
}
