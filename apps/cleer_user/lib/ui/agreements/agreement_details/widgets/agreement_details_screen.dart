import 'package:cleer/ui/service/service_deposit_screens.dart' show OrderDealEntry;
import 'package:cleer/ui/storefront/reorder/reorder_screen.dart';
import 'package:cleer/ui/trust/trust_band_ui.dart';
import 'package:cleer/ui/delivery/widgets/delivery_edge_screens.dart' show DealCourierQuiet, DoorReleaseCard, LateReportBanner, SilentBuyerCard, reportDeadline;
import 'package:cleer/ui/disputes/widgets/dispute_money_card.dart' show DecidedDisputeLink;
import 'package:cleer/ui/service/service_code_card.dart';
import 'package:cleer/ui/agreements/agreement_details/widgets/price_proposal_card.dart';
import 'package:cleer/ui/agreements/agreement_details/widgets/paid_locked_card.dart';
import 'package:cleer/ui/agreements/agreement_details/widgets/deal_money_strip.dart';
import 'package:cleer/ui/first_deal/first_deal_done_screen.dart';
import 'package:cleer/ui/agreements/agreement_details/widgets/chat_tile.dart';
import 'package:cleer/ui/payment_problems/payment_problem_screens.dart';
import 'package:cleer/ui/core/widgets/share_text.dart';
import 'package:cleer/ui/agreements/agreement_details/widgets/release_funds_bottom_sheet.dart';
import 'package:cleer/domain/policies/agreement_action_policy.dart';
import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/ui/preview/guest_gate.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/core/format/naira.dart';
import 'package:cleer/ui/agreements/agreement_details/widgets/rate_prompt.dart';
import 'package:cleer/ui/agreements/agreement_details/widgets/rate_counterparty_sheet.dart';
import 'package:cleer/ui/agreements/agreement_details/widgets/link_security_sheet.dart';
import 'package:cleer/ui/agreements/agreement_details/widgets/split_payout_sheet.dart';
import 'package:cleer/ui/trusted/trusted_person_screens.dart';
import 'package:cleer/ui/delivery/widgets/delivery_screen.dart' show statusText;
import 'package:cleer/ui/delivery/widgets/door_widgets.dart' show PartSplitNote;
import 'package:cleer/ui/delivery/widgets/door_pay.dart' show DoorPayCard, showAlreadyPaid;
import 'package:cleer_core/models/v5/v5_models.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/ui/agreements/agreement_details/widgets/awaiting_response_card.dart';
import 'package:cleer_api/cleer_api.dart' show growthRepositoryProvider;
import 'package:cleer/routing/routes.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart' as v5icons;
import 'package:cleer/domain/providers/dispute/dispute_provider.dart';
import 'package:cleer/ui/abroad/abroad_screens.dart' show AbroadCheckCard;
import 'package:cleer/ui/cancel/cancel_widgets.dart';
import 'package:cleer/ui/get_paid/get_paid_screens.dart' show PayoutFailedBanner;
import 'package:cleer/domain/providers/v7/cancel_providers.dart';
import 'package:cleer/ui/agreements/agreement_details/widgets/dynamic_agreement_header.dart';
import 'package:cleer/ui/agreements/agreement_details/widgets/issue_status_timeline.dart';
import 'package:cleer/ui/core/extensions/error_ui_extensions.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer/ui/agreements/item_identity/item_identity_widgets.dart';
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
import 'package:flutter/rendering.dart' show RenderShiftedBox, BoxParentData;
import 'package:flutter/services.dart';
import 'package:gap/gap.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:skeletonizer/skeletonizer.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';

class AgreementDetailsScreen extends ConsumerWidget {
  const AgreementDetailsScreen({
    super.key,
    required this.agreementId,
    this.initialAgreement,
    this.linkAction,
    this.linkTab,
    this.linkVisit,
  });

  final String agreementId;
  final Agreement? initialAgreement;
  /// `?action=pay|release|receipt` and `?tab=delivery` from a link (WhatsApp). Run once per visit ([linkVisit]).
  final String? linkAction;
  final String? linkTab;
  final String? linkVisit;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final user = ref.watch(userProfileProvider).value;

    final state = ref.watch(agreementDetailsViewModelProvider(agreementId));

    final agreement = state.value ?? initialAgreement;

    if (agreement == null && state.isLoading) {
      return const Center(child: CircularProgressIndicator(color: AppColors.brandDeep));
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
        // A "pay" link for a deal the buyer still has to accept goes through the existing accept-and-pay step.
        if (context.mounted) AcceptAgreementRoute(shortCode: agreement.shortCode, action: linkAction == 'pay' ? 'accept' : null).go(context);
      });
      return const Center(child: CircularProgressIndicator(color: AppColors.brandDeep));
    }


    final agreementStatusHistoryState = ref.watch(
      agreementStatusHistoryProvider(agreement.id!),
    );

    // While the deal is being re-read (the other person did something, or an action just finished) the page stays as
    // it is and the new details replace the old when they arrive. Swapping the whole page for a spinner flashed on
    // every change and threw away whatever was open on it, so a sheet's result had nowhere to land.

    return AppOfflineBannerWrapper(
      child: Scaffold(
        backgroundColor: Colors.white,
        appBar: AppBar(
          backgroundColor: Colors.white,
          surfaceTintColor: Colors.transparent,
          foregroundColor: AppColors.secondary,
          elevation: 0,
          scrolledUnderElevation: 0,
          automaticallyImplyLeading: false,
          centerTitle: true,
          leading: IconButton(
            onPressed: () => context.canPop() ? context.pop() : AgreementsRoute().go(context),
            icon: const PhosphorIcon(v5icons.PhosphorIconsRegular.arrowLeft, color: AppColors.secondary, size: 22),
          ),
          title: Text('#${agreement.shortCode}', style: context.typo.bodySmall.copyWith(color: AppColors.grey700)),
          actions: [
            // Chat is opened from its row on the page, which also says when a message has come in. The icon that used
            // to sit here carried a dot that was always on, whether or not there was anything to read.
            IconButton(
              onPressed: () => shareText(context, agreement.shareLink),
              icon: const PhosphorIcon(v5icons.PhosphorIconsRegular.shareNetwork, color: AppColors.secondary, size: 22),
            ),
            const Gap(6),
          ],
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
                        _DealHeader(agreement: agreement, user: user),
                        // Where the money is, the same strip both people see, and any payment problem on the deal.
                        if (agreement.participants?.contains(user?.id) ?? false) ...[
                          _GapAbove(child: _DealMoney(agreement: agreement, userId: user?.id)),
                          if (agreement.id != null) _GapAbove(child: PaymentIssueBanner(agreement: agreement)),
                          if (agreement.id != null && agreement.status == AgreementStatus.awaitingFunding && (agreement.senderId ?? agreement.sender?.id) == user?.id)
                            _GapAbove(child: DebitedLink(agreement: agreement)),
                          if (agreement.id != null && (agreement.senderId ?? agreement.sender?.id) == user?.id)
                            _GapAbove(child: LateReportBanner(agreement: agreement)),
                          // The buyer of a parcel shipped abroad, once it arrives: what to check before releasing (Abroad-8-Check).
                          if (agreement.id != null && agreement.shippedAbroad && agreement.status == AgreementStatus.readyForRelease && (agreement.senderId ?? agreement.sender?.id) == user?.id)
                            _GapAbove(child: AbroadCheckCard(agreement: agreement, deliveredAt: ref.watch(agreementDeliveryProvider(agreement.id!)).value?.shipment?.deliveredAt)),
                          // The seller, after delivery: no need to chase a buyer who hasn't confirmed.
                          if (agreement.id != null && (agreement.recipientId ?? agreement.recipient?.id) == user?.id)
                            _GapAbove(child: SilentBuyerCard(agreement: agreement, shipment: agreement.status == AgreementStatus.readyForRelease && agreement.category == AgreementCategory.physicalGoods ? ref.watch(agreementDeliveryProvider(agreement.id!)).value?.shipment : null)),
                          // The seller, after a handover with the buyer's code (Cash-2-Door): when the payout goes.
                          if (agreement.id != null && (agreement.recipientId ?? agreement.recipient?.id) == user?.id)
                            _GapAbove(child: DoorReleaseCard(agreement: agreement)),
                          // The seller, before the money is in: a bank alert or a screenshot is not payment.
                          if (agreement.status == AgreementStatus.awaitingFunding && (agreement.recipientId ?? agreement.recipient?.id) == user?.id)
                            _GapAbove(child: FakeAlertWarning(agreementId: agreement.id)),
                          // Pay on delivery by QR: the buyer chooses to pay at the door; the seller opens the door screen.
                          if (agreement.status == AgreementStatus.awaitingFunding)
                            _GapAbove(child: DoorPayCard(agreement: agreement, userId: user?.id)),
                          if (agreement.id != null) _GapAbove(child: DecidedDisputeLink(agreement: agreement)),
                          if (agreement.id != null) _GapAbove(child: DealCourierQuiet(agreement: agreement, isBuyer: (agreement.senderId ?? agreement.sender?.id) == user?.id)),
                        ],
                        // Every block under the header sits 16 px below what is above it, and takes no room at all
                        // when it has nothing to show (_GapAbove), so the first visible item is always 16 px down.
                        // Prototype order: trusted person first, then the action card.
                        if ((agreement.senderId ?? agreement.sender?.id) == user?.id &&
                            (agreement.category == AgreementCategory.physicalGoods || agreement.serviceLocation == 'onSiteInNigeria' || agreement.trustedPersonDraft != null) &&
                            const [AgreementStatus.funded, AgreementStatus.inProgress, AgreementStatus.readyForRelease].contains(agreement.status) &&
                            agreement.id != null) ...[
                          _GapAbove(child: TrustedPersonCard(agreement: agreement, onSetup: () => guestGuard(context, ref, () => TrustedPersonRoute(id: agreement.id!, $extra: agreement).push(context)))),
                        ],
                        _GapAbove(
                          child: DynamicAgreementHeader(
                            agreement: agreement,
                            currentUser: user,
                          ),
                        ),
                        // v5 — delivery, chat, dispute entry points
                        _GapAbove(child: _V5AgreementActions(agreement: agreement, userId: user?.id)),
                        if (linkAction != null || linkTab != null)
                          _LinkActionRunner(agreement: agreement, userId: user?.id, action: linkAction, tab: linkTab,
                              visit: linkVisit ?? '${agreement.id}:$linkAction:$linkTab'),
                        // The seller asked for a different price: the buyer agrees or keeps theirs.
                        if (pendingAgreementAwaitsOtherParty(agreement, user?.id))
                          if (ref.watch(cancelOptionsProvider(agreement.id!)).value case final o? when o.isBuyer && o.proposedAmount != null)
                            PriceProposalCard(agreement: agreement, proposed: o.proposedAmount!, note: o.proposalNote),
                        if (pendingAgreementAwaitsOtherParty(agreement, user?.id)) ...[
                          // The one waiting card (with the one link to share, for whoever has to send it). While the
                          // seller prices delivery the cancel section's card says so instead.
                          if (!(agreement.hasDeliveryAddress && agreement.deliveryChoice == null && ref.watch(cancelOptionsProvider(agreement.id!)).value?.acceptedAt != null))
                          Builder(builder: (context) {
                            final o = ref.watch(cancelOptionsProvider(agreement.id!)).value;
                            final iAmBuyer = (agreement.senderId ?? agreement.sender?.id) == user?.id;
                            final realName = iAmBuyer ? (agreement.recipientName ?? agreement.recipient?.fullName) : (agreement.senderName ?? agreement.sender?.fullName);
                            final name = realName?.trim().isNotEmpty == true ? realName!.trim().split(' ').first : null;
                            final (title, body, share) = awaitingCardCopy(agreement, me: user?.id, name: name, acceptBy: o?.acceptBy, payBy: o?.payBy, acceptedAt: o?.acceptedAt);
                            return Padding(
                              padding: EdgeInsets.only(top: Dimens.spacing.sp16),
                              child: AwaitingResponseCard(
                                agreement: agreement,
                                counterpartyName: agreement.counterpartyName(ref.read(userProfileProvider).value),
                                title: title,
                                body: body,
                                showShare: share,
                                onSendReminder: () async {
                                  await sendAgreementReminder(ref.read(growthRepositoryProvider), agreement.id!);
                                },
                              ),
                            );
                          }),
                          if (canManageAgreementLink(agreement, user?.id)) TextButton.icon(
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
                                  locked: st['locked'] as bool? ?? st['lockedToMasked'] != 'Not locked',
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
                        // What the other person sees on their own screen right now.
                        if (agreement.participants?.contains(user?.id) ?? false) _GapAbove(child: _DealMirror(agreement: agreement, userId: user?.id)),
                        // The link to share lives on the waiting card above, shown only to whoever has to send it.
                        if ([
                          AgreementStatus.awaitingFunding,
                          AgreementStatus.awaitingRecipient,
                        ].contains(agreement.status)) ...[
                          Gap(Dimens.spacing.sp24),
                        ] else if (![
                          AgreementStatus.released,
                        ].contains(agreement.status))
                          Gap(Dimens.spacing.sp48),
                        // One-time deals use the prototype's simple timeline; staged deals keep the detailed one.
                        if (agreement.disbursementType != DisbursementType.milestones)
                          _ProtoTimeline(agreement: agreement, history: agreementStatusHistoryState.value ?? const [], me: user,
                              meetup: agreement.category == AgreementCategory.physicalGoods && agreement.id != null &&
                                  const [AgreementStatus.funded, AgreementStatus.inProgress, AgreementStatus.readyForRelease, AgreementStatus.processingRelease, AgreementStatus.released, AgreementStatus.disputed].contains(agreement.status) &&
                                  ref.watch(agreementDeliveryProvider(agreement.id!)).value?.shipment?.kind == DeliveryKind.meetup)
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
                                  l10n.fundsWillBeSentTo,
                                  style: context.typo.bodyMedium.copyWith(
                                    fontWeight: AppFontWeights.regular,
                                    color: context.color.grey600,
                                  ),
                                ),
                                Gap(Dimens.spacing.sp28),
                                Expanded(
                                  child: Text(
                                    paidToLine(agreement, isSeller: (agreement.recipientId ?? agreement.recipient?.id) == user?.id),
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
                            if (agreement.payoutDestination != null || agreement.payeeLast4 != null)
                            Row(
                              mainAxisAlignment: .spaceBetween,
                              children: [
                                Text(
                                  l10n.detailsAccountNumber,
                                  style: context.typo.bodyMedium.copyWith(
                                    fontWeight: AppFontWeights.regular,
                                    color: context.color.grey600,
                                  ),
                                ),
                                Gap(Dimens.spacing.sp28),
                                Expanded(
                                  child: Text(
                                    paidToNumber(agreement, isSeller: (agreement.recipientId ?? agreement.recipient?.id) == user?.id),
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
                                  tr.paymentFee,
                                  style: context.typo.bodyMedium.copyWith(
                                    fontWeight: AppFontWeights.regular,
                                    color: context.color.grey600,
                                  ),
                                ),
                                Gap(Dimens.spacing.sp28),
                                Expanded(
                                  child: Text(
                                    naira(agreement.breakdown.fee),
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
                                    _sentence(agreement.category.label),
                                    style: context.typo.bodyMedium.copyWith(
                                      fontWeight: AppFontWeights.regular,
                                    ),
                                    textAlign: .end,
                                    overflow: .ellipsis,
                                  ),
                                ),
                              ],
                            ),
                            // Prototype: who pays, and whether the money is in escrow yet.
                            for (final r in [
                              (l10n.payerLabel, (agreement.senderId ?? agreement.sender?.id) == user?.id ? l10n.youBuyerParens : agreement.counterpartyName(user)),
                              if (paymentStatusText(l10n, agreement.status) case final payment?) (l10n.paymentLabel, payment),
                            ])
                              Row(
                                mainAxisAlignment: .spaceBetween,
                                children: [
                                  Text(r.$1, style: context.typo.bodyMedium.copyWith(fontWeight: AppFontWeights.regular, color: context.color.grey600)),
                                  Gap(Dimens.spacing.sp28),
                                  Expanded(child: Text(r.$2, style: context.typo.bodyMedium.copyWith(fontWeight: AppFontWeights.regular), textAlign: .end, overflow: .ellipsis)),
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
                                          : DateFormat(agreement.expectedReleaseDate!.year == DateTime.now().year ? 'EEE, d MMM' : 'EEE, d MMM yyyy').format(agreement.expectedReleaseDate!),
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
/// The deal's money strip, for whoever is looking.
class _DealMoney extends ConsumerWidget {
  const _DealMoney({required this.agreement, required this.userId});
  final Agreement agreement;
  final String? userId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final isBuyer = (agreement.senderId ?? agreement.sender?.id) == userId;
    final copy = _moneyCopy(ref, agreement, isBuyer);
    final (buyer, seller) = dealFirstNames(agreement);
    return MoneyStrip(at: copy.at, line: copy.line, buyerName: buyer, sellerName: seller, isBuyer: isBuyer);
  }
}

class _DealMirror extends ConsumerWidget {
  const _DealMirror({required this.agreement, required this.userId});
  final Agreement agreement;
  final String? userId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mirror = _moneyCopy(ref, agreement, (agreement.senderId ?? agreement.sender?.id) == userId).mirror;
    return mirror == null ? const SizedBox.shrink() : MirrorBox(mirror);
  }
}

DealMoneyCopy _moneyCopy(WidgetRef ref, Agreement agreement, bool isBuyer) {
  final id = agreement.id;
  final physical = agreement.category == AgreementCategory.physicalGoods;
  final ended = const [AgreementStatus.cancelled, AgreementStatus.rejected].contains(agreement.status);
  return dealMoneyCopy(agreement,
      isBuyer: isBuyer,
      shipment: id != null && physical && !ended ? ref.watch(agreementDeliveryProvider(id)).value?.shipment : null,
      paid: id != null && ended ? (ref.watch(cancelOptionsProvider(id)).value?.paid ?? 0).toDouble() : 0,
      cancel: switch (id != null && !ended ? ref.watch(cancelOptionsProvider(id)).value?.request : null) {
        final r? => (status: r.status, byMe: r.byMe, respondBy: r.respondBy),
        null => null,
      });
}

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
    final ended = const [AgreementStatus.cancelled, AgreementStatus.rejected].contains(agreement.status);
    // A deal that ended before anyone paid has no receipt: there is nothing to show as paid.
    final hasReceipt = funded || const [AgreementStatus.processingRelease, AgreementStatus.released].contains(agreement.status) ||
        (ended && (ref.watch(cancelOptionsProvider(id)).value?.paid ?? 0) > 0);
    final rating = agreement.status == AgreementStatus.released ? ref.watch(completedDealRatingProvider(id)).value : null;
    // No padding of its own: the page puts the gap above this block, and only when it shows something.
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        // A message has come in: it leads the page until the chat is opened.
        if (agreement.chatAccepted)
          DealChatTile(agreementId: id, otherFirstName: agreement.counterpartyName(ref.read(userProfileProvider).value).split(' ').first,
              place: ChatTilePlace.top, onOpen: () => guarded(() => AgreementChatRoute(id: id).push(context))),
        // A made-to-order deal: the buyer sees the terms agreed before paying; the seller gets the order's own screen.
        if (agreement.orderTerms != null && !ended) ...[OrderDealEntry(agreement: agreement, isBuyer: isBuyer), Gap(Dimens.spacing.sp12)],
        // A phone's IMEI or a car's VIN the seller recorded: the buyer sees it before paying and checks it at
        // handover; the seller can add or change it until the deal is paid. Nothing shows when there is none.
        // The buyer's check buttons sit in the inspection card instead when that card is on the page.
        if (!ended && physical)
          ItemIdentityCard(agreement: agreement, userId: userId, gapBelow: Dimens.spacing.sp12,
              showCheck: !(isBuyer && agreement.status == AgreementStatus.readyForRelease &&
                  agreement.physicalDeliveryContext?.status == PhysicalDeliveryContextStatus.inTransit)),
        // The bank refused the seller's payout: why, and when Cleer tries again (Edge-Payout-Failed).
        if (!isBuyer && agreement.status == AgreementStatus.processingRelease) PayoutFailedBanner(agreementId: id),
        // "What arrived?": the buyer accepted only some items. Both sides see the split before the payout goes.
        if (physical && const [AgreementStatus.processingRelease, AgreementStatus.released].contains(agreement.status))
          if (ref.watch(agreementDeliveryProvider(id)).value?.partSplit case final split?) ...[
            PartSplitNote(split: split, isBuyer: isBuyer, deliveryFee: ref.watch(agreementDeliveryProvider(id)).value?.partOffer?.deliveryFee ?? 0),
            Gap(Dimens.spacing.sp12),
          ],
        // v7 · accept → pay, cancel requests, non-delivery, refunds
        // Before payment the cancel section carries the main card (accept, pay). Once paid, "what happens now" leads
        // and cancelling is a quiet link under it.
        if (!ended && !(physical && funded)) AgreementCancelSection(agreement: agreement),
        if (ended) ...[RefundStatusTile(agreementId: id), Gap(Dimens.spacing.sp12)],
        // Svc-6: a paid one-off service. The customer gives these 4 numbers to the seller when they are happy with the work.
        if (showsServiceCode(agreement, userId)) ...[
          ServiceCodeCard(agreementId: id, sellerName: agreement.counterpartyName(ref.read(userProfileProvider).value).split(' ').first),
          Gap(Dimens.spacing.sp12),
        ],
        // What happens now, for this person, with the one button that moves it on. In a dispute the case card leads, so
        // delivery is just a tracking link.
        // Prototype "Paid & locked": the seller of a paid goods deal, nothing sent yet. It carries the main button.
        if (showsPaidLocked(agreement, isSeller: (agreement.recipientId ?? agreement.recipient?.id) == userId, delivery: ref.watch(agreementDeliveryProvider(id)).value)) ...[
          PaidLockedCard(agreement: agreement, delivery: ref.watch(agreementDeliveryProvider(id)).value!, onShip: () => guarded(() => DeliveryRoute(id: id).push(context))),
          Gap(Dimens.spacing.sp12),
        ] else if (physical && funded && agreement.status != AgreementStatus.disputed) ...[
          _NextStepCard(agreement: agreement, isBuyer: isBuyer, shipment: ref.watch(agreementDeliveryProvider(id)).value?.shipment,
            // An old deal's own step card (package photos, delivery details) sits above with the main button: one per page.
            quiet: DynamicAgreementHeader(agreement: agreement, currentUser: ref.watch(userProfileProvider).value)
                .showsLegacyDeliveryCard(legacyDeliveryStepsApply(agreement, agreement.physicalDeliveryContext == null ? null : ref.watch(agreementDeliveryProvider(id)))),
            onDelivery: () => guarded(() => DeliveryRoute(id: id).push(context))),
          Gap(Dimens.spacing.sp12),
        ],
        if (!ended && physical && funded) AgreementCancelSection(agreement: agreement),
        if (physical && agreement.status == AgreementStatus.disputed) ...[
          _DetailsLinkTile(
            icon: v5icons.PhosphorIconsDuotone.path,
            title: tr.nextTrackButton,
            subtitle: _trackSummary(ref.watch(agreementDeliveryProvider(id)).value?.shipment, isSeller: !isBuyer),
            onTap: () => guarded(() => DeliveryRoute(id: id).push(context)),
          ),
          Gap(Dimens.spacing.sp8),
        ],
        if (agreement.chatAccepted)
          DealChatTile(agreementId: id, otherFirstName: agreement.counterpartyName(ref.read(userProfileProvider).value).split(' ').first,
              place: ChatTilePlace.usual, onOpen: () => guarded(() => AgreementChatRoute(id: id).push(context))),
        // The inspection card already carries Report issue; show this entry point in the other funded states, and to the
        // buyer in the pause after a release, until shortly before the payout (shared/release-pause.ts).
        if ((funded && !(inspection != null)) || (isBuyer && (reportDeadline(agreement)?.isAfter(DateTime.now()) ?? false))) Row(children: [
          chip(v5icons.PhosphorIconsRegular.warningCircle, agreement.status == AgreementStatus.disputed ? tr.dispute : tr.detailsReportProblem, () => DisputeRoute(id: id).push(context)),
        ]),
        if ((agreement.recipientId ?? agreement.recipient?.id) == userId &&
            agreement.disbursementType == DisbursementType.oneTime &&
            agreement.currency == 'NGN' &&
            agreement.status != AgreementStatus.disputed &&
            (funded || agreement.status == AgreementStatus.processingRelease || agreement.status == AgreementStatus.released))
          TextButton.icon(
            onPressed: () => guarded(() => showSplitPayouts(context, id)),
            icon: const Icon(Icons.call_split),
            label: Text(tr.splitPayouts),
          ),
        // Back-2-Reorder: the buyer of a finished shop order can order the same thing again.
        if (isBuyer && agreement.status == AgreementStatus.released) ReorderEntry(agreementId: id),
        // First-4-Done: a first deal opens "First deal done" once (it has its own Rate row). Any other finished deal
        // opens the rating card by itself the first time.
        FirstDealDonePrompt(agreement: agreement, otherwise: rating?['available'] == true ? RatePrompt(agreement: agreement) : null),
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
      ]);
  }
}


/// The "what happens now" card on a paid goods deal: who has paid what, whose step it is, and the one button for it.
class _NextStepCard extends StatelessWidget {
  const _NextStepCard({required this.agreement, required this.isBuyer, required this.shipment, required this.onDelivery, this.quiet = false});
  /// Another card on the page already has the main button, so this one's button is outlined.
  final bool quiet;
  final Agreement agreement;
  final bool isBuyer;
  final Shipment? shipment;
  final VoidCallback onDelivery;

  @override
  Widget build(BuildContext context) {
    final (String title, String body, String? cta, IconData icon) = nextStepCopy(agreement, isBuyer: isBuyer, shipment: shipment);
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: BoxDecoration(color: AppColors.brandTint, borderRadius: BorderRadius.circular(16)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            width: 38, height: 38,
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(12)),
            child: Center(child: v5icons.PhosphorIcon(icon, size: 19, color: AppColors.secondary)),
          ),
          const Gap(12),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(title, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, height: 1.3, color: AppColors.secondary)),
            const Gap(4),
            Text(body, style: const TextStyle(fontSize: 13, height: 1.45, color: AppColors.grey800)),
          ])),
        ]),
        if (cta != null) ...[
          const Gap(14),
          SizedBox(
            height: 46,
            child: quiet
                ? OutlinedButton(
                    style: OutlinedButton.styleFrom(backgroundColor: Colors.white, shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
                    onPressed: onDelivery,
                    child: Text(cta, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
                  )
                : FilledButton(
              style: FilledButton.styleFrom(backgroundColor: AppColors.primary, foregroundColor: AppColors.green1000,
                  shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12))),
              onPressed: onDelivery,
              child: Text(cta, style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600)),
            ),
          ),
        ],
      ]),
    );
  }
}

/// The "what happens now" words for a paid goods deal, for this person and this way of delivering: a meetup is never
/// "on its way", and only a courier Cleer books is "book the courier now". A rider or carrier price the seller entered
/// says so. (title, body, button, icon)
(String, String, String?, IconData) nextStepCopy(Agreement agreement, {required bool isBuyer, Shipment? shipment}) {
  // A first name, or "the buyer" / "the seller" whole when there is no name (never just "the").
  String first(String? name, String fallback) => name == null || name.trim().isEmpty ? fallback : name.trim().split(' ').first;
  final buyer = first(agreement.senderName ?? agreement.sender?.firstName, tr.theBuyer);
  final seller = first(agreement.recipientName ?? agreement.recipient?.firstName, tr.theSeller);
  final s = shipment != null && (shipment.isActive || shipment.status == ShipmentStatus.delivered) ? shipment : null;
  final kind = s?.kind;
  final delivered = agreement.status == AgreementStatus.readyForRelease || s?.status == ShipmentStatus.delivered;
  final meetup = kind == DeliveryKind.meetup;
  final atPark = s?.status == ShipmentStatus.atPark;
  final moving = s != null && const {ShipmentStatus.pickedUp, ShipmentStatus.inTransit, ShipmentStatus.outForDelivery, ShipmentStatus.atPark}.contains(s.status);
  final arranged = s != null && !moving && !delivered;
  final bus = kind == DeliveryKind.bus;
  final see = bus ? tr.nextSeeBusButton : tr.nextSeeDeliveryButton;
  if (isBuyer) {
    if (delivered) return (tr.nextBuyerCheckTitle, tr.nextBuyerCheckBody(seller), tr.nextBuyerCheckButton, v5icons.PhosphorIconsFill.package);
    if (meetup) return (tr.nextBuyerMeetTitle(seller), tr.nextBuyerMeetBody(seller), tr.nextSeeMeetupButton, v5icons.PhosphorIconsFill.handshake);
    if (atPark) return (tr.nextBuyerAtParkTitle, tr.nextBuyerAtParkBody(s!.destinationPark ?? tr.busPark), see, v5icons.PhosphorIconsFill.bus);
    if (moving && bus) return (tr.nextBuyerOnBusTitle, tr.nextBuyerOnBusBody(s.busCompany ?? tr.bus), see, v5icons.PhosphorIconsFill.bus);
    if (moving) return (tr.nextBuyerOnWayTitle, tr.nextBuyerOnWayBody, tr.nextTrackButton, v5icons.PhosphorIconsFill.truck);
    if (arranged) return (tr.nextBuyerArrangedTitle(seller), tr.nextBuyerArrangedBody, see, v5icons.PhosphorIconsFill.truck);
    return (tr.nextBuyerPaidTitle(naira(agreement.amount)), tr.nextBuyerWaitBody(seller), tr.nextSeeDeliveryButton, v5icons.PhosphorIconsFill.lockSimple);
  }
  if (delivered) return (tr.nextSellerDeliveredTitle(buyer), tr.nextSellerOnWayBody(buyer), see, v5icons.PhosphorIconsFill.package);
  if (meetup) return (tr.nextSellerMeetTitle(buyer), tr.nextSellerMeetBody(buyer), tr.nextSeeMeetupButton, v5icons.PhosphorIconsFill.handshake);
  if (moving) return (tr.nextSellerOnWayTitle, tr.nextSellerOnWayBody(buyer), bus ? see : tr.nextTrackButton, bus ? v5icons.PhosphorIconsFill.bus : v5icons.PhosphorIconsFill.truck);
  if (arranged) return (tr.nextSellerArrangedTitle, tr.nextSellerArrangedBody(buyer), see, v5icons.PhosphorIconsFill.truck);
  return (tr.nextSellerPaidTitle(buyer, naira(agreement.amount)), nextSellerSendBody(agreement, buyer), tr.nextSellerSendButton, v5icons.PhosphorIconsFill.lockSimple);
}

/// What the seller is told to do with a paid order that hasn't gone yet, by how the buyer paid for delivery.
String nextSellerSendBody(Agreement agreement, String buyer) {
  final d = agreement.deliveryChoiceSummary;
  final fee = (d?['fee'] as num?)?.toDouble() ?? agreement.deliveryFee ?? 0;
  final self = d?['kind'] == 'SELF' || agreement.deliveryChoice == 'SELF';
  final courier = d?['kind'] == 'COURIER' || agreement.deliveryChoice == 'COURIER' || (d == null && agreement.deliveryChoice == null && agreement.shopOrder);
  if (fee <= 0) return tr.nextSellerSendBody(buyer);
  if (self) return tr.nextSellerOwnRiderBody(buyer, naira(fee));
  if (courier && d?['enteredBySeller'] == true) {
    return agreement.shippedAbroad ? tr.nextSellerAbroadBody(buyer, naira(fee)) : tr.nextSellerOwnCourierBody(buyer, naira(fee));
  }
  if (courier) return tr.nextSellerCourierPaidBody(buyer);
  return tr.nextSellerSendBody(buyer);
}

String _trackSummary(Shipment? s, {required bool isSeller}) {
  if (s == null || !s.isActive && s.status != ShipmentStatus.confirmed) return isSeller ? tr.detailsTrackSellerStart : tr.detailsTrackWaiting;
  final how = switch (s.method) {
    DeliveryMethod.courier => s.kind == DeliveryKind.courierPractice ? tr.testCourier : s.courierLabel ?? tr.courier,
    DeliveryMethod.rider => s.riderName ?? tr.rider,
    DeliveryMethod.bus => s.busCompany ?? tr.bus,
    DeliveryMethod.meetup => s.meetupPlace?.name ?? tr.meetup,
  };
  return '$how · ${statusText(s.status)}';
}

/// Full-width row on the details screen that opens tracking or chat.
class _DetailsLinkTile extends StatelessWidget {
  const _DetailsLinkTile({required this.icon, required this.title, required this.subtitle, required this.onTap});
  static const dark = false, danger = false;
  final IconData icon;
  final String title, subtitle;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Material(
        color: dark ? AppColors.secondary : Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: dark ? BorderSide.none : const BorderSide(color: AppColors.outline)),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(children: [
              Container(
                width: 38,
                height: 38,
                decoration: BoxDecoration(color: dark ? AppColors.primaryA14 : (danger ? AppColors.errorLight : AppColors.brandTint), borderRadius: BorderRadius.circular(12)),
                child: Center(child: v5icons.PhosphorIcon(icon, size: 19, color: dark ? AppColors.primary : (danger ? AppColors.error : AppColors.secondary))),
              ),
              const Gap(12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(title, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, height: 1.3, color: dark ? AppColors.background : AppColors.grey1000)),
                  const Gap(1),
                  Text(subtitle, maxLines: 2, overflow: TextOverflow.ellipsis, style: TextStyle(fontSize: 12, fontWeight: FontWeight.w400, height: 1.35, color: dark ? AppColors.blue300 : AppColors.grey600)),
                ]),
              ),
              v5icons.PhosphorIcon(v5icons.PhosphorIconsBold.caretRight, size: 13, color: dark ? AppColors.blue400 : AppColors.grey300),
            ]),
          ),
        ),
      );
}

/// The top of the deal page: status, the amount in large navy text, what it is for, and who pays whom (with the other
/// person's Cleer record). Light, with no picture behind it.
/// Puts [gap] above its child, but only when the child has something to show: a child that lays out to no height
/// (a card with nothing to say in this state) takes no room, so empty blocks never stack up into a blank band.
class _GapAbove extends SingleChildRenderObjectWidget {
  const _GapAbove({required Widget super.child});
  static const double gap = 16;

  @override
  RenderObject createRenderObject(BuildContext context) => _RenderGapAbove();
}

class _RenderGapAbove extends RenderShiftedBox {
  _RenderGapAbove() : super(null);

  @override
  void performLayout() {
    final c = child!;
    c.layout(constraints.copyWith(minHeight: 0, maxHeight: constraints.maxHeight.isFinite ? (constraints.maxHeight - _GapAbove.gap).clamp(0.0, double.infinity) : double.infinity), parentUsesSize: true);
    final shown = c.size.height > 0;
    (c.parentData! as BoxParentData).offset = Offset(0, shown ? _GapAbove.gap : 0);
    size = constraints.constrain(Size(c.size.width, shown ? c.size.height + _GapAbove.gap : 0));
  }
}

class _DealHeader extends StatelessWidget {
  const _DealHeader({required this.agreement, required this.user});
  final Agreement agreement;
  final User? user;

  @override
  Widget build(BuildContext context) {
    final me = user?.id;
    final iAmBuyer = (agreement.senderId ?? agreement.sender?.id) == me;
    final otherName = agreement.counterpartyName(user);
    String initialsOf(Iterable<String?> parts) =>
        parts.where((x) => x != null && x.isNotEmpty).take(2).map((x) => x![0].toUpperCase()).join();
    String ini(User? u) => initialsOf([u?.firstName, u?.lastName]);
    // The other person's account record isn't sent to the app (privacy), so their initials come from the name on the deal.
    final otherInitials = initialsOf(otherName.split(' '));
    final pill = _lightPill(agreement.status);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        const Gap(4),
        Row(children: [
          Flexible(
            child: Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 3),
              decoration: BoxDecoration(color: pill.$1, borderRadius: BorderRadius.circular(20)),
              child: Text(
                tr.statusDotCategory(agreement.getStatusText(context, me: me), _sentence(agreement.category.label)),
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: TextStyle(fontSize: 12, height: 1.3, fontWeight: FontWeight.w500, color: pill.$2),
              ),
            ),
          ),
          if (agreement.participants?.contains(me) ?? false) ...[const Gap(8), RolePill(isBuyer: iAmBuyer)],
        ]),
        const Gap(8),
        Text(
          naira(agreement.amount),
          style: context.typo.headlineMedium.copyWith(color: AppColors.secondary, fontSize: 36),
        ),
        const Gap(2),
        Text(agreement.description,
            style: context.typo.bodyMedium.copyWith(color: AppColors.grey700), maxLines: 1, overflow: TextOverflow.ellipsis),
        const Gap(12),
        Row(children: [
          SizedBox(
            width: 52,
            height: 30,
            child: Stack(children: [
              CircleAvatar(
                radius: 15,
                backgroundColor: AppColors.primaryBlueLight,
                child: Text(ini(user), style: context.typo.labelSmall.copyWith(color: AppColors.secondary, fontSize: 11)),
              ),
              Positioned(
                left: 22,
                child: CircleAvatar(
                  radius: 15,
                  backgroundColor: AppColors.green400,
                  child: Text(otherInitials, style: context.typo.labelSmall.copyWith(color: AppColors.green1000, fontSize: 11)),
                ),
              ),
            ]),
          ),
          const Gap(8),
          Expanded(
            child: Text(
              agreement.status == AgreementStatus.released
                  ? (iAmBuyer ? tr.youPaidName(otherName) : tr.namePaidYou(otherName))
                  : (iAmBuyer ? tr.youPayName(otherName) : tr.namePaysYou(otherName)),
              style: context.typo.bodySmall.copyWith(color: AppColors.grey800),
            ),
          ),
          if (agreement.id != null) _TrustChip(agreementId: agreement.id!, name: otherName.split(' ').first),
        ]),
        const Gap(12),
        const Divider(height: 1, color: AppColors.border),
      ],
    );
  }
}

/// Status pill colours on the light header.
(Color, Color) _lightPill(AgreementStatus s) => switch (s) {
      AgreementStatus.draft || AgreementStatus.awaitingRecipient || AgreementStatus.awaitingFunding => (AppColors.amberTint, AppColors.amberText),
      AgreementStatus.disputed => (AppColors.errorLight, AppColors.error),
      AgreementStatus.released => (AppColors.successLight, AppColors.success),
      AgreementStatus.cancelled || AgreementStatus.rejected => (AppColors.grayComponent, AppColors.grey800),
      _ => (AppColors.brandTint, AppColors.secondary),
    };

String _sentence(String label) => label.isEmpty ? label : label[0] + label.substring(1).toLowerCase();

/// The other party's public Cleer record: completed deals, disputes lost, ID check. Hidden if it can't be loaded.
final counterpartyRecordProvider = FutureProvider.autoDispose.family<Map<String, dynamic>?, String>((ref, agreementId) async {
  if (ref.watch(guestModeProvider)) return {'found': true, 'trustScore': 88, 'completedCount': 14, 'lostDisputes': 0, 'verified': true, 'memberSince': '2025-11-02', 'rating': 4.8, 'ratings': 12};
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
    // Star rating like a ride app: shown from 3 ratings on (the server sends null below that).
    final stars = (r['rating'] as num?)?.toDouble();
    final ratings = (r['ratings'] as num?)?.toInt() ?? 0;
    return InkWell(
      borderRadius: BorderRadius.circular(8),
      child: Padding(
        padding: const EdgeInsets.symmetric(horizontal: 4, vertical: 4),
        child: Row(mainAxisSize: MainAxisSize.min, children: [
          // The other person's score in its band's colour, with the band's icon and word (Trust 91 · Excellent).
          TrustBandPill(score: (r['trustScore'] as num).toInt(), hasHistory: deals > 0 || lost > 0),
          if (stars != null) ...[
            const Gap(8),
            const v5icons.PhosphorIcon(v5icons.PhosphorIconsFill.star, size: 13, color: AppColors.amberBright),
            const Gap(2),
            Text('${stars.toStringAsFixed(1)} ($ratings)', key: const ValueKey('counterparty-rating'), style: const TextStyle(fontSize: 12, height: 1.3, fontWeight: FontWeight.w600, color: AppColors.grey800)),
          ],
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
              if (DateTime.tryParse('${r['memberSince']}') case final since?) Text(tr.recordSinceMonth(DateFormat.yMMMM().format(since)), style: c.typo.bodySmall.copyWith(color: c.color.grey600)),
              const Gap(12),
              KitStats(items: [('$deals', tr.recordDeals), ('$lost', tr.recordLost), (r['trustScore'] == null ? '–' : '${r['trustScore']}', tr.recordTrust),
                (stars == null ? '–' : '★ ${stars.toStringAsFixed(1)}', tr.bizCheckRating)]),
              const Gap(10),
              KitBanner(
                // Green only when their ID is checked and they have lost no disputes.
                tone: lost > 0 ? KitTone.warn : verified ? KitTone.good : KitTone.info,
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
  const _ProtoTimeline({required this.agreement, required this.history, required this.me, this.meetup = false});
  final Agreement agreement;
  /// Handed over in person: nothing is "on the way".
  final bool meetup;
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
    final amount = naira(agreement.amount);
    // (title, meta, stage index at which the step is done)
    final steps = <(String, String, int)>[
      (reached >= 2 ? tr.tlAccepted : tr.tlAcceptWaiting(other), at(['AWAITING_FUNDING', 'FUNDED']) ?? '', 2),
      (reached >= 3 ? tr.tlFunded : tr.tlFundWaiting, reached >= 3 ? [amount, at(['FUNDED'])].whereType<String>().join(' · ') : '', 3),
      // "On its way" only once something has been sent: until a delivery is booked the step says who sends it.
      (
        !goods
            ? tr.tlWorkInProgress
            : meetup
                ? tr.tlMeetHandOver
                : reached < 5 && !agreement.shipmentBooked
                    ? (isBuyer ? tr.tlSellerSends(other) : tr.tlYouSend)
                    : tr.tlOnTheWay,
        at(['IN_PROGRESS', 'READY_FOR_RELEASE']) ?? '',
        5,
      ),
      // "Waiting on …" is filled in below, only while this is the step happening now.
      (goods ? tr.tlConfirmItem : tr.tlApproveWork, '', 6),
      (seller == null ? tr.tlReleasedToYou : tr.tlReleasedTo(seller), at(['RELEASED']) ?? tr.tlToVerifiedBank, 7),
    ];
    final current = steps.indexWhere((s) => reached < s.$3);
    // The confirm step said "Waiting on you" at every stage: before the item had even been sent, and still after the
    // money was released. It now says who it waits on only while it is the current step, and when it was done after.
    String confirmMeta(int state) => switch (state) {
          1 => isBuyer ? tr.tlWaitingOnYou : tr.tlWaitingOn(other),
          0 => at(['PROCESSING_RELEASE', 'RELEASED']) ?? '',
          _ => '',
        };
    // state: 0 done, 1 current, 2 later, 3 bad
    int stateOf(int i) => current == -1 || i < current ? 0 : (i == current && !closed && st != AgreementStatus.disputed ? 1 : 2);
    final rows = <(String, String, int)>[
      for (final (i, s) in steps.indexed) (s.$1, i == 3 ? confirmMeta(stateOf(i)) : s.$2, stateOf(i)),
    ];
    if (st == AgreementStatus.disputed) rows.insert(current < 0 ? rows.length : current, (tr.tlIssue, tr.tlIssueSub, 3));
    if (closed) rows.insert(current < 0 ? rows.length : current, (tr.tlCancelled, at(['CANCELLED', 'REJECTED']) ?? '', 3));
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Text(tr.tlTitle, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, height: 1.3, color: AppColors.grey800)),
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
                    color: switch (r.$3) { 0 => AppColors.success, 3 => AppColors.error, _ => Colors.white },
                    border: switch (r.$3) { 1 => Border.all(color: AppColors.brandDeep, width: 2), 2 => Border.all(color: AppColors.outline, width: 2), _ => null },
                  ),
                  child: Center(
                    child: switch (r.$3) {
                      0 => const v5icons.PhosphorIcon(v5icons.PhosphorIconsBold.check, size: 12, color: Colors.white),
                      3 => const v5icons.PhosphorIcon(v5icons.PhosphorIconsBold.warning, size: 12, color: Colors.white),
                      1 => Container(width: 10, height: 10, decoration: const BoxDecoration(color: AppColors.brandDeep, shape: BoxShape.circle)),
                      _ => const SizedBox.shrink(),
                    },
                  ),
                ),
                if (i < rows.length - 1) Expanded(child: Container(width: 2, constraints: const BoxConstraints(minHeight: 14), color: r.$3 == 0 ? AppColors.green400 : AppColors.outline)),
              ]),
            ),
            const Gap(12),
            Expanded(
              child: Padding(
                padding: EdgeInsets.only(bottom: i < rows.length - 1 ? 14 : 0),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(r.$1, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, height: 1.3, color: switch (r.$3) { 1 => AppColors.secondary, 2 => AppColors.grey400, 3 => AppColors.error, _ => AppColors.grey1000 })),
                  if (r.$2.isNotEmpty) ...[const Gap(1), Text(r.$2, style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w400, height: 1.3, color: AppColors.grey600))],
                ]),
              ),
            ),
          ]),
        ),
    ]);
  }
}

/// Payment state for the details table, or null when the deal is closed without a release: a cancelled or
/// declined deal may or may not have been paid, so the timeline above says what happened to the money.
String? paymentStatusText(AppLocalizations l10n, AgreementStatus status) => switch (status) {
      AgreementStatus.draft || AgreementStatus.awaitingRecipient || AgreementStatus.awaitingFunding => l10n.notYetPaid,
      AgreementStatus.funded || AgreementStatus.inProgress || AgreementStatus.readyForRelease || AgreementStatus.disputed => l10n.paidFundsHeld,
      AgreementStatus.processingRelease => l10n.paidReleaseInProgress,
      AgreementStatus.released => l10n.paidFundsReleased,
      AgreementStatus.cancelled || AgreementStatus.rejected => null,
    };


/// Runs a link's `action` / `tab` once, by opening exactly what the screen's own button opens. If the step isn't
/// available for this deal and person, nothing happens: the screen already shows the deal's state.
class _LinkActionRunner extends ConsumerStatefulWidget {
  const _LinkActionRunner({required this.agreement, required this.userId, required this.action, required this.tab, required this.visit});
  final Agreement agreement;
  final String? userId;
  final String? action;
  final String? tab;
  final String visit;

  /// Visits already handled, so a rebuild (or returning from the opened sheet) never opens it again.
  static final handled = <String>{};

  @override
  ConsumerState<_LinkActionRunner> createState() => _LinkActionRunnerState();
}

/// What a link may open for this deal and person, or null. Kept separate so it can be tested without the screen.
@visibleForTesting
String? linkStep(Agreement a, String? userId, String? action, String? tab) {
  final id = a.id;
  if (id == null || userId == null || !(a.participants?.contains(userId) ?? false)) return null;
  final isBuyer = (a.senderId ?? a.sender?.id) == userId;
  const funded = [AgreementStatus.funded, AgreementStatus.inProgress, AgreementStatus.readyForRelease, AgreementStatus.disputed];
  switch (action) {
    case 'pay':
      if (isBuyer && a.status == AgreementStatus.awaitingFunding && !deliveryPendingBeforePayment(a)) return 'pay';
      // A pay link (a door QR scanned again, an old WhatsApp message) on a deal that is already paid: say so, never charge twice.
      if (isBuyer && (funded.contains(a.status) || const [AgreementStatus.processingRelease, AgreementStatus.released].contains(a.status))) return 'alreadyPaid';
    case 'release':
      final milestoneReady = a.disbursementType == DisbursementType.milestones && a.activeMilestoneStatus == 'READY_FOR_RELEASE';
      if (isBuyer && (a.status == AgreementStatus.readyForRelease || milestoneReady)) return 'release';
    case 'receipt':
      // Same deals as the Receipt button on this page: the seller's "You've been paid" alert links here while the payout is processing.
      if (funded.contains(a.status) || const [AgreementStatus.processingRelease, AgreementStatus.released, AgreementStatus.cancelled, AgreementStatus.rejected].contains(a.status)) return 'receipt';
  }
  if (tab == 'delivery' && a.category == AgreementCategory.physicalGoods && funded.contains(a.status)) return 'delivery';
  return null;
}

class _LinkActionRunnerState extends ConsumerState<_LinkActionRunner> {
  @override
  void initState() {
    super.initState();
    WidgetsBinding.instance.addPostFrameCallback((_) => _run());
  }

  void _run() {
    if (!mounted || _LinkActionRunner.handled.contains(widget.visit)) return;
    _LinkActionRunner.handled.add(widget.visit);
    final a = widget.agreement;
    switch (linkStep(a, widget.userId, widget.action, widget.tab)) {
      case 'pay': openPayIntoEscrow(context, a);
      case 'alreadyPaid': showAlreadyPaid(context);
      case 'release': ReleaseFundsBottomSheet.show(context, agreement: a);
      case 'receipt': ReceiptRoute(id: a.id!, counterparty: a.counterpartyName(ref.read(userProfileProvider).value)).push(context);
      case 'delivery': DeliveryRoute(id: a.id!).push(context);
    }
  }

  @override
  Widget build(BuildContext context) => const SizedBox.shrink();
}

/// "Paid to" on the deal: the bank and the name on the account, for both sides. The seller reads their own payout
/// account; the buyer gets the same two facts from the server. When the seller has not added a bank yet, the line
/// says so instead of staying blank.
String paidToLine(Agreement a, {required bool isSeller}) {
  final bank = a.payoutDestination?.bankName ?? a.payeeBankName, name = a.payoutDestination?.accountName ?? a.payeeAccountName;
  if ((bank ?? '').isEmpty && (name ?? '').isEmpty) return isSeller ? tr.detailsPaidToAddBank : tr.detailsPaidToNotYet;
  return [if ((bank ?? '').isNotEmpty) bank!, if ((name ?? '').isNotEmpty) name!].join(' · ');
}

/// The account number as each side may see it: the seller their own number, the buyer only its last four digits.
String paidToNumber(Agreement a, {required bool isSeller}) {
  final full = a.payoutDestination?.accountNumber;
  if (isSeller && full != null) return full;
  final last4 = a.payeeLast4 ?? (full != null && full.length >= 4 ? full.substring(full.length - 4) : null);
  return last4 == null ? '' : '••••$last4';
}
