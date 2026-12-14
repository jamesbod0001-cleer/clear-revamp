import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer_core/models/v5/v5_models.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';

enum SetupStep { picture, area, product, share }

/// The steps a new shop still has to do, in the order they help most.
List<SetupStep> setupStepsLeft({required Storefront store, required int listingCount, required bool shared}) => [
      if ((store.logoKey ?? '').isEmpty) SetupStep.picture,
      if ((store.city ?? '').trim().isEmpty) SetupStep.area,
      if (listingCount == 0) SetupStep.product,
      if (!shared) SetupStep.share,
    ];

/// "Finish setting up your shop": the four things that make a new shop look real and get found. Each row opens its
/// page. The card is gone once all four are done.
class SetupChecklist extends StatelessWidget {
  const SetupChecklist({super.key, required this.store, required this.listingCount, required this.shared, required this.onStep});
  final Storefront store;
  final int listingCount;
  final bool shared;
  final void Function(SetupStep step) onStep;

  @override
  Widget build(BuildContext context) {
    final left = setupStepsLeft(store: store, listingCount: listingCount, shared: shared);
    if (left.isEmpty) return const SizedBox.shrink();
    const total = 4;
    final done = total - left.length;
    return KitCard(
      key: const Key('setup-checklist'),
      padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [
          Expanded(child: Text(tr.setupTitle, style: context.typo.titleSmall)),
          Text(tr.setupProgress(done, total), style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
        ]),
        const Gap(8),
        ClipRRect(
          borderRadius: BorderRadius.circular(4),
          child: LinearProgressIndicator(value: done / total, minHeight: 6, color: AppColors.brandDeep, backgroundColor: AppColors.brandTint),
        ),
        const Gap(4),
        for (final step in SetupStep.values)
          _Row(
            key: ValueKey('setup-${step.name}'),
            label: switch (step) {
              SetupStep.picture => tr.setupPicture,
              SetupStep.area => tr.setupArea,
              SetupStep.product => tr.setupProduct,
              SetupStep.share => tr.setupShare,
            },
            done: !left.contains(step),
            onTap: () => onStep(step),
          ),
      ]),
    );
  }
}

class _Row extends StatelessWidget {
  const _Row({super.key, required this.label, required this.done, required this.onTap});
  final String label;
  final bool done;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: done ? null : onTap,
        borderRadius: BorderRadius.circular(10),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 9),
          child: Row(children: [
            PhosphorIcon(done ? PhosphorIconsFill.checkCircle : PhosphorIconsRegular.circle, size: 20, color: done ? AppColors.brandDeep : AppColors.grey600),
            const Gap(10),
            Expanded(
              child: Text(label, style: context.typo.bodyMedium.copyWith(color: done ? AppColors.grey600 : null, decoration: done ? TextDecoration.lineThrough : null)),
            ),
            if (!done) PhosphorIcon(PhosphorIconsBold.caretRight, size: 14, color: AppColors.grey600),
          ]),
        ),
      );
}
