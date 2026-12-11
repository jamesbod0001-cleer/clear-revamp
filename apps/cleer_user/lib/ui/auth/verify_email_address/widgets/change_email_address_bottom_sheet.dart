import 'package:cleer_core/utils/validators/validators.dart';
import 'package:cleer/ui/core/localization/generated/app_localizations.dart';
import 'package:cleer_ui/themes/dimensions.dart';
import 'package:cleer_ui/themes/theme_utils.dart';
import 'package:cleer_ui/widgets/bottom_sheets/custom_bottom_sheet.dart';
import 'package:cleer_ui/widgets/buttons/primary_button.dart';
import 'package:cleer_ui/widgets/custom_text_form_field.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class ChangeEmailAddressBottomSheet extends HookConsumerWidget {
  const ChangeEmailAddressBottomSheet({super.key, required this.saveChanges});

  final Function(String newEmail) saveChanges;

  static Future<void> show(
    BuildContext context, {
    required Function(String newEmail) saveChanges,
  }) => CustomBottomSheet.show<void>(
    context: context,
    scrollable: true,
    isDismissible: true,
    child: ChangeEmailAddressBottomSheet(saveChanges: saveChanges),
  );

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;

    final newEmailAddressController = useTextEditingController();
    useListenable(newEmailAddressController);

    return Column(
      mainAxisSize: .min,
      crossAxisAlignment: .start,
      children: [
        Text(l10n.changeEmailAddress, style: context.typo.headlineSmall),
        Gap(Dimens.spacing.sp24),
        CustomTextFormField(
          controller: newEmailAddressController,
          textInputType: TextInputType.emailAddress,
          labelText: l10n.enterNewEmailAddress,
        ),
        Gap(Dimens.spacing.sp24),
        PrimaryButton(
          onPressed: newEmailAddressController.text.trim().isValidEmailRequired
              ? () => saveChanges(newEmailAddressController.text.trim())
              : null,
          child: Text(l10n.saveChanges),
        ),
        Gap(Dimens.spacing.sp20),
      ],
    );
  }
}
