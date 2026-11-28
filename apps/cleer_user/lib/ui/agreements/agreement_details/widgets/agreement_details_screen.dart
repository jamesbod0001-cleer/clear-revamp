import 'package:cleer/domain/policies/agreement_action_policy.dart';
import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/ui/preview/guest_gate.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/agreements/agreement_details/widgets/rate_counterparty_sheet.dart';
import 'package:cleer/ui/agreements/agreement_details/widgets/link_security_sheet.dart';
import 'package:cleer/ui/agreements/agreement_details/widgets/split_payout_sheet.dart';
import 'package:cleer/ui/trusted/trusted_person_screens.dart';
import 'package:cleer/ui/delivery/widgets/delivery_screen.dart' show statusText;
import 'package:cleer_core/models/v5/v5_models.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/ui/agreements/agreement_details/widgets/awaiting_response_card.dart';
import 'package:cleer_api/cleer_api.dart' show growthRepositoryProvider;
import 'package:cleer/routing/routes.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart' as v5icons;
import 'package:cleer/domain/providers/dispute/dispute_provider.dart';
import 'package:cleer/ui/cancel/cancel_widgets.dart';
import 'package:cleer/ui/agreements/agreement_details/widgets/dynamic_agreement_header.dart';
import 'package:cleer/ui/agreements/agreement_details/widgets/issue_status_timeline.dart';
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
import 'package:share_plus/share_plus.dart';
import 'package:cleer/config/assets.gen.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:gap/gap.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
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

    if (agreementUsesAcceptanceRoute(agreement!, user?.id) &&
        !ref.watch(guestModeProvider)) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) AcceptAgreementRoute(shortCode: agreement.shortCode).go(context);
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
          backgroundColor: context.color.secondary,
          foregroundColor: context.color.background,
          automaticallyImplyLeading: false,
          titleSpacing: Dimens.padding.p18,
          toolbarHeight: 236,
          flexibleSpace: Opacity(
            opacity: .7,
            child: DecoratedBox(
              decoration: BoxDecoration(
                image: DecorationImage(image: Assets.images.onboardingBackground.provider(), fit: BoxFit.cover),
              ),
            ),
          ),
          title: Builder(builder: (context) {
            final me = user?.id;
            final other = (agreement.senderId ?? agreement.sender?.id) == me ? agreement.recipient : agreement.sender;
            final otherName = agreement.counterpartyName(user);
            String ini(User? u) => [u?.firstName, u?.lastName]
                .where((x) => x != null && x.isNotEmpty)
                .map((x) => x![0].toUpperCase())
                .join();
            final c = context.color;
            return Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Gap(Dimens.spacing.sp6),
                Row(children: [
                  IconButton(
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                    onPressed: () => context.canPop() ? context.pop() : AgreementsRoute().go(context),
                    icon: PhosphorIcon(v5icons.PhosphorIconsRegular.arrowLeft, color: c.background, size: 22),
                  ),
                  Expanded(
                    child: Center(
                      child: Text('#${agreement.shortCode}', style: context.typo.bodySmall.copyWith(color: c.blue300)),
                    ),
                  ),
                  if (agreement.id != null && agreement.chatAccepted)
                    IconButton(
                      padding: EdgeInsets.zero,
                      constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                      onPressed: () => guestGuard(context, ref, () => AgreementChatRoute(id: agreement.id!).push(context)),
                      icon: Stack(clipBehavior: Clip.none, children: [
                        PhosphorIcon(v5icons.PhosphorIconsRegular.chatCircleDots, color: c.background, size: 22),
                        Positioned(
                          top: -2,
                          right: -4,
                          child: Container(width: 9, height: 9, decoration: BoxDecoration(color: const Color(0xFF60E491), shape: BoxShape.circle, border: Border.all(color: const Color(0xFF030551), width: 2))),
                        ),
                      ]),
                    ),
                  IconButton(
                    padding: EdgeInsets.zero,
                    constraints: const BoxConstraints(minWidth: 32, minHeight: 32),
                    onPressed: () => SharePlus.instance.share(ShareParams(text: agreement.shareLink)),
                    icon: PhosphorIcon(v5icons.PhosphorIconsRegular.shareNetwork, color: c.background, size: 22),
                  ),
                ]),
                Gap(Dimens.spacing.sp8),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
                  decoration: BoxDecoration(color: _darkPill(agreement.status).$1, borderRadius: BorderRadius.circular(20)),
                  child: Text(
                    tr.statusDotCategory(agreement.getStatusText(context), _sentence(agreement.category.label)),
                    style: TextStyle(fontSize: 12, height: 1.3, color: _darkPill(agreement.status).$2),
                  ),
                ),
                Gap(Dimens.spacing.sp8),
                Text(
                  '${l10n.nairaSign}${NumberFormat('#,###.##').format(agreement.amount)}',
                  style: context.typo.headlineMedium.copyWith(color: c.background, fontSize: 36),
                ),
                Gap(Dimens.spacing.sp2),
                Text(agreement.description,
                    style: context.typo.bodyMedium.copyWith(color: c.blue200), maxLines: 1, overflow: TextOverflow.ellipsis),
                Gap(Dimens.spacing.sp12),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(
                    color: c.background.withValues(alpha: .07),
                    border: Border.all(color: c.blue200.withValues(alpha: .18)),
                    borderRadius: BorderRadius.circular(12),
                  ),
                  child: Row(children: [
                    SizedBox(
                      width: 52,
                      height: 30,
                      child: Stack(children: [
                        CircleAvatar(
                          radius: 15,
                          backgroundColor: c.primaryBlueLight,
                          child: Text(ini(user), style: context.typo.labelSmall.copyWith(color: c.secondary, fontSize: 11)),
                        ),
                        Positioned(
                          left: 22,
                          child: CircleAvatar(
                            radius: 15,
                            backgroundColor: c.green400,
                            child: Text(ini(other), style: context.typo.labelSmall.copyWith(color: c.green1000, fontSize: 11)),
                          ),
                        ),
                      ]),
                    ),
                    const Gap(8),
                    Expanded(
                      child: Text(
                        (agreement.senderId ?? agreement.sender?.id) == me ? tr.youPayName(otherName) : tr.namePaysYou(otherName),
                        style: context.typo.bodySmall.copyWith(color: c.outline),
                      ),
                    ),
                    if (agreement.id != null) _TrustChip(agreementId: agreement.id!, name: otherName.split(' ').first),
                  ]),
                ),
              ],
            );
          }),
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
                        const Gap(18),
                        // Prototype order: trusted person first, then the action card.
                        if ((agreement.senderId ?? agreement.sender?.id) == user?.id &&
                            agreement.category == AgreementCategory.physicalGoods &&
                            const [AgreementStatus.funded, AgreementStatus.inProgress, AgreementStatus.readyForRelease].contains(agreement.status) &&
                            agreement.id != null) ...[
                          TrustedPersonCard(agreement: agreement, onSetup: () => guestGuard(context, ref, () => TrustedPersonRoute(id: agreement.id!, $extra: agreement).push(context))),
                          const Gap(18),
                        ],
                        DynamicAgreementHeader(
                          agreement: agreement,
                          currentUser: user,
                        ),
                        // v5 — delivery, chat, dispute entry points
                        _V5AgreementActions(agreement: agreement, userId: user?.id),
                        if (pendingAgreementAwaitsOtherParty(agreement, user?.id)) ...[
                          Gap(Dimens.spacing.sp16),
                          AwaitingResponseCard(
                            agreement: agreement,
                            counterpartyName: agreement.counterpartyName(ref.read(userProfileProvider).value),
                            onSendReminder: () async {
                              await sendAgreementReminder(ref.read(growthRepositoryProvider), agreement.id!);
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
                          Gap(
                            agreement.category == .physicalGoods
                                ? Dimens.spacing.sp24
                                : Dimens.spacing.sp16,
                          ),
                        ] else if (![
                          AgreementStatus.released,
                        ].contains(agreement.status))
                          Gap(Dimens.spacing.sp48),
                        // One-time deals use the prototype's simple timeline; staged deals keep the detailed one.
                        if (agreement.disbursementType != DisbursementType.milestones)
                          _ProtoTimeline(agreement: agreement, history: agreementStatusHistoryState.value ?? const [], me: user)
                        else
                        if (![AgreementStatus.cancelled, AgreementStatus.rejected].contains(agreement.status))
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
                                    agreement.payoutDestination == null ? '—' : '${agreement.payoutDestination?.bankName} - ${agreement.payoutDestination?.accountName}',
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
                                    (agreement.senderId ?? agreement.sender?.id) == user?.id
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
                                      agreement.expectedReleaseDate == null
                                          ? '—'
                                          : DateFormat('dd/MM/yyyy').format(agreement.expectedReleaseDate!),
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
                        //       (((agreement.senderId ?? agreement.sender?.id) == user?.id)
                        //           ? [
                        //               AgreementStatus.readyForRelease,
                        //             ].contains(agreement.status)
                        //           : [
                        //               AgreementStatus.inProgress,
                        //             ].contains(agreement.status))
                        //       ? () {}
                        //       : null,
                        //   child: Text(
                        //     (agreement.senderId ?? agreement.sender?.id) == user?.id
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
class _V5AgreementActions extends ConsumerWidget {
  const _V5AgreementActions({required this.agreement, required this.userId});
  final Agreement agreement;
  final String? userId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = agreement.id;
    if (id == null) return const SizedBox.shrink();
    const live = [AgreementStatus.funded, AgreementStatus.inProgress, AgreementStatus.readyForRelease, AgreementStatus.disputed];
    final funded = live.contains(agreement.status);
    final physical = agreement.category == AgreementCategory.physicalGoods;
    final isParticipant = agreement.participants?.contains(userId) ?? false;
    if (!isParticipant) return const SizedBox.shrink();
    void guarded(VoidCallback a) => guestGuard(context, ref, a);
    Widget chip(IconData icon, String label, VoidCallback action) => Expanded(
          child: OutlinedButton.icon(
            onPressed: () => guarded(action),
            icon: v5icons.PhosphorIcon(icon, size: 18),
            label: Text(label, overflow: TextOverflow.ellipsis),
            style: OutlinedButton.styleFrom(padding: const EdgeInsets.symmetric(vertical: 12)),
          ),
        );
    final isBuyer = (agreement.senderId ?? agreement.sender?.id) == userId;
    final inspection = isBuyer && physical &&
            agreement.status == AgreementStatus.readyForRelease &&
            agreement.releaseEligibleAt != null
        ? ref.watch(agreementDeliveryProvider(id)).value
        : null;
    final hasReceipt = funded || const [AgreementStatus.released, AgreementStatus.cancelled, AgreementStatus.rejected].contains(agreement.status);
    final ended = const [AgreementStatus.cancelled, AgreementStatus.rejected].contains(agreement.status);
    final rating = agreement.status == AgreementStatus.released ? ref.watch(completedDealRatingProvider(id)).value : null;
    return Padding(
      padding: EdgeInsets.only(top: Dimens.spacing.sp16),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        // v7 · accept → pay, cancel requests, non-delivery, refunds
        if (!ended) AgreementCancelSection(agreement: agreement),
        if (ended) ...[RefundStatusTile(agreementId: id), Gap(Dimens.spacing.sp12)],
        if (funded) ...[
          _DetailsLinkTile(
            danger: true,
            icon: v5icons.PhosphorIconsBold.arrowCounterClockwise,
            title: tr.detailsCancelRefund,
            subtitle: tr.detailsCancelRefundSub,
            onTap: () => guarded(() => showModalBottomSheet<void>(
                  context: context,
                  showDragHandle: true,
                  isScrollControlled: true,
                  backgroundColor: const Color(0xFFFAFAFA),
                  builder: (c) => SafeArea(
                    child: SingleChildScrollView(
                      padding: const EdgeInsets.fromLTRB(18, 0, 18, 24),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, mainAxisSize: MainAxisSize.min, children: [
                        Text(tr.detailsCancelRefund, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600, height: 1.3, color: Color(0xFF1C211C))),
                        const Gap(12),
                        AgreementCancelSection(agreement: agreement),
                        RefundStatusTile(agreementId: id),
                      ]),
                    ),
                  ),
                )),
          ),
          Gap(Dimens.spacing.sp8),
        ],
        if (physical && funded) ...[
          _DetailsLinkTile(
            dark: true,
            icon: v5icons.PhosphorIconsDuotone.path,
            title: tr.detailsTrackTransaction,
            subtitle: _trackSummary(ref.watch(agreementDeliveryProvider(id)).value?.shipment, isSeller: !isBuyer),
            onTap: () => guarded(() => DeliveryRoute(id: id).push(context)),
          ),
          Gap(Dimens.spacing.sp8),
        ],
        if (agreement.chatAccepted) ...[
          _DetailsLinkTile(
            icon: v5icons.PhosphorIconsFill.chatCircleDots,
            title: tr.detailsChatWith(agreement.counterpartyName(ref.read(userProfileProvider).value).split(' ').first),
            subtitle: tr.detailsChatSub,
            onTap: () => guarded(() => AgreementChatRoute(id: id).push(context)),
          ),
          Gap(Dimens.spacing.sp8),
        ],
        // The inspection card already carries Report issue; show this entry point in the other funded states.
        if (funded && !(inspection != null)) Row(children: [
          chip(v5icons.PhosphorIconsRegular.warningCircle, agreement.status == AgreementStatus.disputed ? tr.dispute : tr.detailsReportProblem, () => DisputeRoute(id: id).push(context)),
        ]),
        if ((agreement.recipientId ?? agreement.recipient?.id) == userId &&
            agreement.disbursementType == DisbursementType.oneTime &&
            agreement.currency == 'NGN' &&
            (funded || agreement.status == AgreementStatus.processingRelease || agreement.status == AgreementStatus.released))
          TextButton.icon(
            onPressed: () => guarded(() => showSplitPayouts(context, id)),
            icon: const Icon(Icons.call_split),
            label: Text(tr.splitPayouts),
          ),
        if (rating?['receivedStars'] case final int stars)
          Text(tr.dealReceivedRating(stars)),
        if (rating?['available'] == true || rating?['editable'] == true)
          OutlinedButton.icon(
            onPressed: () => guarded(() => RateCounterpartySheet.show(context,
              agreement: agreement,
              initialStars: rating?['ownStars'] as int? ?? 0,
              initialTags: (rating?['ownTags'] as List?)?.cast<String>() ?? const [],
            )),
            icon: const Icon(Icons.star_outline),
            label: Text(rating?['editable'] == true ? tr.editDealRating : tr.rateCompletedDeal),
          ),
        // v6 F7 · receipt
        if (hasReceipt)
          Align(alignment: Alignment.centerLeft, child: TextButton.icon(
            onPressed: () => guarded(() => ReceiptRoute(id: id, counterparty: agreement.counterpartyName(ref.read(userProfileProvider).value)).push(context)),
            icon: v5icons.PhosphorIcon(v5icons.PhosphorIconsRegular.receipt, size: 18),
            label: Text(tr.receipt),
          )),
      ]),
    );
  }
}


String _trackSummary(Shipment? s, {required bool isSeller}) {
  if (s == null || !s.isActive && s.status != ShipmentStatus.confirmed) return isSeller ? tr.detailsTrackSellerStart : tr.detailsTrackWaiting;
  final how = switch (s.method) {
    DeliveryMethod.courier => s.provider == null || s.provider == 'mock' ? tr.courier : s.provider!,
    DeliveryMethod.rider => s.riderName ?? tr.rider,
    DeliveryMethod.bus => s.busCompany ?? tr.bus,
    DeliveryMethod.meetup => s.meetupPlace?.name ?? tr.meetup,
  };
  return '$how · ${statusText(s.status)}';
}

/// Full-width row on the details screen that opens tracking or chat.
class _DetailsLinkTile extends StatelessWidget {
  const _DetailsLinkTile({required this.icon, required this.title, required this.subtitle, required this.onTap, this.dark = false, this.danger = false});
  final bool dark, danger;
  final IconData icon;
  final String title, subtitle;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Material(
        color: dark ? const Color(0xFF030551) : Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: dark ? BorderSide.none : const BorderSide(color: Color(0xFFE2E3E4))),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(color: dark ? const Color(0x2460E491) : (danger ? const Color(0xFFFBEEF2) : const Color(0xFFEBF1FC)), borderRadius: BorderRadius.circular(12)),
                child: Center(child: v5icons.PhosphorIcon(icon, size: 19, color: dark ? const Color(0xFF60E491) : (danger ? const Color(0xFF9F1B1D) : const Color(0xFF030551)))),
              ),
              const Gap(12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, height: 1.3, color: dark ? const Color(0xFFFAFAFA) : const Color(0xFF1C211C))),
                  const Gap(1),
                  Text(subtitle, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w400, height: 1.35, color: dark ? const Color(0xFFA3B1CC) : const Color(0xFF6D716D))),
                ]),
              ),
              v5icons.PhosphorIcon(v5icons.PhosphorIconsBold.caretRight, size: 13, color: dark ? const Color(0xFF8799BB) : const Color(0xFFB3B5B3)),
            ]),
          ),
        ),
      );
}

/// Status pill colours on the navy header, as in the prototype.
(Color, Color) _darkPill(AgreementStatus s) => switch (s) {
      AgreementStatus.draft || AgreementStatus.awaitingRecipient || AgreementStatus.awaitingFunding => (const Color(0x33EBDBC7), const Color(0xFFEBDBC7)),
      AgreementStatus.disputed => (const Color(0x2EFBEEF2), const Color(0xFFF7C9D2)),
      AgreementStatus.released => (const Color(0x2E60E491), const Color(0xFF80EAA8)),
      AgreementStatus.cancelled || AgreementStatus.rejected => (const Color(0x1FFAFAFA), const Color(0xFFE2E3E4)),
      _ => (const Color(0x2E62AFFF), const Color(0xFFC0DFFF)),
    };

String _sentence(String label) => label.isEmpty ? label : label[0] + label.substring(1).toLowerCase();

/// The other party's public Cleer record: completed deals, disputes lost, ID check. Hidden if it can't be loaded.
final counterpartyRecordProvider = FutureProvider.autoDispose.family<Map<String, dynamic>?, String>((ref, agreementId) async {
  if (ref.watch(guestModeProvider)) return {'found': true, 'trustScore': 88, 'completedCount': 14, 'lostDisputes': 0, 'verified': true, 'memberSince': '2025-11-02'};
  try {
    final r = await runGrowth(ref.watch(growthRepositoryProvider), 'counterpartyRecord', {'agreementId': agreementId});
    return r is Map && r['found'] == true ? Map<String, dynamic>.from(r) : null;
  } catch (_) {
    return null;
  }
});

class _TrustChip extends ConsumerWidget {
  const _TrustChip({required this.agreementId, required this.name});
  final String agreementId, name;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final r = ref.watch(counterpartyRecordProvider(agreementId)).value;
    if (r == null || r['trustScore'] == null) return const SizedBox.shrink();
    final deals = (r['completedCount'] as num?)?.toInt() ?? 0;
    final lost = (r['lostDisputes'] as num?)?.toInt() ?? 0;
    final verified = r['verified'] == true;
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          const v5icons.PhosphorIcon(v5icons.PhosphorIconsDuotone.shootingStar, size: 13, color: Color(0xFF60E491)),
          const Gap(3),
          Text('${r['trustScore']}', style: const TextStyle(fontSize: 12, height: 1.3, color: Color(0xFF60E491))),
        ]),
      ),
      onTap: () => showModalBottomSheet<void>(
        context: context,
        showDragHandle: true,
        backgroundColor: Colors.white,
        builder: (c) => SafeArea(
          child: Padding(
            padding: const EdgeInsets.fromLTRB(20, 0, 20, 20),
            child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(tr.detailsRecordOf(name), style: c.typo.titleMedium),
              if (r['memberSince'] != null) Text(tr.bizCheckSince('${r['memberSince']}'), style: c.typo.bodySmall.copyWith(color: c.color.grey600)),
              const Gap(12),
              KitStats(items: [('$deals', tr.bizCheckDeals), ('$lost', tr.bizCheckLost), (r['trustScore'] == null ? '–' : '${r['trustScore']}', tr.bizCheckTrust)]),
              const Gap(10),
              KitBanner(
                tone: lost > 0 ? KitTone.warn : KitTone.good,
                text: verified ? tr.detailsRecordVerifiedNote : tr.detailsRecordUnverifiedNote,
              ),
            ]),
          ),
        ),
      ),
    );
  }
}


/// The prototype's timeline: done steps in green, the current one ringed in navy, later ones grey.
class _ProtoTimeline extends StatelessWidget {
  const _ProtoTimeline({required this.agreement, required this.history, required this.me});
  final Agreement agreement;
  final List<StatusHistory> history;
  final User? me;

  @override
  Widget build(BuildContext context) {
    final isBuyer = (agreement.senderId ?? agreement.sender?.id) == me?.id;
    final other = agreement.counterpartyName(me).split(' ').first;
    final seller = isBuyer ? other : null;
    final goods = agreement.category == AgreementCategory.physicalGoods;
    final f = DateFormat('d MMM, h:mm a');
    String? at(List<String> names) {
      for (final h in history) {
        if (names.contains(h.newStatus) && h.createdAt != null) return f.format(h.createdAt!.toLocal());
      }
      return null;
    }

    const order = [
      AgreementStatus.draft,
      AgreementStatus.awaitingRecipient,
      AgreementStatus.awaitingFunding,
      AgreementStatus.funded,
      AgreementStatus.inProgress,
      AgreementStatus.readyForRelease,
      AgreementStatus.processingRelease,
      AgreementStatus.released,
    ];
    final st = agreement.status;
    final closed = st == AgreementStatus.cancelled || st == AgreementStatus.rejected;
    // A disputed or closed deal keeps the furthest normal stage it reached.
    var reached = order.indexOf(st);
    if (reached < 0) {
      reached = history.map((h) => order.indexWhere((o) => o.name.toUpperCase() == h.newStatus.replaceAll('_', '').toUpperCase())).fold<int>(st == AgreementStatus.disputed ? 5 : 1, (a, b) => b > a ? b : a);
    }
    final amount = NumberFormat.currency(locale: 'en_NG', symbol: '₦', decimalDigits: 0).format(agreement.amount);
    // (title, meta, stage index at which the step is done)
    final steps = <(String, String, int)>[
      (reached >= 2 ? tr.tlAccepted : tr.tlAcceptWaiting(other), at(['AWAITING_FUNDING', 'FUNDED']) ?? '', 2),
      (reached >= 3 ? tr.tlFunded : tr.tlFundWaiting, reached >= 3 ? [amount, at(['FUNDED'])].whereType<String>().join(' · ') : '', 3),
      (goods ? tr.tlOnTheWay : tr.tlWorkInProgress, at(['IN_PROGRESS', 'READY_FOR_RELEASE']) ?? '', 5),
      (goods ? tr.tlConfirmItem : tr.tlApproveWork, isBuyer ? tr.tlWaitingOnYou : tr.tlWaitingOn(other), 6),
      (seller == null ? tr.tlReleasedToYou : tr.tlReleasedTo(seller), at(['RELEASED']) ?? tr.tlToVerifiedBank, 7),
    ];
    final current = steps.indexWhere((s) => reached < s.$3);
    final rows = <(String, String, int)>[
      // state: 0 done, 1 current, 2 later, 3 bad
      for (final (i, s) in steps.indexed) (s.$1, s.$2, current == -1 || i < current ? 0 : (i == current && !closed && st != AgreementStatus.disputed ? 1 : 2)),
    ];
    if (st == AgreementStatus.disputed) rows.insert(current < 0 ? rows.length : current, (tr.tlIssue, tr.tlIssueSub, 3));
    if (closed) rows.insert(current < 0 ? rows.length : current, (tr.tlCancelled, at(['CANCELLED', 'REJECTED']) ?? '', 3));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(tr.tlTitle, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, height: 1.3, color: Color(0xFF424742))),
      const Gap(12),
      for (final (i, r) in rows.indexed)
        IntrinsicHeight(
          child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            SizedBox(
              width: 22,
              child: Column(children: [
                Container(
                  width: 22,
                  height: 22,
                  decoration: BoxDecoration(
                    shape: BoxShape.circle,
                    color: switch (r.$3) { 0 => const Color(0xFF005833), 3 => const Color(0xFF9F1B1D), _ => Colors.white },
                    border: switch (r.$3) { 1 => Border.all(color: const Color(0xFF030551), width: 2), 2 => Border.all(color: const Color(0xFFE2E3E4), width: 2), _ => null },
                  ),
                  child: Center(
                    child: switch (r.$3) {
                      0 => const v5icons.PhosphorIcon(v5icons.PhosphorIconsBold.check, size: 12, color: Colors.white),
                      3 => const v5icons.PhosphorIcon(v5icons.PhosphorIconsBold.warning, size: 12, color: Colors.white),
                      1 => Container(width: 10, height: 10, decoration: const BoxDecoration(color: Color(0xFF030551), shape: BoxShape.circle)),
                      _ => const SizedBox.shrink(),
                    },
                  ),
                ),
                if (i < rows.length - 1) Expanded(child: Container(width: 2, constraints: const BoxConstraints(minHeight: 14), color: r.$3 == 0 ? const Color(0xFF80EAA8) : const Color(0xFFE2E3E4))),
              ]),
            ),
            const Gap(12),
            Expanded(
              child: Padding(
                padding: EdgeInsets.only(bottom: i < rows.length - 1 ? 14 : 0),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(r.$1, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, height: 1.3, color: switch (r.$3) { 1 => const Color(0xFF030551), 2 => const Color(0xFF9B9E9B), 3 => const Color(0xFF9F1B1D), _ => const Color(0xFF1C211C) })),
                  if (r.$2.isNotEmpty) ...[const Gap(1), Text(r.$2, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w400, height: 1.3, color: Color(0xFF6D716D)))],
                ]),
              ),
            ),
          ]),
        ),
    ]);
  }
}
