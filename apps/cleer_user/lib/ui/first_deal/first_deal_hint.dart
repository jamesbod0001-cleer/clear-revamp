import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/ui/agreements/create_agreement/state/create_agreement_state.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// What a first-timer is told on each step of making a deal: what this step is for, and what happens to the money.
/// Null for a step that needs no words (paying, and the pages after the deal is made, which say it themselves).
({String title, String body})? firstDealHint(CreateAgreementStep step, {required bool buyer}) => switch (step) {
      CreateAgreementStep.setup => (title: tr.firstHintSetupTitle, body: buyer ? tr.firstHintSetupBuyer : tr.firstHintSetupSeller),
      CreateAgreementStep.additionalDetails => (title: tr.firstHintDetailsTitle, body: buyer ? tr.firstHintDetailsBuyer : tr.firstHintDetailsSeller),
      CreateAgreementStep.review => (title: tr.firstHintReviewTitle, body: buyer ? tr.firstHintReviewBuyer : tr.firstHintReviewSeller),
      _ => null,
    };

/// The guide for someone's first deal, inside the steps of making it: one short card at the top of each step.
/// It replaces the separate step-by-step page, which repeated what the deal page already shows. Shown only to
/// someone who has not finished a deal yet, and never in the preview.
class FirstDealHintCard extends ConsumerWidget {
  const FirstDealHintCard({super.key, required this.step, required this.buyer});
  final CreateAgreementStep step;
  final bool buyer;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (ref.watch(guestModeProvider)) return const SizedBox.shrink();
    // The server's count of finished deals. Unknown (still loading, or it failed) shows nothing.
    if (ref.watch(storefrontEligibilityProvider).value?.completedCount != 0) return const SizedBox.shrink();
    final hint = firstDealHint(step, buyer: buyer);
    if (hint == null) return const SizedBox.shrink();
    return Container(
      key: const Key('firstDealHint'),
      margin: const EdgeInsets.fromLTRB(18, 4, 18, 8),
      padding: const EdgeInsets.all(12),
      decoration: BoxDecoration(color: AppColors.brandTint, borderRadius: BorderRadius.circular(12), border: Border.all(color: AppColors.brandLine)),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const Padding(padding: EdgeInsets.only(top: 1), child: PhosphorIcon(PhosphorIconsDuotone.lightbulb, size: 18, color: AppColors.secondary)),
        const Gap(10),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(hint.title, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, height: 1.3, color: AppColors.secondary)),
            const Gap(2),
            Text(hint.body, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w400, height: 1.4, color: AppColors.grey800)),
          ]),
        ),
      ]),
    );
  }
}
