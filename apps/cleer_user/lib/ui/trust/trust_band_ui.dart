import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer_core/config/trust_bands.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';

/// How a Trust Score band is shown: its word, what it means, its colour on white and its tint, and its icon. Colour
/// is never the only sign: the number, the word and the icon go with it everywhere.
class TrustBandLook {
  const TrustBandLook({required this.label, required this.meaning, required this.color, required this.tint, required this.icon});
  final String label, meaning;
  final Color color, tint;
  final IconData icon;
}

TrustBandLook trustBandLook(TrustBand b) => switch (b) {
      TrustBand.excellent => TrustBandLook(label: tr.xtraBandExcellent, meaning: tr.xtraBandExcellentMeaning, color: AppColors.success, tint: AppColors.successLight, icon: PhosphorIconsFill.sealCheck),
      TrustBand.good => TrustBandLook(label: tr.xtraBandGood, meaning: tr.xtraBandGoodMeaning, color: AppColors.brandDeep, tint: AppColors.brandTint, icon: PhosphorIconsFill.shieldCheck),
      TrustBand.building => TrustBandLook(label: tr.xtraBandBuilding, meaning: tr.xtraBandBuildingMeaning, color: AppColors.amberStrong, tint: AppColors.amberTint, icon: PhosphorIconsFill.trendUp),
      TrustBand.atRisk => TrustBandLook(label: tr.xtraBandAtRisk, meaning: tr.xtraBandAtRiskMeaning, color: AppColors.error, tint: AppColors.errorLight, icon: PhosphorIconsFill.warningCircle),
      TrustBand.newAccount => TrustBandLook(label: tr.newAccount, meaning: tr.xtraBandNewMeaning, color: AppColors.grey700, tint: AppColors.surfaceSoft, icon: PhosphorIconsFill.sparkle),
    };

/// "Trust 82 · Excellent" on white, in the band's colour. "New account" in grey when there is no history.
class TrustBandPill extends StatelessWidget {
  const TrustBandPill({super.key, required this.score, this.hasHistory = true, this.onTap, this.compact = false});
  final int? score;
  final bool hasHistory, compact;
  final VoidCallback? onTap;

  @override
  Widget build(BuildContext context) {
    final band = TrustBands.of(score, hasHistory: hasHistory);
    final look = trustBandLook(band);
    final label = band == TrustBand.newAccount ? look.label : compact ? '${score!}' : tr.xtraTrustPill('${score!}', look.label);
    return Material(
      color: look.tint,
      shape: const StadiumBorder(),
      child: InkWell(
        customBorder: const StadiumBorder(),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
          child: Row(mainAxisSize: MainAxisSize.min, children: [
            PhosphorIcon(look.icon, size: 12, color: look.color),
            const Gap(4),
            Text(label, key: ValueKey('trust-band-${band.name}'), style: context.typo.bodySmall.copyWith(fontSize: 12, fontWeight: FontWeight.w600, height: 1.3, color: look.color)),
          ]),
        ),
      ),
    );
  }
}

/// The 0–100 bar with the four bands and a marker at [score].
class TrustBandScale extends StatelessWidget {
  const TrustBandScale({super.key, required this.score});
  final int score;

  @override
  Widget build(BuildContext context) {
    final cuts = [0, TrustBands.building, TrustBands.good, TrustBands.excellent, 100];
    final colors = [AppColors.error, AppColors.amberStrong, AppColors.brandDeep, AppColors.success];
    return LayoutBuilder(builder: (context, c) {
      final w = c.maxWidth;
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        SizedBox(
          height: 18,
          child: Stack(clipBehavior: Clip.none, children: [
            Positioned(
              left: (w * score.clamp(0, 100) / 100 - 6).clamp(0, w - 12).toDouble(),
              top: 0,
              child: PhosphorIcon(PhosphorIconsFill.caretDown, size: 12, color: trustBandLook(TrustBands.of(score)).color),
            ),
          ]),
        ),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: Row(children: [
            for (var i = 0; i < 4; i++) Expanded(flex: cuts[i + 1] - cuts[i], child: Container(height: 8, color: colors[i])),
          ]),
        ),
        const Gap(4),
        SizedBox(
          height: 14,
          child: Stack(children: [
            for (final cut in cuts)
              Positioned(
                left: (w * cut / 100 - 8).clamp(0, w - 18).toDouble(),
                child: Text('$cut', style: context.typo.labelSmall.copyWith(fontSize: 10, color: AppColors.grey600)),
              ),
          ]),
        ),
      ]);
    });
  }
}

/// The four bands with their ranges and what each means, the current one ringed.
class TrustBandsLegend extends StatelessWidget {
  const TrustBandsLegend({super.key, this.current});
  final TrustBand? current;

  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        for (final b in const [TrustBand.excellent, TrustBand.good, TrustBand.building, TrustBand.atRisk]) ...[
          Builder(builder: (context) {
            final look = trustBandLook(b);
            final (from, to) = TrustBands.range(b)!;
            return Container(
              key: ValueKey('band-row-${b.name}'),
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: look.tint,
                borderRadius: BorderRadius.circular(14),
                border: Border.all(color: b == current ? look.color : Colors.transparent, width: 1.5),
              ),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                PhosphorIcon(look.icon, size: 20, color: look.color),
                const Gap(10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(tr.xtraBandRange(look.label, '$from', '$to'), style: context.typo.bodyMedium.copyWith(fontWeight: FontWeight.w700, color: look.color)),
                    const Gap(2),
                    Text(look.meaning, style: context.typo.bodySmall.copyWith(height: 1.4, color: AppColors.grey800)),
                  ]),
                ),
              ]),
            );
          }),
        ],
      ]);
}
