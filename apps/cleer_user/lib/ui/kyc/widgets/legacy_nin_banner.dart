import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

/// Shown to accounts opened before NIN became mandatory.
class LegacyNinBanner extends StatelessWidget {
  const LegacyNinBanner({super.key});

  @override
  Widget build(BuildContext context) => Material(
        color: context.color.secondary,
        borderRadius: BorderRadius.circular(16),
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
                  child: PhosphorIcon(PhosphorIcons.identificationCard(PhosphorIconsStyle.fill),
                      size: 20, color: context.color.secondary),
                ),
              ),
              const Gap(12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(tr.verifyYourNinToKeepUsingCleer,
                      style: context.typo.titleSmall.copyWith(color: context.color.background)),
                  const Gap(2),
                  Text(tr.newRuleForEveryAccount, style: context.typo.bodySmall.copyWith(color: context.color.blue200)),
                ]),
              ),
              const Gap(8),
              PhosphorIcon(PhosphorIcons.caretRight(PhosphorIconsStyle.bold), size: 14, color: context.color.blue300),
            ]),
          ),
        ),
      );
}
