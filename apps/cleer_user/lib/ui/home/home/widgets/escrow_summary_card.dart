import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/core/localization/generated/app_localizations.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:intl/intl.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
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
  /// Null while the score is unknown: the pill then reads "Trust –".
  final int? trustScore;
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
    const divider = Color(0x24C2CBDE);

    const label = Color(0xFFA3B1CC);
    Widget stat(String n, String text, Color numColor, Color iconColor, VoidCallback? onTap, PhosphorIconData icon) => Expanded(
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
                        style: context.typo.bodyMedium.copyWith(color: numColor, fontSize: 15, fontWeight: FontWeight.w600, height: 1.3)),
                  ]),
                ),
                const PhosphorIcon(PhosphorIconsBold.caretRight, size: 12, color: Color(0xFF6A82A9)),
              ]),
            ),
          ),
        );

    return Skeletonizer(
      enabled: isLoading && !hasError,
      child: DecoratedBox(
        decoration: BoxDecoration(
          borderRadius: BorderRadius.circular(20),
          boxShadow: const [BoxShadow(color: Color(0x99030551), offset: Offset(0, 18), blurRadius: 36, spreadRadius: -20)],
        ),
        child: Material(
          color: const Color(0xFF030551),
          clipBehavior: Clip.antiAlias,
          borderRadius: BorderRadius.circular(20),
          child: Stack(children: [
            const Positioned(
              right: -60,
              top: -70,
              width: 220,
              height: 220,
              child: IgnorePointer(
                child: DecoratedBox(
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    gradient: RadialGradient(colors: [Color(0x3862AFFF), Color(0x0062AFFF)]),
                  ),
                ),
              ),
            ),
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
              Padding(
                padding: const EdgeInsets.fromLTRB(16, 18, 16, 16),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Row(children: [
                    Expanded(
                      child: Text(l10n.currentlyProtected, style: context.typo.bodySmall.copyWith(color: label, fontSize: 13, height: 1.3)),
                    ),
                    _TrustPill(label: isNewAccount ? tr.newAccount : tr.trust(trustScore == null ? '–' : '$trustScore'), onTap: onTrustScoreTap),
                  ]),
                  const Gap(6),
                  if (hasError)
                    Text(l10n.pleaseCheckYourInternetConnectionAndTryAgain,
                        style: context.typo.bodySmall.copyWith(color: context.color.blue200))
                  else
                    FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text('${l10n.nairaSign}${NumberFormat('#,##0').format(currentlyProtectedAmount)}',
                          style: context.typo.headlineMedium.copyWith(
                              color: const Color(0xFFFAFAFA), fontSize: 36, fontWeight: FontWeight.w600, letterSpacing: -1.08, height: 1.1)),
                    ),
                ]),
              ),
              if (!hasError)
                DecoratedBox(
                  decoration: BoxDecoration(border: Border(top: BorderSide(color: divider))),
                  child: IntrinsicHeight(
                    child: Row(children: [
                      stat('$needsActionCount', tr.needYourAction, const Color(0xFF60E491), const Color(0xFF60E491), onNeedsActionTap,
                          PhosphorIconsFill.bellRinging),
                      const VerticalDivider(width: 1, thickness: 1, color: divider),
                      stat('$awaitingOtherPartyCount', tr.awaitingOthers, const Color(0xFFC0DFFF), const Color(0xFF62AFFF), onAwaitingTap,
                          PhosphorIconsFill.hourglassMedium),
                    ]),
                  ),
                ),
              if (!hasError && levelName != null)
                DecoratedBox(
                  decoration: BoxDecoration(border: Border(top: BorderSide(color: divider))),
                  child: IntrinsicHeight(
                    child: Row(children: [
                      stat(tr.comingSoonTitle, tr.cleerWallet, const Color(0xFFEBDBC7), const Color(0xFF60E491), onWalletTap,
                          PhosphorIconsFill.wallet),
                      const VerticalDivider(width: 1, thickness: 1, color: divider),
                      stat(levelName!, tr.cleerLevel, const Color(0xFFFAFAFA), const Color(0xFFE5E6E5), onLevelTap, PhosphorIconsFill.medal),
                    ]),
                  ),
                ),
              Container(
                color: const Color(0x40000010),
                padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 10),
                child: Row(children: [
                  const PhosphorIcon(PhosphorIconsFill.lockSimple, size: 11, color: Color(0xFF60E491)),
                  const Gap(6),
                  Expanded(
                    child: FittedBox(
                      fit: BoxFit.scaleDown,
                      alignment: Alignment.centerLeft,
                      child: Text(tr.heldInEscrowUntilYouApprove,
                          style: context.typo.bodySmall.copyWith(color: const Color(0xFF8799BB), fontSize: 11, height: 1.3)),
                    ),
                  ),
                ]),
              ),
            ]),
          ]),
        ),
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
              PhosphorIcon(PhosphorIconsFill.sealCheck, size: 12, color: const Color(0xFF80EAA8)),
              const Gap(5),
              Text(label, style: context.typo.bodySmall.copyWith(color: const Color(0xFF80EAA8), fontSize: 12, fontWeight: FontWeight.w500, height: 1.3)),
            ]),
          ),
        ),
      );
}
