import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/agreements/agreement_details/view_model/review_delivery_information_view_model.dart';
import 'package:cleer/ui/agreements/agreement_details/widgets/emphasized_action_card.dart';
import 'package:cleer/ui/agreements/agreement_details/widgets/photo_viewer_dialog.dart';
import 'package:cleer/ui/agreements/agreement_details/widgets/review_photo_thumbnail.dart';
import 'package:cleer/ui/core/localization/generated/app_localizations.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_core/models/photo/photo.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/utils/snack_bar_helper.dart';
import 'package:cleer_ui/widgets/buttons/primary_button.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:url_launcher/url_launcher.dart';

class ReviewDeliveryInformationCard extends ConsumerWidget {
  const ReviewDeliveryInformationCard({super.key, required this.agreement});
  final Agreement agreement;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final deliveryDetails = agreement.physicalDeliveryContext!.deliveryDetails!;
    final photos = deliveryDetails.photos ?? [];

    final state = ref.watch(
      reviewDeliveryInformationViewModelProvider(agreement.id!),
    );
    final viewModel = ref.read(
      reviewDeliveryInformationViewModelProvider(agreement.id!).notifier,
    );

    final hasAdditionalDetails =
        deliveryDetails.additionalDetails != null &&
        deliveryDetails.additionalDetails!.isNotEmpty;

    return EmphasizedActionCard(
      child: Column(
        crossAxisAlignment: .start,
        children: [
          Text(
            l10n.deliveryDetailsShared,
            style: context.typo.titleSmall.copyWith(color: AppColors.grey1000),
          ),
          Gap(Dimens.spacing.sp4),
          Text(
            l10n.pkgReviewHelp,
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
                Row(
                  children: [
                    PhosphorIcon(
                      PhosphorIconsDuotone.info,
                      color: AppColors.brandDeep,
                      size: Dimens.size.s16,
                    ),
                    Gap(Dimens.spacing.sp4),
                    Text(
                      deliveryDetails.arrangedBy == .buyer
                          ? l10n.pkgArrangedByYou
                          : l10n.deliveryArrangedByName(
                              (agreement.recipientName ?? agreement.recipient?.firstName ?? '').split(' ').first,
                            ),
                      style: context.typo.bodySmall.copyWith(
                        color: AppColors.grey800,
                      ),
                    ),
                  ],
                ),
                Gap(Dimens.spacing.sp24),
                Text(
                  l10n.pkgRiderPhone,
                  style: context.typo.titleSmall.copyWith(
                    color: AppColors.grey700,
                  ),
                ),
                Gap(Dimens.spacing.sp4),
                Row(
                  mainAxisAlignment: .spaceBetween,
                  children: [
                    GestureDetector(
                      onTap: () async {
                        Uri url = Uri(
                          scheme: 'tel',
                          path: deliveryDetails.driverPhoneNumber,
                        );
                        if (await canLaunchUrl(url)) {
                          await launchUrl(url);
                        } else {
                          SnackBarHelper.showError(
                            tr.couldNotOpenDialer,
                          );
                        }
                      },
                      child: Text(
                        deliveryDetails.driverPhoneNumber,
                        style: context.typo.titleLarge.copyWith(
                          color: AppColors.secondary,
                          decoration: .underline,
                          decorationStyle: .dotted,
                          decorationColor: AppColors.secondary,
                        ),
                      ),
                    ),
                    // A plain outlined button: the old picture button was drawn for a navy card.
                    OutlinedButton.icon(
                      style: OutlinedButton.styleFrom(minimumSize: const Size(0, 36), padding: EdgeInsets.symmetric(horizontal: Dimens.padding.p12)),
                      onPressed: () async {
                        Uri url = Uri(
                          scheme: 'tel',
                          path: deliveryDetails.driverPhoneNumber,
                        );
                        if (await canLaunchUrl(url)) {
                          await launchUrl(url);
                        } else {
                          SnackBarHelper.showError(
                            tr.couldNotOpenDialer,
                          );
                        }
                      },
                      icon: PhosphorIcon(PhosphorIconsBold.phone, size: Dimens.size.s16),
                      label: Text(l10n.call),
                    ),
                  ],
                ),

                if (hasAdditionalDetails) ...[
                  Gap(Dimens.spacing.sp24),
                  Text(
                    l10n.pkgMoreDetails,
                    style: context.typo.titleSmall.copyWith(
                      color: AppColors.grey700,
                    ),
                  ),
                  Gap(Dimens.spacing.sp8),
                  Text(
                    deliveryDetails.additionalDetails!,
                    style: context.typo.bodyLarge.copyWith(
                      color: AppColors.grey1000,
                    ),
                  ),
                ],

                if (photos.isNotEmpty) ...[
                  Gap(
                    hasAdditionalDetails
                        ? Dimens.spacing.sp8
                        : Dimens.spacing.sp24,
                  ),
                  LayoutBuilder(
                    builder:
                        (BuildContext context, BoxConstraints constraints) {
                          double dimension =
                              (constraints.maxWidth -
                                  (Dimens.spacing.sp12 * 2)) /
                              3;
                          return Wrap(
                            spacing: Dimens.spacing.sp12,
                            runSpacing: Dimens.spacing.sp8,
                            children: photos.asMap().entries.map((entry) {
                              final int index = entry.key;
                              final Photo photo = entry.value;

                              return ReviewPhotoThumbnail(
                                photo: photo,
                                dimension: dimension,
                                onTap: () {
                                  showDialog(
                                    context: context,
                                    builder: (context) => PhotoViewerDialog(
                                      photos: photos,
                                      initialIndex: index,
                                    ),
                                  );
                                },
                              );
                            }).toList(),
                          );
                        },
                  ),
                ],
                Gap(Dimens.spacing.sp24),
                PrimaryButton(
                  onPressed: () => viewModel.confirm(),
                  child: Text(l10n.confirm),
                ),
                Gap(Dimens.spacing.sp12),
                Row(
                  crossAxisAlignment: .start,
                  mainAxisAlignment: .center,
                  children: [
                    PhosphorIcon(
                      PhosphorIconsDuotone.sealCheck,
                      color: AppColors.success,
                      size: Dimens.size.s14,
                    ),
                    Gap(Dimens.spacing.sp4),
                    Text(
                      l10n.pkgStoredAsProof,
                      style: context.typo.bodySmall.copyWith(
                        color: AppColors.grey700,
                      ),
                    ),
                  ],
                ),
              ],
            ),
        ],
      ),
    );
  }
}
