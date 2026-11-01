import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/core/localization/generated/app_localizations.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:intl/intl.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:skeletonizer/skeletonizer.dart';

/// Home hero (gap 09). Deep blue card: protected amount, trust pill,
/// two tappable stat columns and a reassurance footer.
/// Uses literal spacing only — no tokens that may not exist in Dimens.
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
    this.onNeedsActionTap,
    this.onAwaitingTap,
    this.onTrustScoreTap,
    this.levelName,
    this.onWalletTap,
    this.onLevelTap,
  });

  final double currentlyProtectedAmount;
  final int trustScore;
  final int needsActionCount;
  final int awaitingOtherPartyCount;
  final bool isNewAccount;
  final bool isLoading;
  final bool hasError;
  final VoidCallback? onNeedsActionTap;
  final VoidCallback? onAwaitingTap;
  final VoidCallback? onTrustScoreTap;

  /// When set, a second row shows Cleer Wallet (coming soon) and Cleer Level.
  final String? levelName;
  final VoidCallback? onWalletTap;
  final VoidCallback? onLevelTap;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final divider = context.color.blue200.withValues(alpha: .14);

    Widget stat(String n, String label, Color numColor, VoidCallback? onTap, PhosphorIconData icon) => Expanded(
          child: InkWell(
            onTap: onTap,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 12),
              child: Row(children: [
                PhosphorIcon(icon, size: 18, color: context.color.blue300),
                const Gap(10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(label, style: context.typo.bodySmall.copyWith(color: context.color.blue300, fontSize: 11)),
                    Text(n, style: context.typo.titleSmall.copyWith(color: numColor)),
                  ]),
                ),
                PhosphorIcon(PhosphorIcons.caretRight(PhosphorIconsStyle.bold), size: 13, color: context.color.blue500),
              ]),
            ),
          ),
        );

    return Skeletonizer(
      enabled: isLoading && !hasError,
      child: Material(
        color: context.color.secondary,
        clipBehavior: Clip.antiAlias,
        borderRadius: BorderRadius.circular(20),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Padding(
            padding: const EdgeInsets.fromLTRB(20, 20, 20, 18),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text(l10n.currentlyProtected, style: context.typo.bodySmall.copyWith(color: context.color.blue300))),
                _TrustPill(label: isNewAccount ? tr.newAccount : tr.trust('${trustScore}'), onTap: onTrustScoreTap),
              ]),
              const Gap(6),
              if (hasError)
                Text(l10n.pleaseCheckYourInternetConnectionAndTryAgain,
                    style: context.typo.bodySmall.copyWith(color: context.color.blue200))
              else
                Text('${l10n.nairaSign}${NumberFormat('#,##0').format(currentlyProtectedAmount)}',
                    style: context.typo.headlineMedium.copyWith(color: context.color.background, fontSize: 36)),
            ]),
          ),
          if (!hasError)
            DecoratedBox(
              decoration: BoxDecoration(border: Border(top: BorderSide(color: divider))),
              child: IntrinsicHeight(
                child: Row(children: [
                  stat('$needsActionCount', tr.needYourAction, context.color.primary, onNeedsActionTap,
                      PhosphorIcons.bellRinging(PhosphorIconsStyle.fill)),
                  VerticalDivider(width: 1, color: divider),
                  stat('$awaitingOtherPartyCount', tr.awaitingOthers, context.color.primaryBlueLight, onAwaitingTap,
                      PhosphorIcons.hourglassMedium(PhosphorIconsStyle.fill)),
                ]),
              ),
            ),
          if (!hasError && levelName != null)
            DecoratedBox(
              decoration: BoxDecoration(border: Border(top: BorderSide(color: divider))),
              child: IntrinsicHeight(
                child: Row(children: [
                  stat(tr.comingSoonTitle, tr.cleerWallet, AppColors.warningLight, onWalletTap,
                      PhosphorIcons.wallet(PhosphorIconsStyle.fill)),
                  VerticalDivider(width: 1, color: divider),
                  stat(levelName!, tr.cleerLevel, context.color.background, onLevelTap,
                      PhosphorIcons.medal(PhosphorIconsStyle.fill)),
                ]),
              ),
            ),
          Container(
            color: Colors.black.withValues(alpha: .25),
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 10),
            child: Row(children: [
              PhosphorIcon(PhosphorIcons.lockSimple(PhosphorIconsStyle.fill), size: 12, color: context.color.primary),
              const Gap(6),
              Expanded(
                child: Text(tr.heldInEscrowUntilYouApprove,
                    style: context.typo.bodySmall.copyWith(color: context.color.blue400, fontSize: 11)),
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
        color: context.color.primary.withValues(alpha: .12),
        shape: StadiumBorder(side: BorderSide(color: context.color.primary.withValues(alpha: .25))),
        child: InkWell(
          customBorder: const StadiumBorder(),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
            child: Row(mainAxisSize: MainAxisSize.min, children: [
              PhosphorIcon(PhosphorIcons.sealCheck(PhosphorIconsStyle.fill), size: 13, color: context.color.green400),
              const Gap(5),
              Text(label, style: context.typo.bodySmall.copyWith(color: context.color.green400)),
            ]),
          ),
        ),
      );
}
