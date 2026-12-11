import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer_ui/themes/dimensions.dart';
import 'package:cleer_ui/themes/theme_utils.dart';
import 'package:cleer_ui/widgets/bottom_sheets/custom_bottom_sheet.dart';
import 'package:cleer_ui/widgets/buttons/primary_button.dart';
import 'package:cleer_ui/widgets/status_circle_icon.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';

/// Asks before saying no to a deal someone sent. Returns the reason typed ('' if none) when confirmed, null otherwise.
/// [offer] is a buyer's offer being turned down by the seller; otherwise a seller's request turned down by the buyer.
class DeclineAgreementBottomSheet extends HookWidget {
  const DeclineAgreementBottomSheet({super.key, required this.offer, required this.name});

  final bool offer;
  final String name;

  static Future<String?> show(BuildContext context, {required bool offer, required String name}) => CustomBottomSheet.show<String?>(
        context: context,
        scrollable: true,
        isDismissible: true,
        child: DeclineAgreementBottomSheet(offer: offer, name: name),
      );

  @override
  Widget build(BuildContext context) {
    final reason = useTextEditingController();
    return Column(
      mainAxisSize: .min,
      children: [
        StatusCircleIcon(type: .error),
        Gap(Dimens.spacing.sp32),
        Text(offer ? tr.declineOfferTitle : tr.declineRequestTitle, style: context.typo.headlineSmall, textAlign: .center),
        Gap(Dimens.spacing.sp12),
        Text(
          offer ? tr.declineOfferBody(name) : tr.declineRequestBody(name),
          style: context.typo.bodyMedium.copyWith(color: context.color.grey600),
          textAlign: .center,
        ),
        Gap(Dimens.spacing.sp16),
        TextField(
          controller: reason,
          maxLength: 300,
          maxLines: 2,
          minLines: 1,
          decoration: InputDecoration(labelText: tr.declineReasonLabel, hintText: tr.declineReasonHint(name)),
        ),
        Gap(Dimens.spacing.sp16),
        PrimaryButton.error(
          onPressed: () => Navigator.of(context).pop(reason.text.trim()),
          child: Text(offer ? tr.declineOfferButton : tr.declineRequestButton),
        ),
        Gap(Dimens.spacing.sp12),
        TextButton(
          style: TextButton.styleFrom(foregroundColor: context.color.secondary),
          onPressed: () => Navigator.of(context).pop(),
          child: Text(tr.declineKeepIt),
        ),
        Gap(Dimens.spacing.sp20),
      ],
    );
  }
}
