import 'package:cleer/config/assets.gen.dart';
import 'package:cleer_core/models/payout_destination/payout_destination.dart';
import 'package:cleer/ui/core/localization/generated/app_localizations.dart';
import 'package:cleer_ui/themes/dimensions.dart';
import 'package:cleer_ui/themes/theme_utils.dart';
import 'package:cleer/ui/profile/payout_destination/widgets/add_bank_account_bottom_sheet.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';

enum _AddAccountType { button, card }

class AddBankAccountTrigger extends StatelessWidget {
  const AddBankAccountTrigger.button({super.key, this.onResult})
    : _type = _AddAccountType.button;

  const AddBankAccountTrigger.card({super.key, this.onResult})
    : _type = _AddAccountType.card;

  final _AddAccountType _type;
  final ValueChanged<PayoutDestination>? onResult;

  @override
  Widget build(BuildContext context) {
    return switch (_type) {
      _AddAccountType.button => _AddBankAccountButton(
        onTap: () => _handleTap(context),
      ),
      _AddAccountType.card => _AddBankAccountCard(
        onTap: () => _handleTap(context),
      ),
    };
  }

  Future<void> _handleTap(BuildContext context) async {
    final result = await AddBankAccountBottomSheet.show(context);
    if (result != null && onResult != null) {
      onResult!(result);
    }
  }
}

class _AddBankAccountCard extends StatelessWidget {
  const _AddBankAccountCard({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return InkWell(
      onTap: onTap,
      child: Container(
        padding: .all(Dimens.padding.p8),
        decoration: BoxDecoration(
          color: context.color.grayComponent,
          borderRadius: BorderRadius.circular(Dimens.radius.r8),
          border: Border.all(color: context.color.outline),
        ),
        child: Column(
          mainAxisSize: .min,
          children: [
            Gap(9.5),
            Assets.images.bank.image(
              width: Dimens.size.s23,
              height: Dimens.size.s23,
            ),
            Gap(Dimens.spacing.sp8),
            IgnorePointer(child: _AddBankAccountButton(onTap: onTap)),
            Gap(9.5),
          ],
        ),
      ),
    );
  }
}

class _AddBankAccountButton extends StatelessWidget {
  const _AddBankAccountButton({required this.onTap});
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    return TextButton(
      style: TextButton.styleFrom(
        backgroundColor: context.color.transparent,
        foregroundColor: AppColors.brandDeep,
        minimumSize: Size(0, 0),
        padding: EdgeInsets.zero,
        tapTargetSize: MaterialTapTargetSize.shrinkWrap,
      ),
      onPressed: onTap,
      child: Row(
        mainAxisSize: .min,
        children: [
          PhosphorIcon(
            PhosphorIconsRegular.plus,
            size: Dimens.size.s16,
            color: AppColors.brandDeep,
          ),
          Gap(Dimens.spacing.sp5),
          Text(
            AppLocalizations.of(context)!.addBankAccount,
            style: context.typo.bodyLink.copyWith(
              color: AppColors.brandDeep,
              decorationColor: AppColors.brandDeep,
            ),
          ),
        ],
      ),
    );
  }
}
