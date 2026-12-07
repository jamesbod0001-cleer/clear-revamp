import 'package:cleer/domain/providers/dispute/dispute_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/ui/agreements/agreement_details/widgets/approve_service_payment_card.dart';
import 'package:cleer/ui/agreements/agreement_details/widgets/confirm_item_received_card.dart';
import 'package:cleer/ui/agreements/agreement_details/widgets/dispute_notice_card.dart';
import 'package:cleer/ui/agreements/agreement_details/widgets/dispute_report_card.dart';
import 'package:cleer/ui/agreements/agreement_details/widgets/mark_service_completed_card.dart';
import 'package:cleer/ui/agreements/agreement_details/widgets/review_delivery_information_card.dart';
import 'package:cleer/ui/agreements/agreement_details/widgets/review_package_photos_card.dart';
import 'package:cleer/ui/agreements/agreement_details/widgets/share_delivery_information_card.dart';
import 'package:cleer/ui/agreements/agreement_details/widgets/upload_package_photos_card.dart';
import 'package:cleer/ui/agreements/extensions/agreement_ui_extensions.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_ui/themes/dimensions.dart';
import 'package:cleer_ui/themes/theme_utils.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:skeletonizer/skeletonizer.dart';

// ============================================================================
// DYNAMIC HEADER
// ============================================================================

class DynamicAgreementHeader extends ConsumerWidget {
  const DynamicAgreementHeader({
    super.key,
    required this.agreement,
    required this.currentUser,
  });

  final Agreement agreement;
  final User? currentUser;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    if (agreement.isDisputed && agreement.id != null) {
      final disputeState = ref.watch(
        activeAgreementDisputeProvider(agreement.id!),
      );
      final dispute = disputeState.value;
      final disputeLoading = disputeState.isLoading && !disputeState.isReloading;

      return Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          const DisputeNoticeCard(),
          if (dispute != null || disputeLoading) ...[
          Gap(Dimens.spacing.sp20),
          Skeletonizer(
            enabled: disputeState.isLoading && !disputeState.isReloading,
            child: DisputeReportCard(
              dispute:
                  dispute ??
                  Dispute(
                    id: 'id',
                    reason: .deliveryIssue,
                    description: 'description',
                  ),
            ),
          ),
          ],
        ],
      );
    }

    if ([
      AgreementStatus.draft,
      AgreementStatus.released,
    ].contains(agreement.status)) {
      return const SizedBox.shrink();
    }

    final isSender = (agreement.senderId ?? agreement.sender?.id) == currentUser?.id;
    final isRecipient = (agreement.recipientId ?? agreement.recipient?.id) == currentUser?.id;
    final legacySteps = legacyDeliveryStepsApply(
      agreement,
      agreement.category == AgreementCategory.physicalGoods && agreement.physicalDeliveryContext != null && agreement.id != null
          ? ref.watch(agreementDeliveryProvider(agreement.id!))
          : null,
    );

    // STEP 1: Attempt to get a high-priority action card
    final actionCard = _getActionCard(isSender, isRecipient, legacySteps);
    if (actionCard != null) {
      return actionCard;
    }

    // STEP 2: Handle edge cases where NO header should show
    if (agreement.status == AgreementStatus.funded &&
        agreement.category == AgreementCategory.physicalGoods) {
      return const SizedBox.shrink();
    }

    // STEP 3: Fallback to the informational banner
    return AgreementActionBanner(
      agreement: agreement,
      currentUser: currentUser,
      legacyDeliverySteps: legacySteps,
    );
  }

  /// Whether one of the old delivery-step cards (package photos, delivery details, confirm) is this person's step
  /// now. That card then carries the page's one main button; [legacySteps] is [legacyDeliveryStepsApply].
  bool showsLegacyDeliveryCard(bool legacySteps) {
    if (!legacySteps || agreement.isDisputed || agreement.category != AgreementCategory.physicalGoods) return false;
    return _getPhysicalGoodsAction(
          (agreement.senderId ?? agreement.sender?.id) == currentUser?.id,
          (agreement.recipientId ?? agreement.recipient?.id) == currentUser?.id,
        ) != null;
  }

  // --- HELPER DELEGATES ---

  Widget? _getActionCard(bool isSender, bool isRecipient, bool legacySteps) {
    if (agreement.category == AgreementCategory.physicalGoods) {
      return legacySteps ? _getPhysicalGoodsAction(isSender, isRecipient) : null;
    } else if (agreement.category.isService) {
      return _getServicesAction(isSender, isRecipient);
    }
    return null;
  }

  Widget? _getPhysicalGoodsAction(bool isSender, bool isRecipient) {
    final deliveryCtx = agreement.physicalDeliveryContext;

    if (agreement.status == AgreementStatus.inProgress && deliveryCtx != null) {
      if (isSender) {
        if (deliveryCtx.status ==
                PhysicalDeliveryContextStatus.awaitingDispatch &&
            deliveryCtx.packagingPhotos != null) {
          return ReviewPackagePhotosCard(agreement: agreement);
        }
        if (deliveryCtx.status ==
                PhysicalDeliveryContextStatus.awaitingBuyerAcknowledgement &&
            deliveryCtx.deliveryDetails != null) {
          return ReviewDeliveryInformationCard(agreement: agreement);
        }
      } else if (isRecipient) {
        if (deliveryCtx.status ==
            PhysicalDeliveryContextStatus.awaitingPackaging) {
          return UploadPackagePhotosCard(agreement: agreement);
        }
        if (deliveryCtx.status ==
            PhysicalDeliveryContextStatus.awaitingDispatch) {
          return ShareDeliveryInformationCard(agreement: agreement);
        }
      }
    } else if (agreement.status == AgreementStatus.readyForRelease) {
      if (isSender &&
          deliveryCtx?.status == PhysicalDeliveryContextStatus.inTransit) {
        return ConfirmItemReceivedCard(agreement: agreement);
      }
    }
    return null;
  }

  Widget? _getServicesAction(bool isSender, bool isRecipient) {
    final isOneTime = agreement.disbursementType == DisbursementType.oneTime;
    final isMilestones =
        agreement.disbursementType == DisbursementType.milestones;

    final activeStatus = agreement.activeMilestoneStatus;

    if (agreement.status == AgreementStatus.inProgress) {
      if (isRecipient) {
        if (isOneTime) {
          return MarkServiceCompletedCard(agreement: agreement);
        }
        if (isMilestones && activeStatus == 'IN_PROGRESS') {
          return MarkServiceCompletedCard(agreement: agreement);
        }
      } else if (isSender) {
        if (isMilestones && activeStatus == 'READY_FOR_RELEASE') {
          return ApproveServicePaymentCard(agreement: agreement);
        }
      }
    } else if (agreement.status == AgreementStatus.readyForRelease) {
      if (isSender && isOneTime) {
        return ApproveServicePaymentCard(agreement: agreement);
      }
    }
    return null;
  }
}

/// Old deals carry a delivery-steps field (physicalDeliveryContext: package photos, then delivery details). Its
/// cards and banners only describe the deal while no real delivery has been set up. Once there is a shipment
/// (meetup, rider, courier or bus), a delivery choice, or a booked delivery, the delivery itself and the next-step card
/// say what happens, so the old steps (such as "Waiting for package images") never show. While the delivery is still
/// loading they stay hidden too, so a stale step never flashes up.
bool legacyDeliveryStepsApply(Agreement agreement, AsyncValue<DeliveryState>? delivery) {
  if (agreement.physicalDeliveryContext == null) return false;
  if (agreement.deliveryChoice != null || agreement.shipmentBooked) return false;
  if (delivery == null) return true;
  if (!delivery.hasValue) return false;
  return delivery.value!.shipment == null;
}

// ============================================================================
// BANNER DATA CLASS & WIDGET
// ============================================================================

class _BannerData {
  final IconData icon;
  /// The state, in bold: "Tolu is preparing your item".
  final String title;
  /// The small line above it: whether this person has anything to do.
  final String label;
  /// One more line under the title, or empty.
  final String description;

  _BannerData(this.icon, this.title, this.label, [this.description = '']);
}

class AgreementActionBanner extends StatelessWidget {
  const AgreementActionBanner({
    super.key,
    required this.agreement,
    required this.currentUser,
    this.legacyDeliverySteps = true,
  });

  final Agreement agreement;
  final User? currentUser;
  /// Whether the old package-photo / delivery-details steps still describe this deal ([legacyDeliveryStepsApply]).
  final bool legacyDeliverySteps;

  @override
  Widget build(BuildContext context) {
    final data = _getBannerData(context);
    if (data == null) return const SizedBox.shrink();

    return Container(
      padding: EdgeInsets.symmetric(
        horizontal: Dimens.padding.p12,
        vertical: Dimens.padding.p8,
      ),
      decoration: BoxDecoration(
        color: Colors.white,
        border: Border.all(color: AppColors.border),
        borderRadius: BorderRadius.circular(Dimens.radius.r12),
      ),
      child: Row(
        children: [
          Container(
            width: Dimens.size.s36,
            height: Dimens.size.s36,
            decoration: BoxDecoration(
              shape: BoxShape.circle,
              border: Border.all(
                color: AppColors.border,
                width: Dimens.size.s2,
              ),
            ),
            child: Center(
              child: PhosphorIcon(
                data.icon,
                color: AppColors.secondary,
                size: Dimens.size.s16,
              ),
            ),
          ),
          Gap(Dimens.spacing.sp12),
          Expanded(
            child: Column(
              mainAxisSize: MainAxisSize.min,
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Text(
                  data.label,
                  style: context.typo.bodySmall.copyWith(
                    color: context.color.grey700,
                  ),
                ),
                Gap(Dimens.spacing.sp2),
                Text(data.title, style: context.typo.titleSmall.copyWith(color: AppColors.grey1000)),
                if (data.description.isNotEmpty) ...[
                  Gap(Dimens.spacing.sp4),
                  Text(
                    data.description,
                    style: context.typo.bodySmall.copyWith(
                      color: context.color.grey700,
                    ),
                  ),
                ],
              ],
            ),
          ),
        ],
      ),
    );
  }

  // --- LOGIC EXTRACTOR ---

  _BannerData? _getBannerData(BuildContext context) {
    final isSender = (agreement.senderId ?? agreement.sender?.id) == currentUser?.id;
    final isRecipient = (agreement.recipientId ?? agreement.recipient?.id) == currentUser?.id;
    // First names, or "The seller" / "The buyer" when the other person has no name yet.
    String first(String? name, String fallback) => name == null || name.trim().isEmpty ? fallback : name.trim().split(' ').first;
    final seller = first(agreement.recipientName ?? agreement.recipient?.firstName, tr.bnTheSeller);
    final buyer = first(agreement.senderName ?? agreement.sender?.firstName, tr.bnTheBuyer);
    final milestones = agreement.disbursementType == DisbursementType.milestones;

    final activeStatus = agreement.activeMilestoneStatus;

    switch (agreement.status) {
      case AgreementStatus.awaitingRecipient:
        // The deal's maker sees one waiting card (AwaitingResponseCard, with the reminder and the link); a banner
        // saying the same again was noise.
        break;

      case AgreementStatus.awaitingFunding:
        // The seller already sees one "waiting for the buyer to pay" card (with the pay-by time and a reminder button);
        // a second banner saying the same thing was noise.
        break;

      case AgreementStatus.funded:
      case AgreementStatus.inProgress:
        if (agreement.category == AgreementCategory.physicalGoods) {
          if (!legacyDeliverySteps) break;
          if (isSender) {
            if (agreement.physicalDeliveryContext?.status ==
                PhysicalDeliveryContextStatus.awaitingPackaging) {
              return _BannerData(PhosphorIconsDuotone.images, tr.bnPreparingTitle(seller), tr.bnNoAction, tr.bnPreparingBody);
            } else if (agreement.physicalDeliveryContext?.status ==
                    PhysicalDeliveryContextStatus.awaitingDispatch &&
                agreement.physicalDeliveryContext?.packagingPhotos == null) {
              return _BannerData(PhosphorIconsDuotone.truck, tr.bnArrangingTitle(seller), tr.bnNoAction, tr.bnArrangingBody);
            }
          } else if (isRecipient) {
            if (agreement.physicalDeliveryContext?.status ==
                PhysicalDeliveryContextStatus.awaitingBuyerAcknowledgement) {
              return _BannerData(PhosphorIconsDuotone.truck, tr.bnCheckingDeliveryTitle(buyer), tr.bnNoAction);
            }
          }
        } else if (agreement.category.isService) {
          if (milestones && activeStatus == 'PROCESSING_RELEASE') {
            if (isRecipient) {
              return _BannerData(PhosphorIconsDuotone.hourglass, tr.bnMoneyOnWayTitle, tr.bnNoAction, tr.bnMoneyOnWayBody(buyer));
            } else if (isSender) {
              return _BannerData(PhosphorIconsDuotone.checkCircle, tr.bnPayingTitle(seller), tr.bnNoAction, tr.bnPayingBody);
            }
          }

          if (isSender) {
            return _BannerData(
              PhosphorIconsDuotone.gear,
              milestones ? tr.bnWorkingStageTitle(seller) : tr.bnWorkingTitle(seller),
              tr.bnNoAction,
              tr.bnWorkingBody,
            );
          } else if (isRecipient && activeStatus == 'READY_FOR_RELEASE') {
            return _BannerData(PhosphorIconsDuotone.hourglass, tr.bnWaitStageReleaseTitle(buyer), tr.bnNoAction, tr.bnWaitReleaseBody);
          } else if (isRecipient &&
              agreement.status == AgreementStatus.funded) {
            // The seller's own step: this is not "no action needed".
            return _BannerData(PhosphorIconsDuotone.gear, tr.bnDoWorkTitle, tr.bnYourTurn, tr.bnDoWorkBody(buyer));
          }
        }
        break;

      case AgreementStatus.readyForRelease:
        if (agreement.category == AgreementCategory.physicalGoods) {
          if (legacyDeliverySteps && agreement.physicalDeliveryContext?.status ==
              PhysicalDeliveryContextStatus.inTransit) {
            return _BannerData(PhosphorIconsDuotone.truck, tr.bnWaitConfirmTitle(buyer), tr.bnNoAction);
          }
        } else if (agreement.category.isService &&
            isRecipient) {
          return _BannerData(PhosphorIconsDuotone.hourglass, tr.bnWaitReleaseTitle(buyer), tr.bnNoAction, tr.bnWaitReleaseBody);
        }
        break;

      case AgreementStatus.processingRelease:
        if (isRecipient) {
          return _BannerData(PhosphorIconsDuotone.hourglass, tr.bnMoneyOnWayTitle, tr.bnNoAction, tr.bnMoneyOnWayBody(buyer));
        } else if (isSender) {
          return _BannerData(PhosphorIconsDuotone.checkCircle, tr.bnPayingTitle(seller), tr.bnNoAction, tr.bnPayingBody);
        }
        break;

      case AgreementStatus.cancelled:
      case AgreementStatus.rejected:
        return _BannerData(
          PhosphorIconsDuotone.xCircle,
          agreement.status == AgreementStatus.cancelled ? tr.bnDealCancelled : tr.bnDealDeclined,
          tr.closedLabel,
          tr.thisAgreementIsClosed,
        );

      default:
        break;
    }

    return null;
  }
}
