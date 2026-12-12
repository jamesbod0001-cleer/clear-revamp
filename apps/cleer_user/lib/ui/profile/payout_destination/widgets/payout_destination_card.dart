import 'package:cleer/config/assets.gen.dart';
import 'package:cleer_core/models/payout_destination/payout_destination.dart';
import 'package:cleer/ui/core/localization/generated/app_localizations.dart';
import 'package:cleer_ui/themes/dimensions.dart';
import 'package:cleer_ui/themes/theme.dart';
import 'package:cleer_ui/themes/theme_utils.dart';
import 'package:cleer/ui/profile/payout_destination/widgets/remove_bank_account_bottom_sheet.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';

class PayoutDestinationCard extends StatelessWidget {
  const PayoutDestinationCard({
    super.key,
    required this.payoutDestination,
    this.action,
    this.showRemove = true,
    this.isMain = false,
    this.onMakeMain,
  });
  final PayoutDestination payoutDestination;
  final Widget? action;
  final bool showRemove;

  /// This is the seller's main bank: where sales from their links, shop and pay code are paid.
  final bool isMain;

  /// Offered on the seller's other banks, on the page where banks are managed.
  final VoidCallback? onMakeMain;

  @override
  Widget build(BuildContext context) {
    return Container(
      decoration: BoxDecoration(
        color: context.color.grayComponent,
        borderRadius: BorderRadius.circular(Dimens.radius.r8),
        border: Border.all(color: context.color.outline),
      ),
      padding: .all(Dimens.padding.p8),
      child: IntrinsicHeight(
        child: Row(
          children: [
            Assets.images.bank.image(
              width: Dimens.size.s32,
              height: Dimens.size.s32,
            ),
            Gap(Dimens.spacing.sp8),

            Expanded(
              child: Column(
                crossAxisAlignment: .start,
                spacing: Dimens.spacing.sp4,
                children: [
                  Text(
                    payoutDestination.accountName,
                    style: context.typo.bodyMedium.copyWith(
                      fontWeight: AppFontWeights.regular,
                      color: context.color.grey800,
                    ),
                  ),
                  Text(
                    payoutDestination.accountNumber,
                    style: context.typo.bodyMedium.copyWith(
                      color: context.color.grey800,
                    ),
                  ),
                  Text(
                    payoutDestination.bankName,
                    style: context.typo.bodyMedium.copyWith(
                      fontWeight: AppFontWeights.regular,
                      color: context.color.grey600,
                    ),
                  ),
                ],
              ),
            ),

            Column(
              mainAxisAlignment: .spaceBetween,
              crossAxisAlignment: .end,
              children: [
                if (isMain)
                  Container(
                    key: const Key('mainBank'),
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                    decoration: BoxDecoration(color: context.color.primaryBlue.withValues(alpha: 0.15), borderRadius: .circular(Dimens.radius.r8)),
                    child: Text(AppLocalizations.of(context)!.mainBank, style: context.typo.bodySmall.copyWith(color: context.color.grey800)),
                  )
                else if (onMakeMain != null)
                  GestureDetector(
                    key: const Key('makeMainBank'),
                    onTap: onMakeMain,
                    child: Text(AppLocalizations.of(context)!.makeMainBank, style: context.typo.bodyLink),
                  )
                else
                  const SizedBox.shrink(),
                ?action,
                if (action == null && showRemove)
                  GestureDetector(
                    key: const Key('removeBank'),
                    onTap: () => RemoveBankAccountBottomSheet.show(
                      context,
                      payoutDestination,
                    ),
                    child: Text(
                      AppLocalizations.of(context)!.remove,
                      style: context.typo.bodyLink.copyWith(
                        color: context.color.error,
                        decorationColor: context.color.error,
                      ),
                    ),
                  ),
              ],
            ),
          ],
        ),
      ),
    );
  }
}
