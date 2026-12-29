import 'package:cleer/domain/providers/v7/cancel_providers.dart';
import 'package:cleer/domain/providers/flutterwave/flutterwave_provider.dart';
import 'package:cleer/ui/core/widgets/offline_money.dart';
import 'package:cleer_api/cleer_api.dart' show growthRepositoryProvider;
import 'package:cleer/ui/storefront/widgets/courier_tiles.dart';
import 'package:cleer/ui/delivery/widgets/seller_delivery_choice.dart';
import 'package:cleer_ui/widgets/bottom_sheets/custom_bottom_sheet.dart';
import 'package:cleer/ui/storefront/widgets/buy_delivery_sheet.dart';
import 'package:cleer/ui/core/widgets/payment_breakdown_card.dart';
import 'package:cleer/ui/core/widgets/refuse_delivery_note.dart';
import 'package:flutter/services.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/agreements/item_identity/item_identity.dart';
import 'package:cleer/ui/core/format/naira.dart';
import 'package:cleer_core/models/payout_destination/payout_destination.dart';
import 'package:cleer/ui/profile/payout_destination/widgets/add_bank_account_trigger.dart';
import 'package:cleer/domain/providers/payout_destination/payout_destination_provider.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_core/models/milestone/milestone_preview.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/agreements/accept_agreement/state/accept_agreement_state.dart';
import 'package:cleer/ui/agreements/accept_agreement/view_model/accept_agreement_view_model.dart';
import 'package:cleer/ui/agreements/accept_agreement/widgets/decline_agreement_bottom_sheet.dart';
import 'package:cleer/ui/agreements/accept_agreement/widgets/link_locked_view.dart';
import 'package:cleer/ui/core/localization/generated/app_localizations.dart';
import 'package:cleer/ui/kyc/widgets/limit_gate.dart' hide naira;
import 'package:cleer/ui/kyc/widgets/limit_mid_screen.dart';
import 'package:cleer_ui/themes/dimensions.dart';
import 'package:cleer_ui/themes/theme.dart';
import 'package:cleer_ui/themes/theme_utils.dart';
import 'package:cleer_ui/widgets/form_error.dart';
import 'package:cleer_ui/widgets/status_circle_icon.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';

class AgreementDetailsStep extends HookConsumerWidget {
  const AgreementDetailsStep({super.key, required this.shortCode, this.action});

  final String shortCode;
  final String? action;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    final User? user = ref.watch(userProfileProvider).value;
    final state = ref.watch(acceptAgreementViewModelProvider((shortCode)));
    final viewModel = ref.read(
      acceptAgreementViewModelProvider(shortCode).notifier,
    );
    final AgreementPreview? previewAgreement = state.value?.agreementPreview;

    final pendingPayout =
        previewAgreement?.recipientAccountNumber == kPendingPayout ||
        (previewAgreement?.initiatorRole == InitiatorRole.sender &&
            previewAgreement?.status == AgreementStatus.awaitingRecipient);
    final chosenPayout = useState<PayoutDestination?>(null);
    final errorType = viewModel.getEligibilityError(user, previewAgreement);
    final bool isEligible = errorType == null;

    String? getErrorMessage() {
      switch (errorType) {
        case EligibilityErrorType.cannotAcceptOwn:
          return l10n.youCannotActionAnAgreementYouCreated(
            action ?? l10n.accept.toLowerCase(),
          );
        case EligibilityErrorType.notTheRecipient:
          return l10n.youAreNotTheRecipientOfThisAgreement;
        case EligibilityErrorType.nameMismatch:
          return l10n
              .youCanOnlyActionAgreementsWhereTheRecipientBankAccountIsInYourName(
                action ?? l10n.accept.toLowerCase(),
              );
        case EligibilityErrorType.doesNotBelongToYou:
          return l10n.thisAgreementDoesNotBelongToYou;
        case null:
          return null;
      }
    }

    final eligibilityError = getErrorMessage();

    void handleGuestRouting(String actionIntent) {
      LoginRoute(redirectTo: '/a/$shortCode?action=$actionIntent').go(context);
    }

    void handleAccept() async {
      // v5 — account limit check before joining (join-agreement enforces it too). Only the item price counts:
      // delivery money passes through to the courier.
      // The seller (accepting a buyer's deal) sees what is over and how to raise the limit or split the deal.
      if (previewAgreement != null) {
        final item = previewAgreement.amount - (previewAgreement.deliveryFee ?? 0);
        final fits = previewAgreement.initiatorRole == InitiatorRole.sender
            ? await ensureSellerWithinLimit(context, ref, item, dealCode: shortCode, staged: previewAgreement.disbursementType == DisbursementType.milestones)
            : await ensureWithinLimit(context, ref, item);
        if (!fits) return;
      }
      if (previewAgreement?.initiatorRole == InitiatorRole.sender) {
        // The buyer gave their address: the seller chooses delivery (a courier price, or by themselves) before the
        // acceptance goes through, so the buyer reviews one total. The seller only ever sees the area.
        if (previewAgreement!.deliveryAddressGiven && previewAgreement.status == AgreementStatus.awaitingRecipient) {
          try {
            final id = await viewModel.claimForDeliveryChoice(payout: chosenPayout.value);
            if (id != null) {
              if (!context.mounted) return;
              final chosen = await chooseDeliveryAsSeller(context, ref, agreementId: id, area: previewAgreement.deliveryArea, abroad: previewAgreement.goodsDestination == 'shippedAbroad',
                  deal: PaymentBreakdown.of(item: previewAgreement.amount - (previewAgreement.deliveryFee ?? 0), feeBearer: previewAgreement.feeBearer, feeWaived: previewAgreement.feeWaived));
              if (!chosen) return;
            }
          } catch (e) {
            if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(e))));
            return;
          }
        }
        await viewModel.acceptAgreementAsRecipient(payout: chosenPayout.value);
      } else if (previewAgreement?.initiatorRole == InitiatorRole.recipient) {
        await viewModel.acceptAgreementAsSender();
        // The seller sends it by courier (or it goes abroad): the buyer says where it goes now; the seller then picks the
        // delivery price and the buyer pays from the deal page once the total is in.
        final joined = ref.read(acceptAgreementViewModelProvider(shortCode)).value?.agreement;
        if (joined != null && joined.needsDeliveryAddress && context.mounted) await setBuyerDeliveryAddress(context, ref, joined);
      }
    }

    final isAutoProcessing = useState(action != null);

    Future<void> handleDecline() async {
      // A buyer's offer is turned down by the seller; a seller's request by the buyer. Either way it is recorded on the
      // server (never by joining first), the deal leaves both lists and the person who sent it is told.
      final offer = previewAgreement?.initiatorRole == InitiatorRole.sender;
      final sentBy = (previewAgreement?.initiator?.firstName ?? '').trim();
      final name = sentBy.isEmpty ? (offer ? tr.theBuyer : tr.theSeller) : sentBy;
      final reason = await DeclineAgreementBottomSheet.show(context, offer: offer, name: name);
      if (reason == null) {
        isAutoProcessing.value = false;
        return;
      }
      isAutoProcessing.value = true;
      try {
        await viewModel.declineAgreement(reason: reason);
        if (!context.mounted) return;
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr.declinedToast(name))));
        HomeRoute().go(context);
      } catch (e) {
        isAutoProcessing.value = false;
        if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(e))));
      }
    }

    final hasAutoTriggered = useRef(false);
    useEffect(() {
      if (user != null &&
          action != null &&
          !hasAutoTriggered.value &&
          previewAgreement != null) {
        WidgetsBinding.instance.addPostFrameCallback((_) {
          if (isEligible) {
            hasAutoTriggered.value = true;
            if (action == 'accept' && pendingPayout) {
              isAutoProcessing.value =
                  false; // They still have to choose a payout bank.
            } else if (action == 'accept') {
              handleAccept();
            } else if (action == 'decline') {
              handleDecline();
            }
          } else {
            hasAutoTriggered.value = true;
            isAutoProcessing.value = false;
          }
        });
      }
      return null;
    }, [user, action, previewAgreement, isEligible]);

    void onPrimaryButtonPressed() {
      if (user == null) {
        handleGuestRouting('accept');
        return;
      }

      if (isEligible) {
        if (blockedOffline(context, ref, OfflineMoney.accept)) return;
        handleAccept();
      }
    }

    return PopScope(
      child: Builder(
        builder: (context) {
          if (state.hasError &&
              state.error is UnknownDataFailure &&
              (state.error as UnknownDataFailure).code == 'BackendException') {
            String? errorMessage = state.error == null
                ? null
                : failureText(state.error!);
            return Padding(
              padding: Dimens.mobile.edgeInsetsScreenHorizontal.copyWith(
                bottom: MediaQuery.of(context).padding.bottom,
              ),
              child: Column(
                children: [
                  const Spacer(flex: 196),
                  StatusCircleIcon(type: .error),
                  Gap(Dimens.spacing.sp24),
                  Text(
                    errorMessage ?? l10n.unknownExceptionMessage,
                    style: context.typo.headlineSmall,
                    textAlign: .center,
                  ),
                  const Spacer(flex: 328),
                  OutlinedButton(
                    onPressed: () => HomeRoute().go(context),
                    child: Text(l10n.goToDashboard),
                  ),
                  Gap(Dimens.spacing.sp20),
                ],
              ),
            );
          }
          if (previewAgreement == null || isAutoProcessing.value) {
            return Center(child: CircularProgressIndicator(color: AppColors.brandDeep));
          }

          return ColoredBox(
            color: AppColors.surfaceMuted,
            child: CustomScrollView(
            slivers: [
              const _Header(),
              SliverPadding(
                padding: Dimens.mobile.edgeInsetsScreenHorizontal,
                sliver: SliverList(
                  delegate: SliverChildListDelegate([
                    const Gap(18),
                    FormError(
                      hasError: !isEligible && user != null,
                      errorMessage: eligibilityError,
                    ),
                    if (previewAgreement.disbursementType == .milestones &&
                        previewAgreement.milestones != null)
                      _MilestoneBreakdown(
                        milestones: List.from(previewAgreement.milestones!)
                          ..sort((a, b) => a.order.compareTo(b.order)),
                      ),
                    // Signed out on a number-locked link: the server sends no details.
                    if (previewAgreement.amount == 0) ...[
                      _LockedPreview(preview: previewAgreement, onLogIn: () => handleGuestRouting('accept'), shortCode: shortCode),
                    ] else ...[
                      if (previewAgreement.isInvitee && previewAgreement.lockedToMasked != null) ...[
                        const _VerifiedBanner(),
                        const Gap(16),
                      ],
                      _FullCard(preview: previewAgreement, pendingPayout: pendingPayout),
                      const Gap(12),
                      // The seller recorded the phone's IMEI or the car's VIN: the buyer sees it before paying.
                      if (previewIdentityLine(previewAgreement) case final line?) ...[
                        KitNote(key: const ValueKey('preview-item-id'), icon: PhosphorIconsFill.shieldCheck, text: '$line. ${tr.itemIdBuyerHint}'),
                        const Gap(12),
                      ],
                      // The seller offers courier delivery: the buyer sees the price to their address before accepting.
                      // The seller sends it by courier (or abroad): the buyer adds their address after accepting, the seller
                      // picks the delivery price, and the buyer sees the total before paying.
                      if ((previewAgreement.courierAvailable || previewAgreement.goodsDestination == 'shippedAbroad') && previewAgreement.initiatorRole != InitiatorRole.sender && user != null) ...[
                        _BuyerAddressNextNote(abroad: previewAgreement.goodsDestination == 'shippedAbroad'),
                        const Gap(12),
                      ],
                      // The seller settles courier in the same step as accepting: confirm the buyer's parcel, or offer courier.
                      if (previewAgreement.initiatorRole == InitiatorRole.sender && user != null && isEligible && previewAgreement.deliveryAddressGiven) ...[
                        _DeliveryToChooseNote(area: previewAgreement.deliveryArea, abroad: previewAgreement.goodsDestination == 'shippedAbroad'),
                        const Gap(12),
                      ] else if (previewAgreement.initiatorRole == InitiatorRole.sender && user != null && isEligible &&
                          previewAgreement.category == AgreementCategory.physicalGoods && previewAgreement.disbursementType == DisbursementType.oneTime) ...[
                        AcceptCourierTile(shortCode: shortCode, deliveryFee: previewAgreement.deliveryFee, parcelKg: previewAgreement.deliveryParcelKg),
                        const Gap(12),
                      ],
                      PaymentBreakdownCard(
                        breakdown: PaymentBreakdown.of(
                          item: previewAgreement.amount - (previewAgreement.deliveryFee ?? 0),
                          delivery: ref.watch(pendingCourierQuoteProvider(shortCode))?.total ?? previewAgreement.deliveryFee ?? 0,
                          feeBearer: previewAgreement.feeBearer,
                          feeWaived: previewAgreement.feeWaived,
                        ),
                        // The person who made the deal as the payer is asking the visitor to deliver, and the other way round.
                        viewerIsBuyer: previewAgreement.initiatorRole != InitiatorRole.sender,
                        deliveryToSeller: previewAgreement.deliveryChoice == 'SELF',
                        // The seller has still to choose delivery: these figures are for the item only.
                        deliveryNote: previewAgreement.initiatorRole == InitiatorRole.sender && previewAgreement.deliveryAddressGiven && previewAgreement.deliveryChoice == null
                            ? tr.acceptDeliveryChooseNext : null,
                      ),
                      // The buyer hears who keeps the delivery fee if they refuse the parcel, before accepting to pay.
                      if (previewAgreement.initiatorRole != InitiatorRole.sender)
                        Padding(
                          padding: const EdgeInsets.only(top: 8),
                          child: RefuseDeliveryNote(fee: ref.watch(pendingCourierQuoteProvider(shortCode))?.total ?? previewAgreement.deliveryFee ?? 0),
                        ),
                    ],
                    // Only the person who can accept chooses a bank: never the creator. And only once the full deal is
                    // showing: a locked preview (no code entered yet, amount hidden) has nothing to be paid out for.
                    if (pendingPayout && user != null && isEligible && previewAgreement.amount != 0)
                      _PayoutChooser(selected: chosenPayout, shortCode: shortCode),
                    // Why the last try was refused. The form stays open so the person can put it right.
                    if (state.value?.problem case final problem?) ...[
                      Gap(Dimens.spacing.sp16),
                      Container(
                        key: const Key('acceptProblem'),
                        width: double.infinity,
                        padding: const EdgeInsets.all(12),
                        decoration: BoxDecoration(color: AppColors.errorLight, borderRadius: BorderRadius.circular(12)),
                        child: Text(problem, style: context.typo.bodyMedium.copyWith(color: AppColors.error)),
                      ),
                    ],
                  ]),
                ),
              ),
              if (previewAgreement.amount != 0 || previewAgreement.lockedToMasked == null)
              _ActionFooter(
                shortCode: shortCode,
                user: user,
                previewAgreement: previewAgreement,
                isEligible:
                    isEligible &&
                    (!pendingPayout ||
                        user == null ||
                        chosenPayout.value != null),
                canDecline: isEligible,
                onPropose: () => showProposePriceSheet(context, ref, shortCode: shortCode, offered: previewAgreement.amount),
                onPrimaryButtonPressed: onPrimaryButtonPressed,
                handleDecline: handleDecline,
                handleGuestRouting: handleGuestRouting,
              ),
            ],
          ),
          );
        },
      ),
    );
  }
}

class _Header extends StatelessWidget {
  const _Header();

  @override
  Widget build(BuildContext context) => const PinnedHeaderSliver(child: LinkHeaderBar());
}

const _ink = AppColors.grey1000;

/// What a signed-out visitor sees on a number-locked link: who sent it, a price band, and the number it is
/// locked to. "Send me the code" texts that number and swaps this for the code entry.
class _LockedPreview extends HookConsumerWidget {
  const _LockedPreview({required this.preview, required this.onLogIn, required this.shortCode});
  final AgreementPreview preview;
  final VoidCallback onLogIn;
  final String shortCode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sentTo = useState<String?>(null);
    final busy = useState(false);
    final code = useTextEditingController();
    useListenable(code);
    final vm = ref.read(acceptAgreementViewModelProvider(shortCode).notifier);
    void say(Object e) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(e))));
    Future<void> send() async {
      if (busy.value) return;
      busy.value = true;
      try {
        sentTo.value = await vm.sendUnlockCode();
      } catch (e) {
        if (context.mounted) say(e);
      } finally {
        if (context.mounted) busy.value = false;
      }
    }

    Future<void> verify() async {
      if (busy.value || code.text.length != 6) return;
      busy.value = true;
      try {
        await vm.unlockWithCode(code.text);
      } catch (e) {
        if (context.mounted) say(e);
      } finally {
        if (context.mounted) busy.value = false;
      }
    }

    if (sentTo.value != null) {
      final ready = code.text.length == 6 && !busy.value;
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(tr.enterThe6DigitCode, style: TextStyle(fontSize: 22, fontWeight: FontWeight.w600, height: 1.3, color: _ink)),
        const Gap(6),
        Text(tr.sentToe6328('${sentTo.value!.isEmpty ? (preview.lockedToMasked ?? tr.acceptYourNumber) : sentTo.value}'),
            style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w400, height: 1.3, color: AppColors.grey700)),
        const Gap(16),
        SizedBox(
          height: 58,
          child: TextField(
            controller: code,
            autofocus: true,
            textAlign: TextAlign.center,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(6)],
            autofillHints: const [AutofillHints.oneTimeCode],
            onSubmitted: (_) => verify(),
            style: const TextStyle(fontSize: 22, fontWeight: FontWeight.w600, letterSpacing: 6.6, color: _ink),
            decoration: InputDecoration(
              hintText: '••••••',
              hintStyle: const TextStyle(fontSize: 22, letterSpacing: 6.6, color: AppColors.grey400),
              filled: true,
              fillColor: Colors.white,
              contentPadding: const EdgeInsets.symmetric(vertical: 14),
              enabledBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: AppColors.blue400, width: 2)),
              focusedBorder: OutlineInputBorder(borderRadius: BorderRadius.circular(12), borderSide: const BorderSide(color: AppColors.blue400, width: 2)),
            ),
          ),
        ),
        const Gap(16),
        _BigButton(
          label: tr.acceptSeeDeal,
          bg: ready ? AppColors.primary : AppColors.grey200,
          fg: ready ? AppColors.green1000 : AppColors.grey600,
          onTap: ready ? verify : null,
        ),
        const Gap(16),
        Row(mainAxisAlignment: MainAxisAlignment.center, children: [
          _TextLink(label: tr.linkCodeResend, onTap: send),
          const Text('  ·  ', style: TextStyle(fontSize: 13, color: AppColors.grey400)),
          _TextLink(label: tr.acceptBackToPreview, onTap: () => sentTo.value = null),
        ]),
      ]);
    }

    final name = preview.initiator?.fullName.trim() ?? '';
    final record = [
      if (preview.initiatorVerified) 'ID verified',
      if (preview.initiatorRating != null) tr.ratingStarsCount(preview.initiatorRating!.toStringAsFixed(1), preview.initiatorRatings ?? 0),
      if (preview.initiatorTrust != null) tr.trust('${preview.initiatorTrust}'),
      if (preview.initiatorCompleted != null) tr.badgeCompleted(preview.initiatorCompleted!),
    ].join(' · ');
    final locked = preview.lockedToMasked != null;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Container(
        padding: const EdgeInsets.all(18),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20), border: Border.all(color: AppColors.border)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Container(
              width: 46,
              height: 46,
              alignment: Alignment.center,
              decoration: const BoxDecoration(color: AppColors.primaryBlueLight, shape: BoxShape.circle),
              child: Text(name.isEmpty ? '?' : name[0].toUpperCase(), style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, height: 1, color: AppColors.secondary)),
            ),
            const Gap(12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Row(children: [
                  Flexible(child: Text(name.isEmpty ? tr.linkOnCleer : name, maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 16, fontWeight: FontWeight.w600, height: 1.3, color: _ink))),
                  // Only someone who has proved who they are gets the tick.
                  if (preview.initiatorVerified) ...[
                    const Gap(6),
                    const PhosphorIcon(PhosphorIconsFill.sealCheck, size: 16, color: AppColors.green700),
                  ],
                ]),
                if (record.isNotEmpty) ...[
                  const Gap(2),
                  Text(record, style: const TextStyle(fontWeight: FontWeight.w400, fontSize: 12, height: 1.3, color: AppColors.grey600)),
                ],
              ]),
            ),
          ]),
          if (preview.amountRange != null) ...[
            const Gap(12),
            Text.rich(TextSpan(style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w400, height: 1.45, color: _ink), children: [
              TextSpan(text: tr.linkSentYouA),
              TextSpan(text: preview.category.label.toLowerCase(), style: const TextStyle(fontWeight: FontWeight.w700)),
              TextSpan(text: tr.linkAgreementForAbout),
              TextSpan(text: preview.amountRange!, style: const TextStyle(fontWeight: FontWeight.w700)),
              const TextSpan(text: '.'),
            ])),
          ],
        ]),
      ),
      // A seller who got this link from a stranger: how they get paid, and the one rule that spots a fake.
      if (preview.initiatorRole == InitiatorRole.sender) ...[
        const Gap(12),
        const _SellerSteps(),
      ],
      const Gap(12),
      Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: AppColors.brandTint, borderRadius: BorderRadius.circular(18)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (locked) ...[
            // Sec-Locked-Link: one sentence, naming the number by its last digits only.
            Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const Padding(padding: EdgeInsets.only(top: 3), child: PhosphorIcon(PhosphorIconsFill.lockKey, size: 13, color: AppColors.secondary)),
              const Gap(6),
              Expanded(
                child: Text(
                  tr.linkLockedSentence(lockedNumberEnding(preview.lockedToMasked!)),
                  key: const Key('link-locked-sentence'),
                  style: const TextStyle(fontWeight: FontWeight.w400, fontSize: 13, height: 1.4, color: AppColors.grey800),
                ),
              ),
            ]),
          ] else
            Text(tr.logInWithTheInvitedNumber, style: const TextStyle(fontWeight: FontWeight.w400, fontSize: 13, height: 1.4, color: AppColors.grey800)),
          const Gap(12),
          _BigButton(
            label: locked ? (busy.value ? tr.acceptSending : tr.acceptTextMeCode) : tr.linkContinueWithNumber,
            height: 48,
            radius: 12,
            fontSize: 15,
            bg: AppColors.primary,
            fg: AppColors.green1000,
            onTap: locked ? send : onLogIn,
          ),
        ]),
      ),
      if (locked) ...[
        const Gap(12),
        Center(child: _TextLink(label: tr.acceptLogInInstead, color: AppColors.grey700, onTap: onLogIn)),
      ],
    ]);
  }
}

/// For a seller who got this link from someone they may not know: how they get paid, and the one rule that spots a
/// fake, in three short lines.
/// The last four digits of a masked number ("+234 803 ••• 0142" gives "0142"), as the locked-link sentence names it.
String lockedNumberEnding(String masked) => RegExp(r'(\d{4})\D*$').firstMatch(masked)?.group(1) ?? masked;

class _SellerSteps extends StatelessWidget {
  const _SellerSteps();

  @override
  Widget build(BuildContext context) {
    final lines = [
      (PhosphorIconsFill.shieldCheck, tr.acceptStepBuyerPays),
      (PhosphorIconsFill.bank, tr.acceptStepYouDeliver),
      (PhosphorIconsFill.gift, tr.acceptStepFree),
    ];
    return Container(
      key: const ValueKey('seller-steps'),
      padding: const EdgeInsets.fromLTRB(16, 6, 16, 16),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18), border: Border.all(color: AppColors.border)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (final (icon, line) in lines)
          Padding(
            padding: const EdgeInsets.only(top: 10),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              PhosphorIcon(icon, size: 18, color: AppColors.success),
              const Gap(10),
              Expanded(child: Text(line, style: const TextStyle(fontSize: 14, height: 1.35, color: _ink))),
            ]),
          ),
      ]),
    );
  }
}

class _BigButton extends StatelessWidget {
  const _BigButton({required this.label, required this.bg, required this.fg, this.onTap, this.height = 52, this.radius = 14, this.fontSize = 16});
  final String label;
  final Color bg, fg;
  final VoidCallback? onTap;
  final double height, radius, fontSize;

  @override
  Widget build(BuildContext context) => Material(
        color: bg,
        borderRadius: BorderRadius.circular(radius),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: onTap,
          child: SizedBox(
            height: height,
            child: Center(child: Text(label, style: TextStyle(fontSize: fontSize, fontWeight: FontWeight.w600, height: 1.3, color: fg))),
          ),
        ),
      );
}

class _TextLink extends StatelessWidget {
  const _TextLink({required this.label, this.onTap, this.color = AppColors.brandDeep, this.fontSize = 13});
  final String label;
  final VoidCallback? onTap;
  final Color color;
  final double fontSize;

  @override
  Widget build(BuildContext context) => InkWell(
        onTap: onTap,
        borderRadius: BorderRadius.circular(8),
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 6, vertical: 6),
          child: Text(label, textAlign: TextAlign.center, style: TextStyle(fontSize: fontSize, fontWeight: FontWeight.w600, height: 1.3, color: color)),
        ),
      );
}

class _VerifiedBanner extends StatelessWidget {
  const _VerifiedBanner();

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
        decoration: BoxDecoration(color: AppColors.successLight, borderRadius: BorderRadius.circular(16), border: Border.all(color: AppColors.green200)),
        child: Row(children: [
          const PhosphorIcon(PhosphorIconsFill.checkCircle, size: 20, color: AppColors.green700),
          const Gap(10),
          Expanded(child: Text(tr.linkNumberVerified, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w400, height: 1.3, color: AppColors.green850))),
        ]),
      );
}

/// The agreement once the viewer is allowed to see it: who, how much, what for, and the three facts that matter.
class _FullCard extends StatelessWidget {
  const _FullCard({required this.preview, required this.pendingPayout});
  final AgreementPreview preview;
  final bool pendingPayout;

  @override
  Widget build(BuildContext context) {
    final p = preview;
    final name = p.initiator?.fullName.trim() ?? '';
    final paysMe = p.initiatorRole == InitiatorRole.sender;
    final who = name.isEmpty ? tr.acceptSomeone : name;
    final rows = <(String, String)>[
      if (p.disbursementType == DisbursementType.oneTime && p.expectedReleaseDate != null)
        (tr.acceptDeliveryBy, DateFormat(p.expectedReleaseDate!.year == DateTime.now().year ? 'EEE, d MMM' : 'EEE, d MMM yyyy').format(p.expectedReleaseDate!)),
      (
        tr.acceptPayment,
        p.fundsSecured
            ? tr.acceptHeldAlready
            : paysMe
                ? tr.acceptHeldBeforeDeliver
                : tr.acceptHeldUntilConfirm,
      ),
      (
        tr.acceptPaidTo,
        pendingPayout || p.recipientBankName == null
            ? (paysMe ? tr.acceptYourBank : tr.acceptSellersBank)
            // Someone not yet on the deal gets the bank and the last four digits only, not the name on the account.
            : '${p.recipientBankName} · ${p.recipientAccountName ?? p.recipientAccountNumber ?? ''}',
      ),
      (tr.acceptCategory, p.category.label.isEmpty ? '' : p.category.label[0] + p.category.label.substring(1).toLowerCase()),
    ];
    return Container(
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(20), border: Border.all(color: AppColors.border)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.all(16),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(paysMe ? tr.acceptPayingYou(who) : tr.acceptAskingYouToPay(who),
                style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w400, height: 1.3, color: AppColors.grey600)),
            const Gap(4),
            Text(naira(p.amount),
                style: const TextStyle(fontSize: 30, fontWeight: FontWeight.w600, height: 1.3, letterSpacing: -.6, color: AppColors.secondary)),
            if (p.description.trim().isNotEmpty) ...[
              const Gap(4),
              Text(p.description, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w400, height: 1.3, color: _ink)),
            ],
          ]),
        ),
        for (final (k, v) in rows)
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 16, vertical: 11),
            decoration: const BoxDecoration(border: Border(top: BorderSide(color: AppColors.surfaceSoft))),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(k, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w400, height: 1.3, color: AppColors.grey600)),
              const Gap(16),
              Expanded(
                child: Text(v, textAlign: TextAlign.right, style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600, height: 1.3, color: _ink)),
              ),
            ]),
          ),
      ]),
    );
  }
}

class _MilestoneBreakdown extends HookWidget {
  final List<MilestonePreview> milestones;
  const _MilestoneBreakdown({required this.milestones});

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final isExpanded = useState(true);
    return Column(
      crossAxisAlignment: .start,
      mainAxisSize: .min,
      children: [
        Text(
          l10n.paymentWillBeReleasedInMilestones,
          style: context.typo.bodyMedium.copyWith(
            fontWeight: AppFontWeights.regular,
            color: context.color.grey600,
          ),
        ),
        Gap(Dimens.spacing.sp4),
        Container(
          margin: .only(bottom: Dimens.padding.p40),
          color: context.color.transparent,
          child: ExpansionTile(
            initiallyExpanded: true,
            onExpansionChanged: (value) => isExpanded.value = value,
            trailing: PhosphorIcon(
              isExpanded.value
                  ? PhosphorIconsRegular.caretUp
                  : PhosphorIconsRegular.caretDown,
              size: Dimens.size.s16,
              color: AppColors.brandDeep,
            ),
            tilePadding: .zero,
            minTileHeight: 0,
            visualDensity: .comfortable,
            childrenPadding: .zero,
            collapsedShape: Border(
              bottom: BorderSide(color: context.color.outline),
            ),
            shape: Border(),
            title: Text(
              l10n.milestoneBreakdown,
              style: context.typo.labelSmall.copyWith(
                color: context.color.grey600,
              ),
            ),
            children: List.generate(milestones.length, (int index) {
              final milestone = milestones[index];

              return Container(
                decoration: BoxDecoration(
                  border: Border(
                    top: index == 0
                        ? BorderSide(
                            color: context.color.black.withValues(alpha: .10),
                          )
                        : .none,
                  ),
                ),
                padding: .only(top: Dimens.padding.p12),
                child: Row(
                  children: [
                    Container(
                      width: Dimens.size.s16,
                      height: Dimens.size.s16,
                      decoration: BoxDecoration(
                        shape: .circle,
                        color: context.color.transparent,
                        border: .all(color: context.color.outline),
                      ),
                    ),
                    Gap(Dimens.spacing.sp8),
                    Expanded(
                      child: Column(
                        mainAxisSize: .min,
                        crossAxisAlignment: .start,
                        children: [
                          Row(
                            mainAxisAlignment: .spaceBetween,
                            children: [
                              Text(
                                l10n.milestoneCount(index + 1),
                                style: context.typo.bodyMedium.copyWith(
                                  fontWeight: AppFontWeights.regular,
                                  color: context.color.grey600,
                                ),
                              ),
                              Gap(Dimens.spacing.sp24),
                              Text(
                                DateFormat(
                                  milestone.expectedReleaseDate.year == DateTime.now().year ? 'EEE, d MMM' : 'EEE, d MMM yyyy',
                                ).format(milestone.expectedReleaseDate),
                                style: context.typo.bodySmall.copyWith(
                                  color: context.color.grey600,
                                ),
                              ),
                            ],
                          ),
                          Gap(Dimens.spacing.sp2),
                          Row(
                            mainAxisAlignment: .spaceBetween,
                            children: [
                              Expanded(
                                child: Text(
                                  milestone.name,
                                  style: context.typo.bodyMedium.copyWith(
                                    fontWeight: AppFontWeights.regular,
                                  ),
                                  overflow: .ellipsis,
                                ),
                              ),
                              Gap(Dimens.spacing.sp24),
                              Text(
                                naira(milestone.amount),
                                style: context.typo.labelMedium,
                              ),
                            ],
                          ),
                        ],
                      ),
                    ),
                  ],
                ),
              );
            }),
          ),
        ),
      ],
    );
  }
}

class _ActionFooter extends StatelessWidget {
  const _ActionFooter({
    required this.shortCode,
    required this.user,
    required this.previewAgreement,
    required this.isEligible,
    required this.onPrimaryButtonPressed,
    required this.handleDecline,
    required this.handleGuestRouting,
    required this.canDecline,
    this.onPropose,
  });

  final String shortCode;
  /// A seller invited to a buyer's offer may ask for a different price instead of only accepting or declining.
  final VoidCallback? onPropose;
  final User? user;
  final AgreementPreview previewAgreement;
  final bool isEligible;
  /// Declining never depends on having picked a payout bank.
  final bool canDecline;
  final VoidCallback onPrimaryButtonPressed;
  final VoidCallback handleDecline;
  final Function(String actionIntent) handleGuestRouting;

  @override
  Widget build(BuildContext context) {
    final l10n = AppLocalizations.of(context)!;
    final label = user == null && previewAgreement.amount == 0
        ? tr.linkLogInToView
        : previewAgreement.initiatorRole == InitiatorRole.sender
            ? tr.acceptDeal
            : l10n.continueToPayment;
    return SliverToBoxAdapter(
      child: Padding(
        padding: EdgeInsets.fromLTRB(16, 16, 16, 28 + MediaQuery.of(context).padding.bottom),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          if (previewAgreement.priceAgreed && previewAgreement.initiatorRole == InitiatorRole.sender) ...[
            _Note(icon: PhosphorIconsFill.checkCircle, color: AppColors.success, bg: AppColors.successLight, text: tr.acceptPriceAgreed),
            const Gap(12),
          ] else if (previewAgreement.proposedByMe && previewAgreement.proposedAmount != null) ...[
            _Note(icon: PhosphorIconsFill.hourglassMedium, color: AppColors.amberText, bg: AppColors.amberTint,
                text: tr.acceptYouAskedFor(naira(previewAgreement.proposedAmount!))),
            const Gap(12),
          ],
          const OfflineMoneyNotice(OfflineMoney.accept),
          _BigButton(
            label: label,
            bg: isEligible ? AppColors.primary : AppColors.grey200,
            fg: isEligible ? AppColors.green1000 : AppColors.grey600,
            onTap: isEligible ? onPrimaryButtonPressed : null,
          ),
          if (onPropose != null && canProposePrice(previewAgreement, signedIn: user != null)) ...[
            const Gap(14),
            Center(child: _TextLink(label: tr.acceptProposePrice, fontSize: 14, color: AppColors.brandDeep, onTap: isEligible || user != null ? onPropose : null)),
          ],
          const Gap(16),
          Center(
            child: _TextLink(
              label: 'Decline',
              fontSize: 14,
              color: canDecline ? AppColors.error : AppColors.grey400,
              onTap: canDecline ? () => guestMustSignInToDecline(signedIn: user != null, preview: previewAgreement) ? handleGuestRouting('decline') : handleDecline() : null,
            ),
          ),
        ]),
      ),
    );
  }
}

/// A seller (signed in, invited) can ask for a different price on a one-payment offer that has no delivery price yet.
bool canProposePrice(AgreementPreview p, {required bool signedIn}) =>
    signedIn && p.isInvitee && p.amount > 0 && p.initiatorRole == InitiatorRole.sender &&
    p.disbursementType == DisbursementType.oneTime && (p.deliveryFee ?? 0) == 0 &&
    const [AgreementStatus.awaitingRecipient].contains(p.status);

class _Note extends StatelessWidget {
  const _Note({required this.icon, required this.color, required this.bg, required this.text});
  final IconData icon;
  final Color color, bg;
  final String text;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(12)),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          PhosphorIcon(icon, size: 16, color: color),
          const Gap(8),
          Expanded(child: Text(text, style: TextStyle(fontSize: 13, height: 1.4, color: color, fontWeight: FontWeight.w500))),
        ]),
      );
}

/// Asks the buyer for a different price. The buyer agrees or keeps theirs; nothing is paid until the seller accepts.
Future<void> showProposePriceSheet(BuildContext context, WidgetRef ref, {required String shortCode, required double offered}) async {
  final sent = await showModalBottomSheet<bool>(
    context: context,
    isScrollControlled: true,
    backgroundColor: Colors.white,
    shape: const RoundedRectangleBorder(borderRadius: BorderRadius.vertical(top: Radius.circular(20))),
    builder: (sheet) => _ProposeSheet(shortCode: shortCode, offered: offered),
  );
  if (sent == true) {
    ref.invalidate(acceptAgreementViewModelProvider(shortCode));
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr.sentWellTellYouWhenThe)));
  }
}

class _ProposeSheet extends HookConsumerWidget {
  const _ProposeSheet({required this.shortCode, required this.offered});
  final String shortCode;
  final double offered;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final amount = useTextEditingController();
    final note = useTextEditingController();
    useListenable(amount);
    final busy = useState(false);
    final error = useState<String?>(null);
    final value = int.tryParse(amount.text.replaceAll(RegExp(r'[^0-9]'), ''));
    final ready = value != null && value >= CleerRules.minDealAmount && value != offered.round() && !busy.value;
    Future<void> send() async {
      if (!ready) return;
      busy.value = true;
      error.value = null;
      try {
        await runGrowth(ref.read(growthRepositoryProvider), 'proposePrice', {'shortCode': shortCode, 'amount': value, 'note': note.text.trim()});
        if (context.mounted) Navigator.of(context).pop(true);
      } catch (e) {
        error.value = failureText(e);
      } finally {
        if (context.mounted) busy.value = false;
      }
    }

    return Padding(
      padding: EdgeInsets.fromLTRB(16, 18, 16, 16 + MediaQuery.of(context).viewInsets.bottom),
      child: SafeArea(
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(tr.proposeADifferentPrice, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: _ink)),
          const Gap(4),
          Text(tr.theBuyerOfferedTheyCanAgree('${naira(offered)}'),
              style: const TextStyle(fontSize: 13, height: 1.4, color: AppColors.grey700)),
          const Gap(14),
          TextField(
            controller: amount,
            autofocus: true,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(10)],
            decoration: InputDecoration(labelText: tr.acceptYourPrice, prefixText: '₦ '),
          ),
          const Gap(10),
          TextField(
            controller: note,
            maxLength: 200,
            decoration: InputDecoration(labelText: tr.acceptWhyOptional, hintText: tr.acceptWhyHint),
          ),
          if (error.value != null) ...[
            Text(error.value!, style: const TextStyle(fontSize: 13, color: AppColors.error)),
            const Gap(8),
          ],
          const Gap(6),
          _BigButton(
            label: busy.value ? tr.acceptSending : tr.acceptSendToBuyer,
            bg: ready ? AppColors.primary : AppColors.grey200,
            fg: ready ? AppColors.green1000 : AppColors.grey600,
            onTap: ready ? send : null,
          ),
        ]),
      ),
    );
  }
}

/// Declining is recorded on the server and the sender is told, so a guest signs in first (then the decline runs).
bool guestMustSignInToDecline({required bool signedIn, required AgreementPreview preview}) => !signedIn;

class _PayoutChooser extends ConsumerWidget {
  const _PayoutChooser({required this.selected, required this.shortCode});
  final ValueNotifier<PayoutDestination?> selected;
  final String shortCode;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final banks =
        ref.watch(userPayoutDestinationsProvider).value ??
        const <PayoutDestination>[];
    // A pay-to-a-bank-account deal pays only into the account the buyer named: the seller is shown that account and
    // asked for it, not offered a choice the server would refuse.
    final named = ref.watch(namedPayoutProvider(shortCode));
    if (named.isLoading) return const SizedBox.shrink();
    if (named.value case final account?) return NamedPayoutCard(named: account, saved: banks, selected: selected);
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Gap(Dimens.spacing.sp20),
        Text(tr.chooseYourPayoutBank, style: context.typo.titleSmall),
        Gap(Dimens.spacing.sp4),
        Text(
          tr.mustBeInYourName,
          style: context.typo.bodySmall.copyWith(color: context.color.grey600),
        ),
        Gap(Dimens.spacing.sp12),
        for (final b in banks)
          InkWell(
            onTap: () => selected.value = b,
            borderRadius: BorderRadius.circular(12),
            child: Container(
              margin: const EdgeInsets.only(bottom: 8),
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(
                color: context.color.white,
                borderRadius: BorderRadius.circular(12),
                border: Border.all(
                  color:
                      selected.value?.accountNumber == b.accountNumber &&
                          selected.value?.bankCode == b.bankCode
                      ? AppColors.brandDeep
                      : context.color.outline,
                  width: 2,
                ),
              ),
              child: Column(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  Text(
                    '${b.bankName} ••••${b.accountNumber.substring(b.accountNumber.length - 4)}',
                    style: context.typo.titleSmall,
                  ),
                  Text(
                    b.accountName,
                    style: context.typo.bodySmall.copyWith(
                      color: context.color.grey600,
                    ),
                  ),
                ],
              ),
            ),
          ),
        AddBankAccountTrigger.card(
          onResult: (b) {
            selected.value = b;
            ref.invalidate(userPayoutDestinationsProvider);
          },
        ),
      ],
    );
  }
}

/// On a seller's invite: lets the buyer price courier delivery to their address and keeps their choice until they accept.
class InviteCourierTile extends ConsumerWidget {
  const InviteCourierTile({super.key, required this.shortCode, required this.itemTotal});
  final String shortCode;
  final double itemTotal;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final chosen = ref.watch(pendingCourierQuoteProvider(shortCode));
    Future<void> choose() async {
      final me = ref.read(userProfileProvider).value;
      final choice = await CustomBottomSheet.show<BuyDeliveryChoice>(
        context: context,
        child: BuyDeliverySheet(shortCode: shortCode, itemTotal: itemTotal, buyerName: me == null ? null : '${me.firstName} ${me.lastName}'.trim(), buyerPhone: me?.phoneNumber),
      );
      if (choice != null) ref.read(pendingCourierQuoteProvider(shortCode).notifier).state = choice.quote;
    }

    return Container(
      key: const ValueKey('invite-courier'),
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: AppColors.border)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(chosen == null ? tr.inviteCourierHelp : tr.inviteCourierChosen(chosen.providerName), style: const TextStyle(fontSize: 13, height: 1.35, color: _ink)),
        const Gap(10),
        OutlinedButton(onPressed: choose, child: Text(chosen == null ? tr.inviteSeePrices : tr.deliverySeePrices)),
      ]),
    );
  }
}


/// On a buyer's deal with their address: where it is going (the area only) and that the seller chooses delivery next.
class _DeliveryToChooseNote extends StatelessWidget {
  const _DeliveryToChooseNote({required this.area, required this.abroad});
  final String? area;
  final bool abroad;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: AppColors.surfaceSoft, borderRadius: BorderRadius.circular(12)),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Icon(Icons.local_shipping_outlined, size: 20, color: AppColors.grey700),
          const Gap(10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (area != null && area!.isNotEmpty) Text(tr.sdcDeliveringTo(area!), style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.grey1000)),
              const Gap(2),
              Text(abroad ? tr.acceptChooseDeliveryAbroad : tr.acceptChooseDelivery, style: const TextStyle(fontSize: 13, height: 1.4, color: AppColors.grey800)),
            ]),
          ),
        ]),
      );
}


/// On a seller's request with courier delivery: what happens after the buyer accepts.
class _BuyerAddressNextNote extends StatelessWidget {
  const _BuyerAddressNextNote({required this.abroad});
  final bool abroad;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: AppColors.surfaceSoft, borderRadius: BorderRadius.circular(12)),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const Icon(Icons.local_shipping_outlined, size: 20, color: AppColors.grey700),
          const Gap(10),
          Expanded(child: Text(abroad ? tr.buyerAddressNextAbroad : tr.buyerAddressNext, style: const TextStyle(fontSize: 13, height: 1.4, color: AppColors.grey800))),
        ]),
      );
}


/// On a pay-to-a-bank-account deal: the account the buyer named, and the one step that makes accepting possible.
/// If the seller already has that account saved it is chosen for them; if not, they add it here.
class NamedPayoutCard extends HookConsumerWidget {
  const NamedPayoutCard({super.key, required this.named, required this.saved, required this.selected});
  final NamedPayout named;
  final List<PayoutDestination> saved;
  final ValueNotifier<PayoutDestination?> selected;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final match = saved.where(named.matches).firstOrNull;
    final addedAnother = useState(false);
    // Never leave some other bank chosen: only the named account can be sent with the acceptance.
    useEffect(() {
      final current = selected.value;
      final same = current?.accountNumber == match?.accountNumber && current?.bankCode == match?.bankCode;
      if (!same) WidgetsBinding.instance.addPostFrameCallback((_) => selected.value = match);
      return null;
    }, [match?.accountNumber, match?.bankCode]);

    final bankName = ref.watch(getBanksProvider(CountryCode.NG)).value?.where((b) => b.code == named.bankCode).firstOrNull?.name;
    final account = '${bankName ?? tr.namedPayoutTheBank} ••••${named.last4}';
    return Column(
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Gap(Dimens.spacing.sp20),
        Text(tr.namedPayoutTitle, style: context.typo.titleSmall),
        Gap(Dimens.spacing.sp4),
        Text(tr.namedPayoutBody, style: context.typo.bodySmall.copyWith(color: context.color.grey600)),
        Gap(Dimens.spacing.sp12),
        Container(
          key: const Key('namedPayout'),
          padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(
            color: context.color.white,
            borderRadius: BorderRadius.circular(12),
            border: Border.all(color: match != null ? AppColors.brandDeep : context.color.outline, width: 2),
          ),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(account, style: context.typo.titleSmall),
            if (named.accountName != null) Text(named.accountName!, style: context.typo.bodySmall.copyWith(color: context.color.grey600)),
          ]),
        ),
        Gap(Dimens.spacing.sp8),
        if (match != null)
          Text(tr.namedPayoutSaved, key: const Key('namedPayoutSaved'), style: context.typo.bodySmall.copyWith(color: AppColors.success))
        else ...[
          Text(
            addedAnother.value ? tr.namedPayoutDifferent(account) : tr.namedPayoutAdd,
            key: Key(addedAnother.value ? 'namedPayoutDifferent' : 'namedPayoutAdd'),
            style: context.typo.bodySmall.copyWith(color: addedAnother.value ? AppColors.error : context.color.grey600),
          ),
          Gap(Dimens.spacing.sp8),
          AddBankAccountTrigger.card(
            onResult: (added) {
              ref.read(userPayoutDestinationsProvider.notifier).addLocal(added);
              addedAnother.value = !named.matches(added);
            },
          ),
        ],
        Gap(Dimens.spacing.sp8),
        Text(tr.namedPayoutNotYours, style: context.typo.bodySmall.copyWith(color: context.color.grey600)),
      ],
    );
  }
}
