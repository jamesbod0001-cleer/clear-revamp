import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/agreements/agreement_details/widgets/auto_release_countdown.dart';
import 'package:cleer/ui/agreements/agreement_details/widgets/link_security_sheet.dart';
import 'package:cleer/ui/trusted/trusted_person_screens.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/ui/agreements/agreement_details/widgets/awaiting_response_card.dart';
import 'package:cleer_api/cleer_api.dart' show growthRepositoryProvider;
import 'package:cleer/routing/routes.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart' as v5icons;
import 'package:cleer/domain/providers/dispute/dispute_provider.dart';
import 'package:cleer/ui/cancel/cancel_widgets.dart';
import 'package:cleer/ui/agreements/agreement_details/widgets/dynamic_agreement_header.dart';
import 'package:cleer/ui/agreements/agreement_details/widgets/issue_status_timeline.dart';
import 'package:cleer/ui/agreements/agreement_details/widgets/report_issue_bottom_sheet.dart';
import 'package:cleer/ui/core/extensions/error_ui_extensions.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer/domain/providers/agreement/agreement_provider.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/ui/agreements/agreement_details/view_model/agreement_details_view_model.dart';
import 'package:cleer/ui/agreements/agreement_details/widgets/agreement_timeline.dart';
import 'package:cleer/ui/agreements/extensions/agreement_ui_extensions.dart';
import 'package:cleer/ui/core/extensions/string_extensions.dart';
import 'package:cleer/ui/core/localization/generated/app_localizations.dart';
import 'package:cleer/ui/core/widgets/app_offline_banner_wrapper.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/widgets/buttons/app_back_button.dart';
import 'package:cleer_ui/widgets/menu_section_header.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:gap/gap.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:skeletonizer/skeletonizer.dart';

class AgreementDetailsScreen extends ConsumerWidget {
  const AgreementDetailsScreen({
    super.key,
    required this.agreementId,
    this.initialAgreement,
  });

  final String agreementId;
  final Agreement? initialAgreement;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final user = ref.watch(userProfileProvider).value;

    final state = ref.watch(agreementDetailsViewModelProvider(agreementId));

    final agreement = state.value ?? initialAgreement;

    if (agreement == null && state.isLoading) {
      return const Center(child: CircularProgressIndicator());
    }
    if (agreement == null && state.hasError) {
      return Scaffold(
        appBar: AppBar(leading: const AppBackButton()),
        body: state.error!.toErrorState(
          ref,
          onRetry: () => ref.invalidate(agreementDetailsProvider(agreementId)),
        ),
      );
    }

    if ((agreement!.status == AgreementStatus.awaitingRecipient ||
            agreement.status == AgreementStatus.awaitingFunding) &&
        agreement.initiator?.id != user?.id) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        AcceptAgreementRoute(shortCode: agreement.shortCode).go(context);
      });
      return const Center(child: CircularProgressIndicator());
    }

    if (agreement.status == AgreementStatus.cancelled ||
        agreement.status == AgreementStatus.rejected) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) {
          if (context.canPop()) {
            context.pop();
          } else {
            AgreementsRoute().go(context);
          }
        }
      });
      return const Center(child: CircularProgressIndicator());
    }

    final agreementStatusHistoryState = ref.watch(
      agreementStatusHistoryProvider(agreement.id!),
    );

    if (state.hasValue && state.isLoading) {
      return const Center(child: CircularProgressIndicator());
    }

    return AppOfflineBannerWrapper(
      child: Scaffold(
        appBar: AppBar(
          titleSpacing: Dimens.padding.p18,
          titleTextStyle: context.typo.headlineSmall,
          automaticallyImplyLeading: false,
          title: Column(
            crossAxisAlignment: .start,
            children: [
              Gap(Dimens.spacing.sp15),
              Row(
                mainAxisAlignment: .spaceBetween,
                children: [
                  AppBackButton(),
                  if ([
                        AgreementStatus.awaitingFunding,
                        AgreementStatus.awaitingRecipient,
                      ].contains(agreement.status) &&
                      agreement.initiator?.id == user?.id)
                    OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        backgroundColor: context.color.errorLight,
                        foregroundColor: context.color.error,
                        side: BorderSide(color: AppColors.redBorder),
                        textStyle: context.typo.bodyMedium.copyWith(height: 1),
                        shape: RoundedRectangleBorder(
                          borderRadius: .circular(Dimens.radius.r40),
                        ),
                        minimumSize: .zero,
                        padding: .symmetric(
                          horizontal: Dimens.padding.p10,
                          vertical: Dimens.padding.p8,
                        ),
                        tapTargetSize: .shrinkWrap,
                      ),
                      // v7: the server decides (cancel now / decline / ask to cancel) and handles any refund.
                      onPressed: () => startCancelFlow(context, ref, agreement),
                      child: Row(
                        mainAxisSize: .min,
                        children: [
                          PhosphorIcon(
                            PhosphorIcons.x(),
                            size: Dimens.size.s16,
                          ),
                          Gap(Dimens.spacing.sp4),
                          Text(l10n.cancelAgreement),
                        ],
                      ),
                    )
                  else if (!agreement.isDisputed &&
                      ![
                        AgreementStatus.awaitingFunding,
                        AgreementStatus.awaitingRecipient,
                        AgreementStatus.released,
                      ].contains(agreement.status))
                    OutlinedButton(
                      style: OutlinedButton.styleFrom(
                        backgroundColor: context.color.errorLight,
                        foregroundColor: context.color.error,
                        side: BorderSide(color: AppColors.redBorder),
                        textStyle: context.typo.bodyMedium.copyWith(height: 1),
                        shape: RoundedRectangleBorder(
                          borderRadius: .circular(Dimens.radius.r40),
                        ),
                        minimumSize: .zero,
                        padding: .symmetric(
                          horizontal: Dimens.padding.p10,
                          vertical: Dimens.padding.p8,
                        ),
                        tapTargetSize: .shrinkWrap,
                      ),
                      onPressed: () => ReportIssueBottomSheet.show(
                        context,
                        agreement: agreement,
                      ),
                      child: Row(
                        mainAxisSize: .min,
                        children: [
                          PhosphorIcon(
                            PhosphorIcons.warning(.duotone),
                            size: Dimens.size.s16,
                          ),
                          Gap(Dimens.spacing.sp4),
                          Text(l10n.reportIssue),
                        ],
                      ),
                    ),
                ],
              ),
              Gap(Dimens.spacing.sp22),
              Row(
                crossAxisAlignment: .start,
                children: [
                  Expanded(
                    child: Column(
                      crossAxisAlignment: .start,
                      children: [
                        Gap(Dimens.spacing.sp2),
                        Text(
                          '${l10n.nairaSign}${NumberFormat('#,###.##').format(agreement.amount)}',
                          style: context.typo.headlineMedium.copyWith(
                            color: context.color.grey800,
                          ),
                        ),
                        Gap(Dimens.spacing.sp6),
                        Text(
                          agreement.getDisplayTitle(context, currentUser: user),
                          style: context.typo.titleLarge,
                          maxLines: 2,
                          overflow: TextOverflow.ellipsis,
                        ),
                        Gap(Dimens.spacing.sp12),
                        Row(
                          mainAxisSize: .min,
                          children: [
                            Container(
                              decoration: BoxDecoration(
                                color: agreement.getStatusPillColor(context),
                                borderRadius: BorderRadius.circular(
                                  Dimens.radius.r20,
                                ),
                              ),
                              padding: .symmetric(
                                horizontal: Dimens.padding.p6,
                                vertical: Dimens.padding.p3,
                              ),
                              child: Text(
                                agreement.getStatusText(context),
                                style: context.typo.bodySmall.copyWith(
                                  color: agreement.getStatusTextColor(context),
                                ),
                              ),
                            ),
                            Gap(Dimens.spacing.sp8),
                            Text(
                              l10n.dueDate(
                                agreement.dueDate != null
                                    ? DateFormat(
                                        'd MMM',
                                      ).format(agreement.dueDate!)
                                    : '',
                              ),
                              style: context.typo.bodySmall.copyWith(
                                color: context.color.grey600,
                              ),
                            ),
                          ],
                        ),
                      ],
                    ),
                  ),
                  Gap(Dimens.spacing.sp24),
                  StatusCircleIcon(type: .agreement),
                ],
              ),
            ],
          ),
          toolbarHeight: 216,
        ),
        body: SafeArea(
          child: Builder(
            builder: (context) {
              return CustomScrollView(
                slivers: [
                  SliverPadding(
                    padding: Dimens.mobile.edgeInsetsScreenHorizontal,
                    sliver: SliverList(
                      delegate: SliverChildListDelegate([
                        Gap(Dimens.spacing.sp30),
                        DynamicAgreementHeader(
                          agreement: agreement,
                          currentUser: user,
                        ),
                        if (agreement.status == AgreementStatus.readyForRelease && agreement.releaseEligibleAt != null)
                          AutoReleaseCountdown(agreement: agreement, onDark: false),
                        // v5 — delivery, chat, dispute entry points
                        _V5AgreementActions(agreement: agreement, userId: user?.id),
                        if ([AgreementStatus.awaitingRecipient, AgreementStatus.awaitingFunding].contains(agreement.status) && agreement.initiator?.id == user?.id) ...[
                          Gap(Dimens.spacing.sp16),
                          AwaitingResponseCard(
                            agreement: agreement,
                            counterpartyName: (agreement.initiator?.id == agreement.sender?.id ? agreement.recipient : agreement.sender)?.firstName ?? tr.theOtherPerson,
                            onSendReminder: () async {
                              try {
                                final msg = await sendAgreementReminder(ref.read(growthRepositoryProvider), agreement.id!);
                                if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
                              } catch (e) {
                                if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(e))));
                              }
                            },
                          ),
                          TextButton.icon(
                            icon: const Icon(Icons.lock_outline, size: 18),
                            label: Text(tr.linkSecurity),
                            onPressed: () async {
                              final repo = ref.read(growthRepositoryProvider);
                              try {
                                final st = Map<String, dynamic>.from(await runGrowth(repo, 'linkStatus', {'agreementId': agreement.id}));
                                if (!context.mounted) return;
                                Future<void> act(String a, String ok) async {
                                  await runGrowth(repo, a, {'agreementId': agreement.id});
                                  ref.invalidate(agreementDetailsProvider(agreement.id!));
                                  if (context.mounted) { Navigator.of(context).pop(); ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ok))); }
                                }
                                await LinkSecuritySheet.show(context, LinkSecuritySheet(
                                  agreement: agreement,
                                  lockedToMasked: st['lockedToMasked'] as String,
                                  isRevoked: st['isRevoked'] == true,
                                  events: [for (final e in (st['events'] as List)) (e['label'] as String, DateFormat('d MMM, h:mm a').format(DateTime.parse(e['when']).toLocal()))],
                                  onRevoke: () => act('revokeLink', tr.linkRevokedNobodyCanUseIt),
                                  onRegenerate: () => act('regenerateLink', tr.newLinkCreatedShareItAgain),
                                ));
                              } catch (e) {
                                if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(e))));
                              }
                            },
                          ),
                        ],
                        if (agreement.isDisputed && agreement.id != null) ...[
                          Builder(
                            builder: (context) {
                              final disputeState = ref.watch(
                                activeAgreementDisputeProvider(agreement.id!),
                              );
                              final dispute = disputeState.value;
                              final isDisputeLoading =
                                  disputeState.isLoading && !disputeState.isReloading;

                              if (dispute == null && !isDisputeLoading) {
                                return const SizedBox.shrink();
                              }

                              final currentDispute = dispute ??
                                  Dispute(
                                    id: 'skeleton',
                                    reason: DisputeReason.deliveryIssue,
                                    description: tr.loadingIssueStatusTimeline,
                                    raisedBy: user,
                                    createdAt: DateTime.now(),
                                  );

                              final disputeHistoryState = isDisputeLoading
                                  ? const AsyncLoading<List<StatusHistory>>()
                                  : ref.watch(
                                      disputeStatusHistoryProvider(
                                        currentDispute.id!,
                                      ),
                                    );

                              return Column(
                                children: [
                                  Gap(Dimens.spacing.sp24),
                                  disputeHistoryState.maybeWhen(
                                    error: (error, stackTrace) =>
                                        error.toErrorState(
                                          ref,
                                          onRetry: () => ref.invalidate(
                                            disputeStatusHistoryProvider(
                                              currentDispute.id!,
                                            ),
                                          ),
                                          variant: AppErrorStateVariant.card,
                                        ),
                                    orElse: () {
                                      final isLoading =
                                          isDisputeLoading ||
                                          disputeHistoryState.isLoading;
                                      return Skeletonizer(
                                        enabled: isLoading,
                                        child: IssueStatusTimeline(
                                          dispute: currentDispute,
                                          statusHistory:
                                              disputeHistoryState.value ?? [],
                                        ),
                                      );
                                    },
                                  ),
                                ],
                              );
                            },
                          ),
                        ],
                        if ([
                          AgreementStatus.awaitingFunding,
                          AgreementStatus.awaitingRecipient,
                        ].contains(agreement.status)) ...[
                          Gap(Dimens.spacing.sp24),
                          Row(
                            children: [
                              Expanded(
                                child: Text(
                                  agreement.shareLink,
                                  style: context.typo.labelMedium.copyWith(
                                    color: context.color.blue700,
                                  ),
                                  overflow: TextOverflow.ellipsis,
                                ),
                              ),
                              Gap(Dimens.spacing.sp16),
                              FilledButton(
                                style: FilledButton.styleFrom(
                                  backgroundColor: Color(
                                    0xFF99D2AE,
                                  ).withValues(alpha: .20),
                                  padding: .symmetric(
                                    horizontal: Dimens.padding.p10,
                                    vertical: Dimens.padding.p6,
                                  ),
                                  tapTargetSize:
                                      MaterialTapTargetSize.shrinkWrap,
                                  minimumSize: .zero,
                                ),
                                onPressed: () async {
                                  await Clipboard.setData(
                                    ClipboardData(text: agreement.shareLink),
                                  );
                                },
                                child: Row(
                                  mainAxisSize: .min,
                                  children: [
                                    PhosphorIcon(
                                      PhosphorIcons.copySimple(.fill),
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
                          Gap(
                            agreement.category == .physicalGoods
                                ? Dimens.spacing.sp24
                                : Dimens.spacing.sp16,
                          ),
                        ] else if (![
                          AgreementStatus.released,
                        ].contains(agreement.status))
                          Gap(Dimens.spacing.sp48),
                        agreementStatusHistoryState.maybeWhen(
                          error: (error, stackTrace) => error.toErrorState(
                            ref,
                            onRetry: () => ref.invalidate(
                              agreementStatusHistoryProvider(agreement.id!),
                            ),
                            variant: AppErrorStateVariant.card,
                          ),
                          orElse: () {
                            bool isLoading =
                                agreementStatusHistoryState.isLoading;
                            return Skeletonizer(
                              enabled: isLoading,
                              child: AgreementTimeline(
                                agreement: agreement,
                                statusHistory:
                                    agreementStatusHistoryState.value ?? [],
                              ),
                            );
                          },
                        ),
                        Gap(Dimens.spacing.sp40),
                        MenuSectionHeader(title: l10n.agreementDetails),
                        Column(
                          crossAxisAlignment: .stretch,
                          spacing: Dimens.spacing.sp24,
                          children: [
                            Row(
                              mainAxisAlignment: .spaceBetween,
                              crossAxisAlignment: .start,
                              children: [
                                Text(
                                  '${l10n.fundsWillBeSentTo}:',
                                  style: context.typo.bodyMedium.copyWith(
                                    fontWeight: AppFontWeights.regular,
                                    color: context.color.grey600,
                                  ),
                                ),
                                Gap(Dimens.spacing.sp28),
                                Expanded(
                                  child: Text(
                                    '${agreement.payoutDestination?.bankName} - ${agreement.payoutDestination?.accountName}',
                                    style: context.typo.bodyMedium.copyWith(
                                      fontWeight: AppFontWeights.regular,
                                    ),
                                    maxLines: 2,
                                    textAlign: .end,
                                    overflow: .ellipsis,
                                  ),
                                ),
                              ],
                            ),
                            Row(
                              mainAxisAlignment: .spaceBetween,
                              children: [
                                Text(
                                  l10n.accountNumber,
                                  style: context.typo.bodyMedium.copyWith(
                                    fontWeight: AppFontWeights.regular,
                                    color: context.color.grey600,
                                  ),
                                ),
                                Gap(Dimens.spacing.sp28),
                                Expanded(
                                  child: Text(
                                    agreement.sender?.id == user?.id
                                        ? agreement
                                                  .payoutDestination
                                                  ?.accountNumber
                                                  .maskAccountNumber ??
                                              ''
                                        : agreement
                                                  .payoutDestination
                                                  ?.accountNumber ??
                                              '',
                                    style: context.typo.bodyMedium.copyWith(
                                      fontWeight: AppFontWeights.regular,
                                    ),
                                    textAlign: .end,
                                    overflow: .ellipsis,
                                  ),
                                ),
                              ],
                            ),
                            Row(
                              mainAxisAlignment: .spaceBetween,
                              children: [
                                Text(
                                  l10n.fee,
                                  style: context.typo.bodyMedium.copyWith(
                                    fontWeight: AppFontWeights.regular,
                                    color: context.color.grey600,
                                  ),
                                ),
                                Gap(Dimens.spacing.sp28),
                                // TODO(fee): Currently calculating fee dynamically via FeeCalculator.
                                // To display the exact historical fee from the database:
                                // 1. Include `transactions` on Agreement domain model (or query transaction by agreementId).
                                // 2. Extract the successful transaction fee:
                                //    final successfulTx = agreement.transactions?.firstWhereOrNull((t) => t.status == TransactionStatus.successful);
                                //    final feeAmount = successfulTx?.fee ?? FeeCalculator.calculateTotalFee(agreement.amount);
                                Expanded(
                                  child: Text(
                                    "${l10n.nairaSign}${NumberFormat('#,###.##').format(FeeCalculator.calculateTotalFee(agreement.amount))}",
                                    style: context.typo.bodyMedium.copyWith(
                                      fontWeight: AppFontWeights.regular,
                                    ),
                                    textAlign: .end,
                                    overflow: .ellipsis,
                                  ),
                                ),
                              ],
                            ),
                            Row(
                              mainAxisAlignment: .spaceBetween,
                              children: [
                                Text(
                                  l10n.category,
                                  style: context.typo.bodyMedium.copyWith(
                                    fontWeight: AppFontWeights.regular,
                                    color: context.color.grey600,
                                  ),
                                ),
                                Gap(Dimens.spacing.sp28),
                                Expanded(
                                  child: Text(
                                    agreement.category.label,
                                    style: context.typo.bodyMedium.copyWith(
                                      fontWeight: AppFontWeights.regular,
                                    ),
                                    textAlign: .end,
                                    overflow: .ellipsis,
                                  ),
                                ),
                              ],
                            ),
                            if (agreement.disbursementType == .oneTime)
                              Row(
                                mainAxisAlignment: .spaceBetween,
                                children: [
                                  Text(
                                    l10n.expectedReleaseDate,
                                    style: context.typo.bodyMedium.copyWith(
                                      fontWeight: AppFontWeights.regular,
                                      color: context.color.grey600,
                                    ),
                                  ),
                                  Gap(Dimens.spacing.sp28),
                                  Expanded(
                                    child: Text(
                                      DateFormat(
                                        'dd/MM/yyyy',
                                      ).format(agreement.expectedReleaseDate!),
                                      style: context.typo.bodyMedium.copyWith(
                                        fontWeight: AppFontWeights.regular,
                                      ),
                                      textAlign: .end,
                                      overflow: .ellipsis,
                                    ),
                                  ),
                                ],
                              ),
                            Column(
                              crossAxisAlignment: .start,
                              children: [
                                Text(
                                  l10n.description,
                                  style: context.typo.bodyMedium.copyWith(
                                    fontWeight: AppFontWeights.regular,
                                    color: context.color.grey600,
                                  ),
                                ),
                                Gap(Dimens.spacing.sp4),
                                Text(
                                  agreement.description,
                                  style: context.typo.bodyMedium.copyWith(
                                    fontWeight: AppFontWeights.regular,
                                  ),
                                ),
                              ],
                            ),
                          ],
                        ),
                        // Gap(Dimens.spacing.sp40),
                        // PrimaryButton(
                        //   onPressed:
                        //       ((agreement.sender?.id == user?.id)
                        //           ? [
                        //               AgreementStatus.readyForRelease,
                        //             ].contains(agreement.status)
                        //           : [
                        //               AgreementStatus.inProgress,
                        //             ].contains(agreement.status))
                        //       ? () {}
                        //       : null,
                        //   child: Text(
                        //     agreement.sender?.id == user?.id
                        //         ? l10n.releaseFunds
                        //         : l10n.requestRelease,
                        //   ),
                        // ),
                        Gap(Dimens.spacing.sp20),
                      ]),
                    ),
                  ),
                ],
              );
            },
          ),
        ),
      ),
    );
  }
}


/// v5 — entry points to Delivery, Chat and Dispute. Shown once the agreement is funded.
class _V5AgreementActions extends StatelessWidget {
  const _V5AgreementActions({required this.agreement, required this.userId});
  final Agreement agreement;
  final String? userId;

  @override
  Widget build(BuildContext context) {
    final id = agreement.id;
    if (id == null) return const SizedBox.shrink();
    const live = [AgreementStatus.funded, AgreementStatus.inProgress, AgreementStatus.readyForRelease, AgreementStatus.disputed];
    final funded = live.contains(agreement.status);
    final physical = agreement.category == AgreementCategory.physicalGoods;
    final isParticipant = agreement.participants?.contains(userId) ?? false;
    if (!isParticipant) return const SizedBox.shrink();
    Widget chip(IconData icon, String label, VoidCallback onTap) => Expanded(
          child: OutlinedButton.icon(
            onPressed: onTap,
            icon: v5icons.PhosphorIcon(icon, size: 18),
            label: Text(label, overflow: TextOverflow.ellipsis),
            style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 12)),
          ),
        );
    final isBuyer = agreement.sender?.id == userId;
    final other = isBuyer ? agreement.recipient : agreement.sender;
    final hasReceipt = funded || const [AgreementStatus.released, AgreementStatus.cancelled, AgreementStatus.rejected].contains(agreement.status);
    final ended = const [AgreementStatus.cancelled, AgreementStatus.rejected].contains(agreement.status);
    return Padding(
      padding: EdgeInsets.only(top: Dimens.spacing.sp16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        // v7 · accept → pay, cancel requests, non-delivery, refunds
        if (!ended) AgreementCancelSection(agreement: agreement),
        if (ended) ...[RefundStatusTile(agreementId: id), Gap(Dimens.spacing.sp12)],
        Row(children: [
          if (physical && funded) ...[chip(v5icons.PhosphorIcons.truck(), tr.delivery, () => DeliveryRoute(id: id).push(context)), Gap(Dimens.spacing.sp8)],
          chip(v5icons.PhosphorIcons.chatCircleDots(), tr.chat, () => AgreementChatRoute(id: id).push(context)),
          if (funded) ...[Gap(Dimens.spacing.sp8), chip(v5icons.PhosphorIcons.warningCircle(), agreement.status == AgreementStatus.disputed ? tr.dispute : tr.problem, () => DisputeRoute(id: id).push(context))],
        ]),
        // v6 F6 · trusted person (buyer, physical goods, money held, not disputed)
        if (isBuyer && physical && funded && agreement.status != AgreementStatus.disputed) ...[
          Gap(Dimens.spacing.sp12),
          TrustedPersonCard(agreement: agreement, onSetup: () => TrustedPersonRoute(id: id, $extra: agreement).push(context)),
        ],
        // v6 F7 · receipt
        if (hasReceipt)
          Align(alignment: Alignment.centerLeft, child: TextButton.icon(
            onPressed: () => ReceiptRoute(id: id, counterparty: '${other?.firstName ?? ''} ${other?.lastName ?? ''}'.trim().isEmpty ? tr.otherParty : '${other?.firstName ?? ''} ${other?.lastName ?? ''}'.trim()).push(context),
            icon: v5icons.PhosphorIcon(v5icons.PhosphorIcons.receipt(), size: 18),
            label: Text(tr.receipt),
          )),
      ]),
    );
  }
}
