import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/agreements/create_agreement/models/agreement_type.dart';
import 'package:cleer/ui/agreements/create_agreement/view_model/create_agreement_view_model.dart';
import 'package:cleer/ui/core/localization/generated/app_localizations.dart';
import 'package:cleer_ui/themes/dimensions.dart';
import 'package:cleer_ui/themes/theme.dart';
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
import 'package:share_plus/share_plus.dart';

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
              Gap(Dimens.spacing.sp35),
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
                  icon: PhosphorIcon(
                    PhosphorIconsBold.x,
                    color: context.color.grey800,
                  ),
                ),
              ),
              Gap(Dimens.spacing.sp24),
              StatusCircleIcon(type: .secured),
              Gap(Dimens.spacing.sp24),
              Text(
                l10n.fundsSecured,
                style: context.typo.headlineSmall,
                textAlign: .center,
              ),
              Gap(Dimens.spacing.sp12),
              Text(
                '${l10n.nairaSign}$amount',
                style: context.typo.headlineMedium,
                textAlign: .center,
              ),
              Gap(Dimens.spacing.sp12),
              Text(
                l10n.shareThisLinkWithTheRecipientToAcceptTheAgreementFundsWillBeReleasedOnlyWhenYouConfirm,
                style: context.typo.bodyMedium.copyWith(
                  color: context.color.grey600,
                ),
                textAlign: .center,
              ),
              Gap(Dimens.spacing.sp30),
              Text(
                l10n.shareLink,
                style: context.typo.bodyMedium.copyWith(
                  fontWeight: AppFontWeights.regular,
                  color: context.color.grey600,
                ),
              ),
              Gap(Dimens.spacing.sp4),
              Container(
                padding: .fromLTRB(
                  Dimens.padding.p12,
                  Dimens.padding.p8,
                  Dimens.padding.p8,
                  Dimens.padding.p7,
                ),
                decoration: BoxDecoration(
                  color: context.color.grayComponent,
                  borderRadius: BorderRadius.circular(Dimens.radius.r12),
                  border: .all(color: context.color.outline),
                ),
                child: Row(
                  children: [
                    Expanded(
                      child: Text(
                        agreement.shareLink,
                        style: context.typo.labelMedium.copyWith(
                          color: context.color.grey800,
                        ),
                        overflow: .ellipsis,
                      ),
                    ),
                    Gap(Dimens.spacing.sp2),
                    FilledButton(
                      style: FilledButton.styleFrom(
                        backgroundColor: Color(
                          0xFF99D2AE,
                        ).withValues(alpha: .20),
                        padding: .symmetric(
                          horizontal: Dimens.padding.p10,
                          vertical: Dimens.padding.p6,
                        ),
                        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
                        minimumSize: .zero,
                      ),
                      onPressed: () async {
                        await Clipboard.setData(
                          ClipboardData(text: agreement.shareLink),
                        );
                        if (context.mounted) {
                          ScaffoldMessenger.of(context).showSnackBar(
                            SnackBar(content: Text(l10n.linkCopied)),
                          );
                        }
                      },
                      child: Row(
                        mainAxisSize: .min,
                        children: [
                          PhosphorIcon(
                            PhosphorIconsFill.copySimple,
                            color: context.color.green900,
                            size: Dimens.size.s16,
                          ),
                          Gap(Dimens.spacing.sp4),
                          Text(
                            l10n.copy,
                            style: context.typo.bodyMedium.copyWith(
                              color: context.color.green900,
                            ),
                          ),
                        ],
                      ),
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
                    await SharePlus.instance.share(
                      ShareParams(
                        text:
                            tr.heyIVeSecuredOurAgreement(l10n.nairaSign, amount, agreement.shareLink),
                      ),
                    );
                  },
                  child: Text(l10n.shareLink),
                ),
                if (agreement.id case final id?)
                  OutlinedButton(
                    onPressed: () => AgreementDetailsRoute(
                      id: id,
                      $extra: agreement,
                    ).go(context),
                    child: Text(l10n.viewAgreement),
                  ),
                TextButton(
                  onPressed: () => HomeRoute().go(context),
                  child: Text(l10n.home),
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
