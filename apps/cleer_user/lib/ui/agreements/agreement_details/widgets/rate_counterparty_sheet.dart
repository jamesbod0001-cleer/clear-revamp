import 'package:cleer/domain/providers/api/live_sync_provider.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer_api/cleer_api.dart' show growthRepositoryProvider;
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/ui/agreements/extensions/agreement_ui_extensions.dart';
import 'package:cleer/ui/core/format/naira.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/referrals/widgets/invite_next_seller_screen.dart';
import 'package:cleer/ui/core/localization/generated/app_localizations.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/widgets/bottom_sheets/custom_bottom_sheet.dart';
import 'package:cleer_ui/widgets/buttons/primary_button.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';

final completedDealRatingProvider = FutureProvider.autoDispose.family<Map<String, dynamic>, String>((ref, id) async {
  // The other person's rating arrives later; both show once it does.
  rereadOnChange(ref, agreementId: id);
  final user = ref.watch(userProfileProvider).value;
  if (user == null) return const {};
  final result = await runGrowth(ref.watch(growthRepositoryProvider), 'completedDealRatingStatus', {'agreementId': id});
  return Map<String, dynamic>.from(result as Map);
});
class RateCounterpartySheet extends HookConsumerWidget {
  const RateCounterpartySheet({super.key, required this.agreement, this.initialStars = 0, this.initialTags = const []});
  final Agreement agreement;
  final int initialStars;
  final List<String> initialTags;

  static Future<void> show(BuildContext context, {required Agreement agreement, int initialStars = 0, List<String> initialTags = const []}) =>
      CustomBottomSheet.show(context: context, scrollable: true, child: RateCounterpartySheet(agreement: agreement, initialStars: initialStars, initialTags: initialTags));

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final user = ref.watch(userProfileProvider).value;

    final stars = useState(initialStars);
    final tags = useState(initialTags.toSet());
    final labels = {
      'ON_TIME': l10n.dealRatingOnTime,
      'AS_DESCRIBED': l10n.dealRatingAsDescribed,
      'GOOD_COMMUNICATION': l10n.dealRatingCommunication,
      // Only a seller rates how the other person paid.
      if (agreement.isReceivedBy(user)) 'PAID_PROMPTLY': l10n.dealRatingPaidPromptly,
    };
    final submitting = useState(false);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        StatusCircleIcon(type: .success),
        Gap(Dimens.spacing.sp20),
        Text(l10n.fundsReleased, style: context.typo.headlineSmall),
        Gap(Dimens.spacing.sp8),
        Text(l10n.howWasTradingWith(agreement.counterpartyName(user)),
            textAlign: TextAlign.center, style: context.typo.bodyMedium.copyWith(color: context.color.grey800)),
        Gap(Dimens.spacing.sp16),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (var i = 1; i <= 5; i++)
              IconButton(
                onPressed: () => stars.value = i,
                icon: PhosphorIcon(
                  (i <= stars.value ? PhosphorIconsFill.star : PhosphorIconsRegular.star),
                  color: i <= stars.value ? AppColors.amberBright : context.color.grey300,
                  size: 32,
                ),
              ),
          ],
        ),
        Wrap(spacing: 6, children: [
          for (final entry in labels.entries)
            FilterChip(
              label: Text(entry.value),
              selected: tags.value.contains(entry.key),
              onSelected: submitting.value ? null : (selected) {
                final next = {...tags.value};
                if (selected) {
                  next.add(entry.key);
                } else {
                  next.remove(entry.key);
                }
                tags.value = next;
              },
            ),
        ]),
        Text(l10n.ratingsHeldUntilBoth, style: context.typo.bodySmall.copyWith(color: context.color.grey600)),
        Gap(Dimens.spacing.sp24),
        PrimaryButton(
          onPressed: stars.value == 0 || submitting.value
              ? null
              : () async {
                  submitting.value = true;
                  try {
                    await runGrowth(ref.read(growthRepositoryProvider), 'submitRating', {
                      'agreementId': agreement.id,
                      'stars': stars.value,
                      'tags': tags.value.where(labels.containsKey).toList(),
                      if (initialStars > 0) 'edit': true,
                    });
                  } catch (e) {
                    submitting.value = false;
                    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(e))));
                    return;
                  }
                  if (context.mounted) {
                    ref.invalidate(completedDealRatingProvider(agreement.id!));
                    context.pop();
                  }
                },
          child: Text(l10n.submit),
        ),
        Gap(Dimens.spacing.sp8),
        TextButton(onPressed: () => context.pop(), child: Text(l10n.skip)),
        // Prototype v2 `done`: a buyer who just finished a deal is asked to bring their next seller to Cleer.
        if (initialStars == 0 && agreement.isSentBy(user))
          TextButton.icon(
            key: const Key('rate-invite-next'),
            onPressed: () {
              final nav = Navigator.of(context);
              final released = tr.dhxInvReleased(naira(agreement.amount), agreement.counterpartyName(user));
              context.pop();
              nav.push(MaterialPageRoute<void>(builder: (_) => InviteNextSellerScreen(released: released)));
            },
            icon: const PhosphorIcon(PhosphorIconsBold.usersThree, size: 16),
            label: Text(tr.dhxInvCta(naira(CleerRules.referralReward))),
          ),
        Gap(Dimens.spacing.sp16),
      ],
    );
  }
}
