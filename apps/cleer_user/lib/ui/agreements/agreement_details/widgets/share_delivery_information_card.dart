import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer/ui/kyc/widgets/verify_identity_screen.dart' show XFileImage;

import 'package:cleer/ui/agreements/agreement_details/view_model/share_delivery_information_view_model.dart';
import 'package:cleer/ui/agreements/agreement_details/widgets/emphasized_action_card.dart';
import 'package:cleer/ui/core/localization/generated/app_localizations.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/widgets/buttons/primary_button.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';

class ShareDeliveryInformationCard extends HookConsumerWidget {
  const ShareDeliveryInformationCard({super.key, required this.agreement});
  final Agreement agreement;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    int limit = 4;

    final state = ref.watch(
      shareDeliveryInformationViewModelProvider(agreement.id!),
    );
    final viewModel = ref.read(
      shareDeliveryInformationViewModelProvider(agreement.id!).notifier,
    );
    final evidenceImages = state.requireValue.formData.evidenceImages;

    final TextEditingController driverPhoneNumberController =
        useTextEditingController();
    final TextEditingController deliveryInformationController =
        useTextEditingController();
    final arrangedBy = useState<DeliveryDetailArrangedBy?>(null);

    final pickAndProcessEvidenceImagesCommand =
        viewModel.pickAndProcessEvidenceImages;
    useEffect(() {
      void listener() {
        if (pickAndProcessEvidenceImagesCommand.errors.value != null) {
          debugPrint(
            "Command Error: ${pickAndProcessEvidenceImagesCommand.errors.value?.error}",
          );
        }
      }

      pickAndProcessEvidenceImagesCommand.errors.addListener(listener);
      return () =>
          pickAndProcessEvidenceImagesCommand.errors.removeListener(listener);
    }, [pickAndProcessEvidenceImagesCommand]);

    return Form(
      onChanged: () {
        viewModel.onFormChanged(
          state.value!.formData.copyWith(
            driverPhoneNumber: driverPhoneNumberController.text,
            deliveryInformation: deliveryInformationController.text,
            arrangedBy: arrangedBy.value,
          ),
        );
      },
      child: EmphasizedActionCard(
        child: Column(
          crossAxisAlignment: .start,
          children: [
            Text(
              l10n.pkgShareTitle,
              style: context.typo.titleSmall.copyWith(
                color: AppColors.grey1000,
              ),
            ),
            Gap(Dimens.spacing.sp4),
            Text(
              l10n.pkgShareHelp,
              style: context.typo.bodySmall.copyWith(
                color: AppColors.grey700,
              ),
            ),
            Gap(Dimens.spacing.sp24),
            if (state.isLoading)
              Padding(
                padding: EdgeInsets.symmetric(vertical: Dimens.padding.p20),
                child: const Center(child: CircularProgressIndicator(color: AppColors.brandDeep)),
              )
            else
              Column(
                crossAxisAlignment: .start,
                children: [
                  PhoneNumberTextFormField(
                    controller: driverPhoneNumberController,
                    labelText: l10n.pkgRiderPhone,
                  ),
                  Gap(Dimens.spacing.sp20),
                  CustomTextAreaFormField(
                    controller: deliveryInformationController,
                    label: Column(
                      mainAxisSize: .min,
                      crossAxisAlignment: .start,
                      children: [
                        Text(
                          l10n.pkgDeliveryDetails,
                          style: context.typo.bodyMedium.copyWith(
                            color: AppColors.grey1000,
                          ),
                        ),
                        Gap(Dimens.spacing.sp4),
                        Text(
                          l10n.pkgDeliveryDetailsHelp,
                          style: context.typo.bodySmall.copyWith(
                            color: AppColors.grey700,
                          ),
                        ),
                      ],
                    ),
                    footer: ValueListenableBuilder(
                      valueListenable:
                          pickAndProcessEvidenceImagesCommand.isRunning,
                      builder: (context, bool isRunning, child) {
                        return Padding(
                          padding: EdgeInsets.only(
                            left: Dimens.padding.p8,
                            bottom: Dimens.padding.p8,
                            right: Dimens.padding.p8,
                          ),
                          child: Column(
                            crossAxisAlignment: .start,
                            mainAxisAlignment: .end,
                            children: [
                              Wrap(
                                runSpacing: Dimens.spacing.sp8,
                                crossAxisAlignment: .end,
                                children: [
                                  if (evidenceImages.length < limit)
                                    Padding(
                                      padding: EdgeInsets.only(
                                        right: Dimens.padding.p24,
                                      ),
                                      child: Material(
                                        clipBehavior: .antiAlias,
                                        color: AppColors.brandTint,
                                        shape: const StadiumBorder(
                                          side: BorderSide(color: AppColors.blue200),
                                        ),
                                        child: InkWell(
                                          onTap: !isRunning
                                              ? () =>
                                                    pickAndProcessEvidenceImagesCommand
                                                        .run(limit)
                                              : null,
                                          child: Padding(
                                            padding: .symmetric(
                                              horizontal: Dimens.padding.p8,
                                              vertical: Dimens.padding.p4,
                                            ),
                                            child: Row(
                                              mainAxisSize: .min,
                                              children: [
                                                PhosphorIcon(
                                                  PhosphorIconsBold.plus,
                                                  color: AppColors.secondary,
                                                  size: Dimens.size.s16,
                                                ),
                                                Gap(Dimens.spacing.sp4),
                                                Text(
                                                  l10n.pkgAttachPhoto,
                                                  style: context.typo.bodySmall
                                                      .copyWith(
                                                        color: AppColors.secondary,
                                                      ),
                                                ),
                                              ],
                                            ),
                                          ),
                                        ),
                                      ),
                                    ),

                                  ...List.generate(evidenceImages.length, (
                                    int index,
                                  ) {
                                    final image = evidenceImages.elementAt(
                                      index,
                                    );
                                    return Row(
                                      mainAxisSize: .min,
                                      children: [
                                        Stack(
                                          clipBehavior: Clip.none,
                                          children: [
                                            Container(
                                              width: 32,
                                              height: 32,
                                              clipBehavior: Clip.antiAlias,
                                              decoration: BoxDecoration(
                                                color: AppColors.surfaceMuted,
                                                borderRadius:
                                                    BorderRadius.circular(
                                                      Dimens.radius.r8,
                                                    ),
                                              ),
                                              child: Image(
                                                image: XFileImage(image.file),
                                                fit: BoxFit.cover,
                                              ),
                                            ),
                                            if (!isRunning) ...[
                                              Positioned(
                                                top: -7,
                                                right: -7,
                                                child: PhosphorIcon(
                                                  PhosphorIconsFill.circle,
                                                  color:
                                                      context.color.background,
                                                  size: Dimens.size.s24,
                                                ),
                                              ),
                                              Positioned(
                                                top: -7,
                                                right: -7,
                                                child: GestureDetector(
                                                  onTap: () => viewModel
                                                      .removeImage(index),
                                                  child: PhosphorIcon(
                                                    PhosphorIconsFill.xCircle,
                                                    color: context.color.error,
                                                    size: Dimens.size.s24,
                                                  ),
                                                ),
                                              ),
                                            ],
                                          ],
                                        ),
                                        if (evidenceImages.length !=
                                            (index + 1))
                                          Gap(Dimens.spacing.sp8),
                                      ],
                                    );
                                  }),
                                ],
                              ),
                              if (isRunning) ...[
                                Gap(Dimens.spacing.sp2),
                                LinearProgressIndicator(
                                  borderRadius: .circular(Dimens.radius.r100),
                                  minHeight: Dimens.size.s2,
                                ),
                              ],
                            ],
                          ),
                        );
                      },
                    ),
                  ),
                  Gap(Dimens.spacing.sp20),
                  Text(
                    l10n.deliveryArrangedBy,
                    style: context.typo.bodyMedium.copyWith(
                      color: AppColors.grey1000,
                    ),
                  ),
                  Gap(Dimens.spacing.sp4),
                  Row(
                    children: [
                      Row(
                        children: [
                          SizedBox.square(
                            dimension: Dimens.size.s24,
                            child: Checkbox(
                              tristate: false,
                              side: BorderSide(
                                color: AppColors.grey600,
                                width: Dimens.size.s2,
                              ),
                              materialTapTargetSize: .shrinkWrap,
                              visualDensity: .compact,
                              value: arrangedBy.value == .vendor,
                              onChanged: (isSelected) {
                                arrangedBy.value = isSelected == true
                                    ? .vendor
                                    : null;
                                viewModel.onFormChanged(
                                  state.value!.formData.copyWith(
                                    arrangedBy: isSelected == true
                                        ? .vendor
                                        : null,
                                  ),
                                );
                              },
                            ),
                          ),
                          Gap(Dimens.spacing.sp4),
                          Text(
                            l10n.me,
                            style: context.typo.bodySmall.copyWith(
                              color: AppColors.grey800,
                            ),
                          ),
                        ],
                      ),
                      Gap(Dimens.spacing.sp32),
                      Row(
                        children: [
                          SizedBox.square(
                            dimension: Dimens.size.s24,
                            child: Checkbox(
                              tristate: false,
                              side: BorderSide(
                                color: AppColors.grey600,
                                width: Dimens.size.s2,
                              ),
                              materialTapTargetSize: .shrinkWrap,
                              visualDensity: .compact,
                              value: arrangedBy.value == .buyer,
                              onChanged: (isSelected) {
                                arrangedBy.value = isSelected == true
                                    ? .buyer
                                    : null;
                                viewModel.onFormChanged(
                                  state.value!.formData.copyWith(
                                    arrangedBy: isSelected == true
                                        ? .buyer
                                        : null,
                                  ),
                                );
                              },
                            ),
                          ),
                          Gap(Dimens.spacing.sp4),
                          Text(
                            l10n.pkgTheBuyer,
                            style: context.typo.bodySmall.copyWith(
                              color: AppColors.grey800,
                            ),
                          ),
                        ],
                      ),
                    ],
                  ),
                  Gap(Dimens.spacing.sp24),
                  Row(
                    children: [
                      Expanded(
                        flex: 245,
                        child: ValueListenableBuilder(
                          valueListenable:
                              pickAndProcessEvidenceImagesCommand.isRunning,
                          builder: (context, bool isRunning, child) {
                            return PrimaryButton(
                              onPressed:
                                  state.requireValue.formData.isValid &&
                                      !isRunning
                                  ? () => viewModel.shareDeliveryDetails()
                                  : null,
                              child: Text(l10n.pkgShareButton),
                            );
                          },
                        ),
                      ),
                      Gap(Dimens.spacing.sp12),
                      Expanded(
                        flex: 68,
                        // A plain outlined button: the old picture button was drawn for a navy card.
                        child: SizedBox(
                          height: Dimens.mobile.buttonMinimumSize.height,
                          child: OutlinedButton(
                            style: OutlinedButton.styleFrom(padding: EdgeInsets.zero),
                            onPressed: () => viewModel.skip(),
                            child: Text(l10n.skip),
                          ),
                        ),
                      ),
                    ],
                  ),
                ],
              ),
          ],
        ),
      ),
    );
  }
}
