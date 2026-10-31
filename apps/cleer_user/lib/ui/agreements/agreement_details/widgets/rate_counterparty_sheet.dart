import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer_api/cleer_api.dart' show growthRepositoryProvider;
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/ui/agreements/extensions/agreement_ui_extensions.dart';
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
import 'package:phosphor_flutter/phosphor_flutter.dart';

/// Gap 10 — post-release rating. Persists via the proposed Rating model
/// (amplify/data/models/rating.ts). Wire [submitRating] to your repository.
class RateCounterpartySheet extends HookConsumerWidget {
  const RateCounterpartySheet({super.key, required this.agreement});
  final Agreement agreement;

  static Future<void> show(BuildContext context, {required Agreement agreement}) =>
      CustomBottomSheet.show(context: context, child: RateCounterpartySheet(agreement: agreement));

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final user = ref.watch(userProfileProvider).value;
    final other = agreement.counterparty(user);
    final stars = useState(0);
    final submitting = useState(false);

    return Column(
      mainAxisSize: MainAxisSize.min,
      children: [
        StatusCircleIcon(type: .success),
        Gap(Dimens.spacing.sp20),
        Text(l10n.fundsReleased, style: context.typo.headlineSmall),
        Gap(Dimens.spacing.sp8),
        Text(l10n.howWasTradingWith(other?.firstName ?? ''),
            textAlign: TextAlign.center, style: context.typo.bodyMedium.copyWith(color: context.color.grey800)),
        Gap(Dimens.spacing.sp16),
        Row(
          mainAxisAlignment: MainAxisAlignment.center,
          children: [
            for (var i = 1; i <= 5; i++)
              IconButton(
                onPressed: () => stars.value = i,
                icon: PhosphorIcon(
                  PhosphorIcons.star(i <= stars.value ? PhosphorIconsStyle.fill : PhosphorIconsStyle.regular),
                  color: i <= stars.value ? AppColors.amberBright : context.color.grey300,
                  size: 32,
                ),
              ),
          ],
        ),
        Text(l10n.ratingsFeedTrustScores, style: context.typo.bodySmall.copyWith(color: context.color.grey600)),
        Gap(Dimens.spacing.sp24),
        PrimaryButton(
          onPressed: stars.value == 0 || submitting.value
              ? null
              : () async {
                  submitting.value = true;
                  try {
                    await runGrowth(ref.read(growthRepositoryProvider), 'submitRating', {'agreementId': agreement.id, 'stars': stars.value});
                  } catch (e) {
                    submitting.value = false;
                    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(e))));
                    return;
                  }
                  submitting.value = false;
                  if (context.mounted) context.pop();
                },
          child: Text(l10n.submit),
        ),
        Gap(Dimens.spacing.sp8),
        TextButton(onPressed: () => context.pop(), child: Text(l10n.skip)),
        Gap(Dimens.spacing.sp16),
      ],
    );
  }
}
