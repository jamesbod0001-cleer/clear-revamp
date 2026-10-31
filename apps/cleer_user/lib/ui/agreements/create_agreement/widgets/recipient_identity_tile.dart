import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer/ui/core/extensions/error_ui_extensions.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_core/models/recipient_resolution/recipient_resolution.dart';
import 'package:cleer/ui/agreements/create_agreement/models/agreement_type.dart';
import 'package:cleer/ui/agreements/create_agreement/view_model/create_agreement_view_model.dart';
import 'package:cleer/ui/core/localization/generated/app_localizations.dart';
import 'package:cleer_ui/themes/dimensions.dart';
import 'package:cleer_ui/themes/theme.dart';
import 'package:cleer_ui/themes/theme_utils.dart';
import 'package:command_it/command_it.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

class RecipientIdentityTile extends HookConsumerWidget {
  const RecipientIdentityTile({super.key, required this.type});

  final AgreementType type;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;

    final state = ref.watch(createAgreementViewModelProvider(type));
    final viewModel = ref.read(createAgreementViewModelProvider(type).notifier);

    // --- ADD THIS UI KILL SWITCH ---
    final formData = state.value?.formData;
    final isRecipientDetailsValid =
        formData?.recipientBank != null &&
        formData?.recipientAccountNumber.length == 10;

    // If the input is invalid (e.g. 9 digits), instantly hide the tile.
    // This stops the loading spinner, hides old errors, and hides old names immediately!
    if (!isRecipientDetailsValid) {
      return const SizedBox.shrink();
    }
    // -------------------------------

    final resolveRecipientDetailsCommand =
        viewModel.resolveRecipientDetailsCommand;

    useEffect(() {
      void listener() {
        if (resolveRecipientDetailsCommand.errors.value != null) {
          debugPrint(
            "Command Error: ${resolveRecipientDetailsCommand.errors.value?.error}",
          );
        }
      }

      resolveRecipientDetailsCommand.errors.addListener(listener);
      return () =>
          resolveRecipientDetailsCommand.errors.removeListener(listener);
    }, [resolveRecipientDetailsCommand]);

    return ValueListenableBuilder(
      valueListenable: resolveRecipientDetailsCommand.isRunning,
      builder: (BuildContext context, bool isRunning, Widget? child) {
        if (isRunning) {
          return Padding(
            padding: EdgeInsets.only(top: Dimens.padding.p12),
            child: Center(child: CircularProgressIndicator()),
          );
        }
        return ValueListenableBuilder(
          valueListenable: resolveRecipientDetailsCommand,
          builder:
              (
                BuildContext context,
                RecipientResolution? recipientResolution,
                Widget? child,
              ) {
                if (recipientResolution != null) {
                  bool isRegisteredUser = recipientResolution.isRegisteredUser;
                  final joinDate = isRegisteredUser
                      ? recipientResolution.recipient!.createdAt!
                      : DateTime.now();
                  final formattedDate = DateFormat('MMM yyyy').format(joinDate);

                  /// TODO: Implement trust score checker here.
                  // final int trustScore = resolution.recipient?.trustScore ?? 100;
                  final int trustScore = 100;
                  final bool lowTrustScore = trustScore < 40;

                  return Column(
                    children: [
                      Gap(Dimens.spacing.sp12),
                      Row(
                        crossAxisAlignment: .start,
                        children: [
                          Padding(
                            padding: EdgeInsets.only(top: Dimens.padding.p2),
                            child: PhosphorIcon(
                              PhosphorIcons.checkCircle(.fill),
                              size: Dimens.size.s16,
                              color: context.color.green850,
                            ),
                          ),
                          Gap(Dimens.spacing.sp4),
                          Column(
                            crossAxisAlignment: .start,
                            children: [
                              Text(
                                recipientResolution.accountName,
                                style: context.typo.bodyMedium.copyWith(
                                  color: context.color.grey600,
                                ),
                              ),
                              Gap(Dimens.spacing.sp4),
                              Row(
                                children: [
                                  Text(
                                    l10n.memberSince(formattedDate),
                                    style: context.typo.bodyMedium.copyWith(
                                      color: context.color.grey600,
                                    ),
                                  ),
                                  Gap(Dimens.spacing.sp8),
                                  Visibility(
                                    visible: isRegisteredUser,
                                    replacement: Material(
                                      color: context.color.blue100.withAlpha(
                                        50,
                                      ),
                                      borderRadius: BorderRadius.circular(
                                        Dimens.radius.r20,
                                      ),
                                      child: Padding(
                                        padding: EdgeInsets.symmetric(
                                          horizontal: Dimens.padding.p8,
                                          vertical: Dimens.padding.p2,
                                        ),
                                        child: Text(
                                          l10n.newText,
                                          style: context.typo.bodySmall
                                              .copyWith(
                                                color: context.color.secondary,
                                              ),
                                        ),
                                      ),
                                    ),
                                    child: Material(
                                      color: lowTrustScore
                                          ? context.color.errorLight.withAlpha(
                                              50,
                                            )
                                          : context.color.successLight,
                                      borderRadius: BorderRadius.circular(
                                        Dimens.radius.r20,
                                      ),
                                      child: Padding(
                                        padding: EdgeInsets.symmetric(
                                          horizontal: Dimens.padding.p8,
                                          vertical: Dimens.padding.p2,
                                        ),
                                        child: Row(
                                          mainAxisSize: MainAxisSize.min,
                                          children: [
                                            PhosphorIcon(
                                              PhosphorIcons.shootingStar(
                                                PhosphorIconsStyle.duotone,
                                              ),
                                              color: lowTrustScore
                                                  ? context.color.error
                                                  : context.color.success,
                                              size: Dimens.size.s16,
                                            ),
                                            Gap(Dimens.spacing.sp4),
                                            Text(
                                              '$trustScore',
                                              style: context.typo.bodySmall
                                                  .copyWith(
                                                    color: lowTrustScore
                                                        ? context.color.error
                                                        : context.color.success,
                                                  ),
                                            ),
                                          ],
                                        ),
                                      ),
                                    ),
                                  ),
                                ],
                              ),
                            ],
                          ),
                        ],
                      ),
                      if (!isRegisteredUser || lowTrustScore) ...[
                        Gap(Dimens.spacing.sp12),
                        Container(
                          padding: .all(Dimens.padding.p12),
                          decoration: BoxDecoration(
                            color: context.color.warningLight,
                            borderRadius: BorderRadius.circular(
                              Dimens.radius.r8,
                            ),
                            border: Border.all(color: AppColors.cFFC39E71),
                          ),
                          child: Row(
                            children: [
                              PhosphorIcon(
                                PhosphorIcons.warning(.duotone),
                                size: Dimens.size.s28,
                                color: context.color.warning,
                              ),
                              Gap(Dimens.spacing.sp12),
                              Expanded(
                                child: Visibility(
                                  visible: !isRegisteredUser,
                                  replacement: Visibility(
                                    visible: lowTrustScore,
                                    child: Column(
                                      crossAxisAlignment: .start,
                                      children: [
                                        Text(
                                          l10n.lowTrustScoreAlert,
                                          style: context.typo.titleSmall
                                              .copyWith(
                                                color: context.color.warning,
                                              ),
                                        ),
                                        Gap(Dimens.spacing.sp6),
                                        Text(
                                          l10n.lowTrustScoreWarning(trustScore),
                                          style: context.typo.bodyMedium
                                              .copyWith(
                                                fontWeight:
                                                    AppFontWeights.regular,
                                                color: context.color.warning,
                                              ),
                                        ),
                                      ],
                                    ),
                                  ),
                                  child: Column(
                                    crossAxisAlignment: .start,
                                    children: [
                                      Text(
                                        l10n.newUserAlert,
                                        style: context.typo.titleSmall.copyWith(
                                          color: context.color.warning,
                                        ),
                                      ),
                                      Gap(Dimens.spacing.sp6),
                                      Text(
                                        l10n.noHistoryWarning(
                                          recipientResolution.accountName,
                                        ),
                                        style: context.typo.bodyMedium.copyWith(
                                          fontWeight: AppFontWeights.regular,
                                          color: context.color.warning,
                                        ),
                                      ),
                                    ],
                                  ),
                                ),
                              ),
                            ],
                          ),
                        ),
                      ],
                    ],
                  );
                }
                return ValueListenableBuilder(
                  valueListenable: resolveRecipientDetailsCommand.results,
                  builder:
                      (
                        BuildContext context,
                        CommandResult<void, RecipientResolution?> result,
                        Widget? child,
                      ) {
                        final error = result.error;

                        if (result.hasError && error is SelfTransferFailure) {
                          final SelfTransferFailure selfTransferFailure = error;
                          return Column(
                            children: [
                              Gap(Dimens.spacing.sp12),
                              Row(
                                crossAxisAlignment: .start,
                                children: [
                                  Padding(
                                    padding: EdgeInsets.only(
                                      top: Dimens.padding.p2,
                                    ),
                                    child: PhosphorIcon(
                                      PhosphorIcons.checkCircle(.fill),
                                      size: Dimens.size.s16,
                                      color: context.color.green850,
                                    ),
                                  ),
                                  Gap(Dimens.spacing.sp4),
                                  Column(
                                    crossAxisAlignment: .start,
                                    children: [
                                      Text(
                                        selfTransferFailure.accountName ?? '',
                                        style: context.typo.bodyMedium.copyWith(
                                          color: context.color.grey600,
                                        ),
                                      ),
                                    ],
                                  ),
                                ],
                              ),
                              Gap(Dimens.spacing.sp12),
                              Container(
                                padding: .all(Dimens.padding.p12),
                                decoration: BoxDecoration(
                                  color: context.color.errorLight,
                                  borderRadius: BorderRadius.circular(
                                    Dimens.radius.r8,
                                  ),
                                  border: Border.all(
                                    color: context.color.error,
                                  ),
                                ),
                                child: Row(
                                  children: [
                                    PhosphorIcon(
                                      PhosphorIcons.xCircle(.duotone),
                                      size: Dimens.size.s28,
                                      color: context.color.error,
                                    ),
                                    Gap(Dimens.spacing.sp12),
                                    Expanded(
                                      child: Column(
                                        crossAxisAlignment: .start,
                                        children: [
                                          Text(
                                            l10n.youCanNotSendMoneyToYourself,
                                            style: context.typo.titleSmall
                                                .copyWith(
                                                  color: context.color.error,
                                                ),
                                          ),
                                          Gap(Dimens.spacing.sp6),
                                          Text(
                                            l10n.theAccountNameMatchesYourNameCleerIsDesignedForSecurePaymentsBetweenDifferentParties,
                                            style: context.typo.bodyMedium
                                                .copyWith(
                                                  fontWeight:
                                                      AppFontWeights.regular,
                                                  color: context.color.error,
                                                ),
                                          ),
                                        ],
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                            ],
                          );
                        }
                        if (error != null) {
                          return Column(
                            children: [
                              Gap(Dimens.spacing.sp12),
                              error.toErrorState(
                                ref,
                                variant: .minimal,
                                onRetry: () {},
                              ),
                            ],
                          );
                        }
                        return SizedBox();
                      },
                );
              },
        );
      },
    );
  }
}
