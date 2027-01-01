import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/core/widgets/deferred_screen.dart';
import 'package:cleer/ui/first_deal/first_deal_screens.dart' deferred as screens;
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';

/// A row that opens another page: an icon tile, a title, a line under it and a chevron.
class FirstDealLinkRow extends StatelessWidget {
  const FirstDealLinkRow({super.key, required this.icon, required this.title, required this.subtitle, required this.onTap});
  final IconData icon;
  final String title, subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(12),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(
            children: [
              KitIconBox(icon, size: 38),
              const Gap(12),
              Expanded(
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(title, style: context.typo.labelMedium.copyWith(fontSize: 14, height: 1.3, fontWeight: FontWeight.w600, color: AppColors.grey1000)),
                    Text(subtitle, style: context.typo.bodySmall.copyWith(fontSize: 12, height: 1.4, fontWeight: FontWeight.w400, color: AppColors.grey600)),
                  ],
                ),
              ),
              const Gap(8),
              const PhosphorIcon(PhosphorIconsBold.caretRight, size: 14, color: AppColors.grey500),
            ],
          ),
        ),
      );
}

/// On Home for someone with no deals yet: one tap to the guided first deal.
class FirstDealCard extends StatelessWidget {
  const FirstDealCard({super.key, this.firstName});
  final String? firstName;

  @override
  Widget build(BuildContext context) => KitCard(
        padding: EdgeInsets.zero,
        child: FirstDealLinkRow(
          key: const Key('home-first-deal'),
          icon: PhosphorIconsDuotone.listChecks,
          title: tr.firstStepByStep,
          subtitle: tr.firstStepByStepSub,
          // The guided first deal is its own file on the web, fetched on this tap (DeferredScreen shows progress).
          onTap: () => Navigator.of(context).push<void>(MaterialPageRoute<void>(
            builder: (_) => DeferredScreen(load: screens.loadLibrary, builder: () => screens.FirstDealWelcomeScreen(firstName: firstName)),
          )),
        ),
      );
}


/// Home's "How it works" link: the page is with the first-deal screens, fetched on the web when tapped.
void openHowItWorks(BuildContext context) => Navigator.of(context).push<void>(MaterialPageRoute<void>(
      builder: (_) => DeferredScreen(load: screens.loadLibrary, builder: () => screens.HowItWorksScreen()),
    ));
