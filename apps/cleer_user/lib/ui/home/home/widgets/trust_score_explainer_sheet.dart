import 'package:cleer/ui/core/localization/generated/app_localizations.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/widgets/bottom_sheets/custom_bottom_sheet.dart';
import 'package:cleer_ui/widgets/buttons/primary_button.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:go_router/go_router.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer/ui/trust/score_history_screen.dart';

class TrustScoreFactors {
  const TrustScoreFactors({
    required this.score,
    required this.completedAgreements,
    this.onTimeReleaseRate,
    required this.disputesLost,
    required this.isPhoneVerified,
    required this.isEmailVerified,
  });
  final int score;
  final int completedAgreements;
  /// 0..1, or null where it isn't measured: the row is then left out instead of showing a made-up figure.
  final double? onTimeReleaseRate;
  final int disputesLost;
  final bool isPhoneVerified;
  final bool isEmailVerified;
}

/// Gap 07 — explains what the number means and how to raise it.
class TrustScoreExplainerSheet extends StatelessWidget {
  const TrustScoreExplainerSheet({super.key, required this.factors, this.onVerifyEmail});

  final TrustScoreFactors factors;
  final VoidCallback? onVerifyEmail;

  static Future<void> show(BuildContext context, {required TrustScoreFactors factors, VoidCallback? onVerifyEmail}) =>
      CustomBottomSheet.show(
        context: context,
        child: TrustScoreExplainerSheet(factors: factors, onVerifyEmail: onVerifyEmail),
      );

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    Widget row(PhosphorIconData icon, String k, String v) => Padding(
          padding: EdgeInsets.symmetric(vertical: Dimens.padding.p12),
          child: Row(children: [
            PhosphorIcon(icon, color: context.color.success, size: Dimens.size.s20),
            Gap(Dimens.spacing.sp12),
            Expanded(child: Text(k, style: context.typo.bodyMedium)),
            Text(v, style: context.typo.titleSmall),
          ]),
        );

    return Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Row(children: [
          Container(
            width: 64,
            height: 64,
            alignment: Alignment.center,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              color: context.color.successLight,
              border: Border.all(color: context.color.green200, width: 2),
            ),
            child: Text(factors.score < 0 ? '–' : '${factors.score}', style: context.typo.headlineSmall.copyWith(color: context.color.success)),
          ),
          Gap(Dimens.spacing.sp16),
          Expanded(child: Text(l10n.yourTrustScore, style: context.typo.titleLarge)),
        ]),
        Gap(Dimens.spacing.sp16),
        Text(l10n.trustScoreExplainer,
            style: context.typo.bodyMedium.copyWith(color: context.color.grey800, fontWeight: AppFontWeights.regular)),
        Gap(Dimens.spacing.sp8),
        row(PhosphorIconsDuotone.handshake, l10n.successfulAgreements, '${factors.completedAgreements}'),
        Divider(height: 1, color: context.color.outline),
        if (factors.onTimeReleaseRate case final rate?) ...[
          row(PhosphorIconsDuotone.timer, l10n.releasedOnTime, '${(rate * 100).round()}%'),
          Divider(height: 1, color: context.color.outline),
        ],
        row(PhosphorIconsDuotone.flag, l10n.disputesLost, '${factors.disputesLost}'),
        Divider(height: 1, color: context.color.outline),
        row(PhosphorIconsDuotone.identificationCard, l10n.emailVerified,
            factors.isEmailVerified ? l10n.yes : l10n.no),
        Gap(Dimens.spacing.sp16),
        if (!factors.isEmailVerified && onVerifyEmail != null) ...[
          PrimaryButton(onPressed: () { context.pop(); onVerifyEmail!(); }, child: Text(l10n.verifyEmailToBoostScore)),
          Gap(Dimens.spacing.sp8),
        ],
        TextButton(
          onPressed: () {
            final navigator = Navigator.of(context);
            navigator.pop();
            navigator.push(MaterialPageRoute(builder: (_) => const ScoreHistoryScreen()));
          },
          child: Text(l10n.scoreHistory),
        ),
        TextButton(onPressed: () => context.pop(), child: Text(l10n.gotIt)),
        Gap(Dimens.spacing.sp16),
      ],
    );
  }
}
