import 'package:cleer/ui/core/widgets/share_text.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/agreements/create_agreement/models/agreement_type.dart';
import 'package:cleer/ui/agreements/create_agreement/view_model/create_agreement_view_model.dart';
import 'package:cleer/ui/core/localization/generated/app_localizations.dart';
import 'package:cleer_ui/themes/dimensions.dart';
import 'package:cleer/ui/core/format/naira.dart';
import 'package:cleer_ui/themes/theme_utils.dart';
import 'package:cleer_ui/widgets/buttons/primary_button.dart';
import 'package:cleer_ui/widgets/status_circle_icon.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:gap/gap.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';

class FundsSecuredStep extends ConsumerWidget {
  const FundsSecuredStep({super.key, required this.type});
  final AgreementType type;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;

    final state = ref.watch(createAgreementViewModelProvider(type));
    final agreement = state.value!.agreement!;
    final amount = NumberFormat('#,##0.00').format(agreement.amount);

    return CustomScrollView(
      slivers: [
        SliverPadding(
          padding: Dimens.mobile.edgeInsetsScreenHorizontal,
          sliver: SliverList(
            delegate: SliverChildListDelegate([
              Gap(Dimens.spacing.sp24),
              Align(
                alignment: .centerRight,
                child: IconButton(
                  style: IconButton.styleFrom(
                    padding: .zero,
                    tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                    minimumSize: Size.zero,
                  ),
                  onPressed: () {
                    context.pop();
                  },
                  icon: const PhosphorIcon(PhosphorIconsBold.x, color: AppColors.grey700),
                ),
              ),
              Gap(Dimens.spacing.sp24),
              const Center(child: StatusCircleIcon(type: .secured)),
              Gap(Dimens.spacing.sp24),
              Text(
                tr.paymentHeldTitle,
                style: context.typo.headlineSmall.copyWith(color: AppColors.secondary),
                textAlign: .center,
              ),
              Gap(Dimens.spacing.sp8),
              Text(
                naira(agreement.amount),
                style: context.typo.headlineMedium.copyWith(color: AppColors.secondary),
                textAlign: .center,
              ),
              Gap(Dimens.spacing.sp8),
              Text(
                tr.fundsSecuredShareLine,
                style: context.typo.bodyMedium.copyWith(color: AppColors.grey700),
                textAlign: .center,
              ),
              Gap(Dimens.spacing.sp24),
              Container(
                padding: const EdgeInsets.only(left: 14),
                decoration: BoxDecoration(
                  color: Colors.white,
                  borderRadius: BorderRadius.circular(Dimens.radius.r12),
                  border: Border.all(color: AppColors.border),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        agreement.shareLink,
                        style: context.typo.labelMedium.copyWith(color: AppColors.grey1000),
                        overflow: .ellipsis,
                      ),
                    ),
                    IconButton(
                      tooltip: l10n.copyLink,
                      onPressed: () async {
                        await Clipboard.setData(ClipboardData(text: agreement.shareLink));
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(l10n.linkCopied)));
                        }
                      },
                      icon: const PhosphorIcon(PhosphorIconsRegular.copySimple, size: 20, color: AppColors.brandDeep),
                    ),
                  ],
                ),
              ),
            ]),
          ),
        ),
        SliverFillRemaining(
          hasScrollBody: false,
          child: Padding(
            padding: Dimens.mobile.edgeInsetsScreenHorizontal.copyWith(
              bottom: MediaQuery.of(context).padding.bottom,
            ),
            child: Column(
              mainAxisAlignment: .end,
              children: [
                Gap(Dimens.spacing.sp30),
                PrimaryButton(
                  onPressed: () async {
                    await shareText(context, tr.heyIVeSecuredOurAgreement(l10n.nairaSign, amount, agreement.shareLink));
                  },
                  child: Text(tr.shareLinkPlain),
                ),
                if (agreement.id case final id?)
                  TextButton(
                    onPressed: () => AgreementDetailsRoute(
                      id: id,
                      $extra: agreement,
                    ).go(context),
                    child: Text(tr.viewDeal),
                  ),
                Gap(Dimens.spacing.sp20),
              ],
            ),
          ),
        ),
      ],
    );
  }
}
