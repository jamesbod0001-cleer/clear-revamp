import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';

/// Shown while an account must verify its ID before money can move: one opened before ID became mandatory, or
/// ([firstTime]) a new one where ID is required before the first transaction.
class LegacyNinBanner extends StatelessWidget {
  const LegacyNinBanner({super.key, this.firstTime = false});
  final bool firstTime;

  @override
  Widget build(BuildContext context) => Material(
        key: const Key('verify-id-banner'),
        color: AppColors.brandTint,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: AppColors.brandLine)),
        child: InkWell(
          onTap: () => VerifyIdentityRoute().push(context),
          borderRadius: BorderRadius.circular(16),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(color: context.color.primary, borderRadius: BorderRadius.circular(12)),
                child: Center(
                  child: PhosphorIcon(PhosphorIconsFill.identificationCard,
                      size: 20, color: context.color.secondary),
                ),
              ),
              const Gap(12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(firstTime ? tr.verifyIdToStart : tr.verifyYourNinToKeepUsingCleer,
                      style: context.typo.titleSmall.copyWith(color: context.color.secondary)),
                  const Gap(2),
                  Text(firstTime ? tr.verifyIdToStartBody : tr.newRuleForEveryAccount, style: context.typo.bodySmall.copyWith(color: AppColors.grey700)),
                ]),
              ),
              const Gap(8),
              PhosphorIcon(PhosphorIconsBold.caretRight, size: 14, color: AppColors.brandDeep),
            ]),
          ),
        ),
      );
}
