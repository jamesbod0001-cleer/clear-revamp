import 'package:cleer/ui/preview/guest_gate.dart' show blockedInPreview;
import 'package:cleer/domain/providers/api/live_sync_provider.dart';
import 'package:cleer/ui/delivery/widgets/seller_delivery_choice.dart';
import 'package:cleer/ui/agreements/create_agreement/widgets/linked_bank_accounts_bottom_sheet.dart';
import 'package:cleer/ui/common/payout_move_secret.dart';
import 'package:cleer/domain/providers/agreement/agreement_provider.dart';
import 'package:cleer_api/src/services/api/client_write.dart' show sendClientWriteForResult;
import 'package:amplify_flutter/amplify_flutter.dart' show Amplify;
import 'package:cleer/ui/storefront/widgets/buy_delivery_sheet.dart' show changeCourierDelivery, offerCourier, confirmParcel;
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/core/format/naira.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart' show failureText;
import 'package:cleer/domain/providers/v7/cancel_providers.dart';
import 'package:cleer_api/cleer_api.dart' show deliveryRepositoryProvider;
import 'package:cleer/domain/providers/trust/trust_history_provider.dart';
import 'package:cleer/routing/routes.dart' show DisputeRoute;
import 'package:cleer/ui/core/localization/generated/app_localizations.dart';
import 'package:cleer/ui/abroad/abroad_screens.dart' show AbroadTotalScreen;
import 'package:cleer/ui/payment_orchestrator/widgets/payment_orchestrator_view.dart';
import 'package:cleer/ui/support/widgets/ava_button.dart' show pushOverAppActions;
import 'package:cleer_core/cleer_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';

/// v7 · everything cancel/refund on Agreement details, driven by the server's cancelOptions.
/// Literal colours (same palette as DeliveredItemCard) so it works without extra theme tokens.
const _navy = AppColors.secondary, _ink = AppColors.grey1000, _muted = AppColors.grey600, _line = AppColors.border;
const _red = AppColors.error, _redBg = AppColors.errorLight, _amber = AppColors.amberText, _amberBg = AppColors.amberTint;
const _green = AppColors.success, _greenBg = AppColors.successLight, _mint = AppColors.primary;
String _naira(num v) => naira(v);
String _when(DateTime? d) => d == null ? '' : DateFormat('EEE d MMM, h:mm a').format(d);
String _left(DateTime? d) {
  if (d == null) return '';
  final m = d.difference(DateTime.now()).inMinutes;
  if (m <= 0) return 'now';
  return m >= 120 ? tr.hLeft('${(m / 60).round()}') : tr.mLeft('${m}');
}

void _toast(BuildContext c, String t) => ScaffoldMessenger.of(c).showSnackBar(SnackBar(content: Text(t)));

Future<void> _run(BuildContext context, Future<Map<String, dynamic>> Function() f, String ok) async {
  try { await f(); if (context.mounted) _toast(context, ok); }
  catch (e) { if (context.mounted) _toast(context, failureText(e)); }
}

class AgreementCancelSection extends ConsumerWidget {
  const AgreementCancelSection({super.key, required this.agreement, this.inSheet = false});
  final Agreement agreement;
  /// In the "Cancel & refund" sheet this section is the whole content, so it always says something.
  final bool inSheet;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = agreement.id!;
    final options = ref.watch(cancelOptionsProvider(id));
    final o = options.value;
    if (o == null) {
      if (options.hasError) return _LoadFailed(text: tr.cancelOptionsLoadFailed, onRetry: () => ref.invalidate(cancelOptionsProvider(id)));
      return inSheet ? const Padding(padding: EdgeInsets.symmetric(vertical: 24), child: Center(child: CircularProgressIndicator(color: AppColors.brandDeep))) : const SizedBox.shrink();
    }
    // These options are fetched once, but the deal updates live (for example when the payment webhook funds it).
    // If the live deal has moved past the before-payment stage, the fetched options are stale: refresh them and
    // show nothing meanwhile, so a paid deal never shows "pay to lock it in".
    const beforePayment = {'AWAITING_RECIPIENT', 'AWAITING_FUNDING'};
    final live = agreement.status;
    if (beforePayment.contains(o.status) &&
        live != AgreementStatus.awaitingRecipient && live != AgreementStatus.awaitingFunding) {
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) ref.invalidate(cancelOptionsProvider(id));
      });
      return const SizedBox.shrink();
    }
    if (o.lateBookingCancelled) {
      return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        _Card(tone: _Tone.info, icon: Icons.event_busy_outlined, title: tr.businessBookingCancelled,
          body: tr.businessBookingLateCancelResult),
        if (o.isBuyer) RefundStatusTile(agreementId: id),
      ]);
    }
    final req = o.request;
    final cards = <Widget>[
      // The seller's payout is held: the bank account isn't in their verified name. They move it themselves.
      // Or its account was removed: the same fix, choose another account.
      if ((agreement.payoutNameHold || agreement.payoutAccountMissing) && !o.isBuyer)
        _Card(tone: _Tone.warn, icon: Icons.account_balance_outlined,
          title: agreement.payoutNameHold ? tr.payoutNameHoldTitle : tr.payoutAccountGoneTitle,
          body: agreement.payoutNameHold ? tr.payoutNameHoldBody : tr.payoutAccountGoneBody,
          primary: (tr.useAnotherAccount, () async {
            final d = await LinkedBankAccountsBottomSheet.show(context);
            if (d == null || !context.mounted) return;
            // The server wants the PIN (or password) to send this deal's money to another account.
            final secret = await askPayoutMoveSecret(context);
            if (secret == null || !context.mounted) return;
            await _run(context, () => sendClientWriteForResult(Amplify.API, 'useAnotherPayoutAccount', {'agreementId': id, 'accountNumber': d.accountNumber, 'bankCode': d.bankCode, 'pin': secret, 'password': secret}), tr.payoutAccountChanged);
            ref.invalidate(agreementDetailsProvider(id));
            dealTouched(id);
          })),
      // ---- before payment ----
      // "Waiting for the seller to accept" is the details page's one waiting card (AwaitingResponseCard).
      // The buyer says where it goes first; the seller then chooses delivery; then the buyer reviews one total and pays.
      if (o.status == 'AWAITING_FUNDING' && o.isBuyer && agreement.needsDeliveryAddress)
        // A parcel going abroad says so before the form opens: the form asks for a country, and the seller prices
        // DHL, UPS or FedEx to it.
        _Card(key: const ValueKey('buyer-address-card'), tone: _Tone.info, icon: agreement.shippedAbroad ? Icons.public : Icons.location_on_outlined,
          title: agreement.shippedAbroad ? tr.bdaTitleAbroad : tr.bdaTitle, body: agreement.shippedAbroad ? tr.bdaBodyAbroad : tr.bdaBody,
          primary: (tr.bdaButton, () { setBuyerDeliveryAddress(context, ref, agreement); })),
      // Going abroad, no address yet: the seller has nothing to do, and is told what happens next (there is no
      // "Offer courier delivery" here, which is for couriers inside Nigeria).
      if (agreement.shippedAbroad && !o.isBuyer && !agreement.hasDeliveryAddress && !agreement.shopOrder && (o.status == 'AWAITING_FUNDING' || o.status == 'AWAITING_RECIPIENT'))
        _Card(key: const ValueKey('seller-abroad-wait-card'), tone: _Tone.info, icon: Icons.public, title: tr.abroadSellerWaitTitle, body: tr.abroadSellerWaitBody),
      if (o.isBuyer && agreement.hasDeliveryAddress && agreement.deliveryChoice == null && (o.status == 'AWAITING_FUNDING' || (o.status == 'AWAITING_RECIPIENT' && o.acceptedAt != null)))
        _Card(tone: _Tone.info, icon: Icons.hourglass_top, title: tr.waitSellerDelivery, body: tr.waitSellerDeliveryBody,
          secondary: (tr.bdaChange, () { setBuyerDeliveryAddress(context, ref, agreement); })),
      // Abroad-4-Total: a parcel going abroad gets the full price on its own page (shipping, fees, a foreign card, dates).
      if (o.status == 'AWAITING_FUNDING' && o.isBuyer && o.acceptedAt != null && agreement.shippedAbroad && agreement.deliveryChoiceSummary != null && agreement.id != null)
        _Card(tone: _Tone.info, icon: Icons.public, title: tr.abroadTotalTitle, body: tr.abroadTotalEntry,
          primary: (tr.abroadTotalOpen, () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => AbroadTotalScreen(agreementId: agreement.id!))))),
      if (o.status == 'AWAITING_FUNDING' && o.isBuyer && o.acceptedAt != null && !agreement.needsDeliveryAddress && !(agreement.hasDeliveryAddress && agreement.deliveryChoice == null))
        // The seller set the delivery price: the buyer sees the whole sum and agrees by paying, or declines it (no
        // cost), which sends delivery back to the seller to choose again.
        if (_mayDeclineDelivery) _Card(tone: _Tone.good, icon: Icons.check_circle, title: tr.checkTotalTitle,
          body: [?deliverySummaryLine(agreement), o.payBy == null ? tr.heldUntilYouConfirmDelivery : tr.payByToKeepDeal(_when(o.payBy))].join('\n'),
          rows: [
            (tr.item, _naira(agreement.breakdown.item)),
            (tr.delivery, _naira(agreement.breakdown.delivery)),
            if (agreement.breakdown.buyerFee > 0) (tr.paymentFee, _naira(agreement.breakdown.buyerFee)),
            (tr.youPay, _naira(agreement.breakdown.buyerTotal)),
          ],
          primary: (tr.agreeAndPay(_naira(agreement.breakdown.buyerTotal)), () => openPayIntoEscrow(context, agreement)),
          secondary: (tr.declineDeliveryPrice, () => _confirmDeclineDelivery(context, ref)),
          link: agreement.hasDeliveryAddress && !agreement.shopOrder ? (tr.bdaChange, () { setBuyerDeliveryAddress(context, ref, agreement); }) : null)
        else _Card(tone: _Tone.good, icon: Icons.check_circle, title: tr.sellerAcceptedPayToLockIt,
          body: [?deliverySummaryLine(agreement), o.payBy == null ? tr.heldUntilYouConfirmDelivery : tr.payByToKeepDeal(_when(o.payBy))].join('\n'),
          // The amount at the top of the page has no payment fee in it: the sum is shown so the button's figure adds up.
          rows: agreement.breakdown.buyerFee > 0 ? [
            (tr.item, _naira(agreement.breakdown.item)),
            if (agreement.breakdown.delivery > 0) (tr.delivery, _naira(agreement.breakdown.delivery)),
            (tr.paymentFee, _naira(agreement.breakdown.buyerFee)),
            (tr.youPay, _naira(agreement.breakdown.buyerTotal)),
          ] : const [],
          primary: (tr.pay('${_naira(agreement.breakdown.buyerTotal)}'), () => openPayIntoEscrow(context, agreement)),
          // The buyer's own address: changing it sends delivery back to the seller to price again before paying.
          // Otherwise (shops, links, older deals) a courier price can be added before paying; once the seller has
          // accepted a deal with courier delivery the buyer can't take it out, unless the seller changed the price
          // afterwards (the server decides: courierRemovable).
          secondary: agreement.hasDeliveryAddress && !agreement.shopOrder
              ? (tr.bdaChange, () { setBuyerDeliveryAddress(context, ref, agreement); })
              : (agreement.deliveryFee ?? 0) > 0
                  ? (agreement.courierRemovable ? (tr.deliveryRemoveCourier, () { changeCourierDelivery(context, ref, agreement); }) : null)
                  : (agreement.courierAvailable ? (tr.deliveryAddCourier, () { changeCourierDelivery(context, ref, agreement); }) : null)),
      // The buyer's address is in: the seller chooses a courier price or to deliver it themselves, so the buyer can pay.
      if (agreement.sellerMustChooseDelivery && !o.isBuyer)
        _Card(tone: _Tone.warn, icon: Icons.local_shipping_outlined, title: tr.sellerChooseTitle,
          body: [tr.sellerChooseBody(agreement.deliveryArea ?? ''), if ((o.acceptBy ?? o.payBy) != null) tr.sellerChooseBy(_when(o.status == 'AWAITING_RECIPIENT' ? o.acceptBy : o.payBy))].join('\n'),
          primary: (tr.sdcTitle, () { chooseDeliveryAsSeller(context, ref, agreementId: id, area: agreement.deliveryArea, abroad: agreement.shippedAbroad,
            deal: PaymentBreakdown.of(item: agreement.breakdown.item, feeBearer: agreement.feeBearer, feeWaived: agreement.feeWaived)); })),
      // The buyer's courier price was for a parcel they guessed: the seller confirms it or corrects the weight.
      if (agreement.parcelToConfirmKg != null && !o.isBuyer)
        _Card(tone: _Tone.warn, icon: Icons.inventory_2_outlined, title: tr.acceptParcelTitle,
          body: tr.acceptParcelBody(agreement.parcelToConfirmKg! == agreement.parcelToConfirmKg!.roundToDouble() ? '${agreement.parcelToConfirmKg!.round()}' : '${agreement.parcelToConfirmKg}'),
          primary: (tr.acceptParcelYes, () { confirmParcel(context, ref, agreement); }),
          secondary: (tr.acceptParcelChange, () { confirmParcel(context, ref, agreement, change: true); })),
      // The seller of a one-off sale of goods can let the buyer see and pay a courier price before paying.
      if (agreement.canOfferCourier && !o.isBuyer && !agreement.hasDeliveryAddress)
        _Card(tone: _Tone.info, icon: Icons.local_shipping_outlined, title: tr.offerCourierTitle,
          body: agreement.courierOffered ? tr.offerCourierOn : tr.offerCourierBody,
          primary: (agreement.courierOffered ? tr.offerCourierChange : tr.offerCourierButton, () { offerCourier(context, ref, agreement); }),
          secondary: agreement.courierOffered ? (tr.offerCourierStop, () { offerCourier(context, ref, agreement, stop: true); }) : null),
      // "Waiting for the buyer to pay" is the details page's one waiting card (AwaitingResponseCard).

      // ---- cancel requests ----
      if (req?.status == 'PENDING' && req!.byMe)
        _Card(tone: _Tone.warn, icon: Icons.schedule, title: tr.youAskedToCancel,
          body: tr.waitingForAReplyIfThey('${_left(req.respondBy)}'),
          secondary: (tr.withdrawRequest, () => _run(context, () => withdrawCancel(ref, id), tr.requestWithdrawn))),
      if (req?.status == 'PENDING' && !req!.byMe)
        _Card(tone: _Tone.bad, icon: Icons.help_outline, title: tr.theyWantToCancel,
          body: tr.replyByOrItGoesTo('${req.reason ?? ''}', '${_mutualLine(o)}', '${_when(req.respondBy)}'),
          primary: (tr.agreeToCancel, () => _confirmRespond(context, ref, o, true)),
          secondary: (tr.decline, () => _confirmRespond(context, ref, o, false))),
      if (req?.status == 'REVIEW')
        _Card(tone: _Tone.info, icon: Icons.verified_user_outlined, title: tr.cleerIsCheckingThisCancellation,
          body: tr.bothOfYouAgreedCancellationsOver),
      if (req?.status == 'DECLINED' && req!.byMe)
        _Card(tone: _Tone.warn, icon: Icons.block, title: tr.cancelRequestDeclined,
          body: tr.theAgreementContinuesIfSomethingIs),
      if (req?.status == 'REVIEW_REJECTED')
        _Card(tone: _Tone.warn, icon: Icons.block, title: tr.cancellationNotApproved,
          body: tr.theAgreementContinuesReportAProblem),

      // ---- seller didn't deliver ----
      if (o.canNoDelivery)
        _Card(tone: _Tone.bad, icon: Icons.local_shipping_outlined, title: tr.sellerHasnTDelivered,
          body: tr.nothingWasSentByTheDelivery('${_naira(o.previews['SELLER_NO_DELIVERY']?.refund ?? o.paid)}'),
          primary: (tr.cancelRefund, () => _confirm(context, title: tr.cancelForNonDelivery,
            body: tr.youGetBackToTheMethod('${_naira(o.previews['SELLER_NO_DELIVERY']?.refund ?? o.paid)}'),
            cta: tr.cancelRefund, onYes: () => _run(context, () => cancelForNoDelivery(ref, id), tr.cancelledYourRefundHasStarted)))),
    ];

    final actions = <Widget>[
      if (o.canCancelNow || o.canDecline)
        TextButton.icon(onPressed: () => _confirmCancelNow(context, ref, o), icon: const Icon(Icons.close, size: 18),
          label: Text(o.canDecline ? tr.declineAgreement6da26 : tr.cancelDeal), style: TextButton.styleFrom(foregroundColor: _red)),
      if (o.canRequest)
        TextButton.icon(onPressed: () => RequestCancelSheet.show(context, agreementId: id, options: o), icon: const Icon(Icons.undo, size: 18),
          label: Text(tr.askToCancel), style: TextButton.styleFrom(foregroundColor: _red)),
      if (o.mustDispute)
        Padding(padding: EdgeInsets.symmetric(vertical: 8), child: Text(o.shipped ? tr.itSOnItsWaySo913c8 : tr.cancelNeedsDisputeUnderWay, style: TextStyle(fontSize: 12, color: _muted))),
      if (!o.canNoDelivery && o.status != 'DISPUTED' && o.isBuyer && !o.shipped && o.noDeliveryFrom != null && o.noDeliveryFrom!.isAfter(DateTime.now()))
        Padding(padding: const EdgeInsets.only(top: 4), child: Text(tr.ifNothingIsSentYouCan('${_when(o.noDeliveryFrom)}'), style: const TextStyle(fontSize: 12, color: _muted))),
    ];
    if (cards.isEmpty && actions.isEmpty) {
      if (!inSheet) return const SizedBox.shrink();
      if (agreement.status != AgreementStatus.disputed) return Padding(padding: const EdgeInsets.only(bottom: 12), child: Text(tr.cancelNothingToDo, style: const TextStyle(fontSize: 14, height: 1.45, color: _muted)));
      return Padding(padding: const EdgeInsets.only(bottom: 12), child: _Card(tone: _Tone.info, icon: Icons.gavel_outlined, title: tr.cancelInDisputeTitle, body: tr.cancelInDisputeBody,
        primary: (tr.cancelOpenDispute, () {
          final router = GoRouter.of(context);
          Navigator.pop(context);
          router.push(DisputeRoute(id: id).location);
        })));
    }
    return Padding(padding: const EdgeInsets.only(bottom: 12), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 10, children: [
      ...cards,
      if (actions.isNotEmpty) Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: actions),
    ]));
  }

  // Responding: a buyer is answering the SELLER's request; a seller is answering the BUYER's. The money is the same
  // either way: the payment fee is not refunded, and nobody owes anything afterwards.
  String _mutualLine(CancelOptions o) {
    final p = o.previews[o.isBuyer ? 'SELLER_CANCEL' : 'MUTUAL'];
    if (p == null) return '';
    return o.isBuyer
        ? tr.ifYouAgreeYouGetThe('${_naira(p.refund)}')
        : tr.ifYouAgreeTheBuyerGets('${_naira(p.refund)}');
  }

  /// The server decides (courierRemovable): true only for a delivery price the seller set.
  bool get _mayDeclineDelivery => agreement.courierRemovable && (agreement.deliveryFee ?? 0) > 0;

  Future<void> _confirmDeclineDelivery(BuildContext context, WidgetRef ref) => _confirm(context,
      title: tr.declineDeliveryTitle,
      body: tr.declineDeliveryBody,
      cta: tr.declineDeliveryPrice,
      onYes: () async {
        await _run(context, () async {
          final r = await ref.read(deliveryRepositoryProvider).action(agreement.id!, 'selectQuote', {'clear': true});
          final failure = r.exceptionOrNull();
          if (failure != null) throw failure;
          return const <String, dynamic>{};
        }, tr.declineDeliverySent);
        ref.invalidate(agreementDetailsProvider(agreement.id!));
        ref.invalidate(cancelOptionsProvider(agreement.id!));
      });

  Future<void> _confirmRespond(BuildContext context, WidgetRef ref, CancelOptions o, bool accept) => _confirm(context,
      title: accept ? tr.agreeToCancelbe389 : tr.declineTheRequest,
      body: accept
          ? '${_mutualLine(o)}${o.request?.needsReview == true ? tr.cleerChecksCancellationsOver50000 : ''}'
          : tr.theAgreementContinuesTheyCanStill,
      cta: accept ? tr.agreeToCancel : tr.decline,
      destructive: accept,
      onYes: () => _run(context, () => respondCancel(ref, agreement.id!, accept), accept ? tr.done : tr.requestDeclined));

  /// Prototype cw2: cancelling an agreement the other side has accepted, before payment, costs Trust Score points.
  Future<void> _confirmCancelAfterAccept(BuildContext context, WidgetRef ref, CancelOptions o) async {
    final l10n = AppLocalizations.of(context)!;
    // The score is read from the server; if it can't be read the sheet says how many points go, not a made-up score.
    final score = await ref.read(trustHistoryProvider.future).then((h) => h.score).catchError((_) => null);
    if (!context.mounted) return;
    final penalty = o.cancelTrustPenalty;
    final warningBody = score == null
        ? l10n.cancelTrustWarningBodyNoScore('$penalty')
        : l10n.cancelTrustWarningBodyScore('$score', '${(score - penalty).clamp(0, 100)}');
    await _confirm(context,
        title: l10n.cancelAfterAcceptTitle,
        body: l10n.cancelAfterAcceptBody,
        cta: l10n.cancelThisAgreementCta,
        dismissLabel: l10n.keepAgreement,
        warningTitle: l10n.cancelTrustWarningTitle,
        warningBody: warningBody,
        onYes: () async {
          await _run(context, () => cancelNow(ref, agreement.id!), tr.cancelled);
          ref.invalidate(trustHistoryProvider);
        });
  }

  Future<void> _confirmCancelNow(BuildContext context, WidgetRef ref, CancelOptions o) {
    if (o.cancelTrustPenalty > 0 && !o.canDecline) return _confirmCancelAfterAccept(context, ref, o);
    final sellerCancelsBooking = o.cancelNowReason == 'SELLER_CANCEL';
    final buyerCancelsLate = o.cancelNowReason == 'BUYER_LATE_BOOKING_CANCEL';
    final p = o.previews[sellerCancelsBooking ? 'SELLER_CANCEL' : o.canDecline ? 'SELLER_DECLINED' : 'BUYER_BEFORE_ACCEPT'];
    final body = buyerCancelsLate ? tr.businessBookingLateCancelConfirm : o.canDecline || sellerCancelsBooking
        ? tr.theBuyerGetsBackIncludingThe('${_naira(p?.refund ?? o.paid)}')
        : o.paid > 0 && p != null
            ? tr.youGetBackThePaymentFee('${_naira(p.refund)}', '${_naira(p.feeKept)}')
            : tr.nothingHasBeenPaidSoThere;
    return _confirm(context, title: o.canDecline ? tr.declineThisAgreement : tr.cancelAgreementConfirmationTitle, body: body,
        cta: o.canDecline ? tr.decline : tr.yesCancel3d169,
        onYes: () => _run(context, () => cancelNow(ref, agreement.id!, decline: o.canDecline), o.canDecline ? tr.declined : tr.cancelled));
  }
}

/// [destructive] (the default) paints the confirm red: it cancels or declines the deal. The way back is outlined.
Future<void> _confirm(BuildContext context, {required String title, required String body, required String cta, required Future<void> Function() onYes, String? dismissLabel, String? warningTitle, String? warningBody, bool destructive = true}) async {
  // Look-around mode: every cancel, decline and refund here asks the guest to sign up instead.
  if (blockedInPreview(context)) return;
  final ok = await showModalBottomSheet<bool>(context: context, showDragHandle: true, backgroundColor: Colors.white, builder: (c) => SafeArea(child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600, color: _ink)),
          const SizedBox(height: 8),
          Text(body, style: const TextStyle(fontSize: 14, height: 1.45, color: _muted)),
          if (warningTitle != null) ...[
            const SizedBox(height: 16),
            // Prototype warning alert: amber tone, bold title, plain body.
            Container(
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: AppColors.amberTint, border: Border.all(color: AppColors.warningLight), borderRadius: BorderRadius.circular(12)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(warningTitle, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w700, color: AppColors.warning)),
                if (warningBody != null) ...[
                  const SizedBox(height: 3),
                  Text(warningBody, style: const TextStyle(fontSize: 13, height: 1.4, color: AppColors.warning)),
                ],
              ]),
            ),
          ],
          SizedBox(height: 20),
          SizedBox(height: 48, child: FilledButton(key: const ValueKey('confirm-yes'), onPressed: () => Navigator.pop(c, true), style: destructive ? FilledButton.styleFrom(backgroundColor: _red, foregroundColor: Colors.white) : null, child: Text(cta))),
          const SizedBox(height: 8),
          SizedBox(height: 48, child: OutlinedButton(key: const ValueKey('confirm-back'), onPressed: () => Navigator.pop(c, false), child: Text(dismissLabel ?? tr.notNow))),
        ]),
      )));
  if (ok == true) await onYes();
}

class RequestCancelSheet extends HookConsumerWidget {
  RequestCancelSheet({super.key, required this.agreementId, required this.options});
  final String agreementId;
  final CancelOptions options;

  static Future<void> show(BuildContext context, {required String agreementId, required CancelOptions options}) async {
    if (blockedInPreview(context)) return;
    await showModalBottomSheet<void>(context: context, isScrollControlled: true, showDragHandle: true, backgroundColor: Colors.white, builder: (_) => RequestCancelSheet(agreementId: agreementId, options: options));
  }

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final chips = options.isBuyer
        ? [tr.iNoLongerNeedIt, tr.foundItElsewhere, tr.sellerIsTooSlow, tr.orderedByMistake]
        : [tr.outOfStock, tr.canTDeliverToThatArea, tr.priceChanged, tr.buyerAskedMeTo];
    final text = useTextEditingController();
    final picked = useState<String?>(null);
    final busy = useState(false);
    useListenable(text);
    final reason = [picked.value, text.text.trim()].where((s) => s != null && s.isNotEmpty).join('. ');
    // Asking: buyer's own choice keeps the fee; a seller asking means the buyer is refunded in full and the fee comes from the seller.
    final p = options.previews[options.isBuyer ? 'MUTUAL' : 'SELLER_CANCEL'];
    return Padding(
      padding: EdgeInsets.fromLTRB(20, 0, 20, 16 + MediaQuery.viewInsetsOf(context).bottom),
      child: SafeArea(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(tr.askToCancel, style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600, color: _ink)),
        const SizedBox(height: 6),
        Text(tr.theOtherSideHas24Hours, style: TextStyle(fontSize: 14, height: 1.45, color: _muted)),
        const SizedBox(height: 14),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final c in chips) ChoiceChip(label: Text(c), selected: picked.value == c, onSelected: (s) => picked.value = s ? c : null),
        ]),
        const SizedBox(height: 12),
        TextField(controller: text, maxLines: 3, maxLength: 300, decoration: InputDecoration(hintText: tr.addDetailsOptional, border: OutlineInputBorder())),
        if (p != null) Container(
          margin: const EdgeInsets.only(top: 4, bottom: 12), padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: AppColors.surfaceMuted, borderRadius: BorderRadius.circular(10)),
          child: Text(options.isBuyer
              ? tr.ifTheyAgreeYouGetBack('${_naira(p.refund)}', '${_naira(p.feeKept)}')
              : tr.ifTheyAgreeTheBuyerGets('${_naira(p.refund)}', '${_naira(p.feeKept)}'),
            style: const TextStyle(fontSize: 13, height: 1.4, color: _ink)),
        ),
        SizedBox(height: 48, child: FilledButton(
          onPressed: reason.length < 5 || busy.value ? null : () async {
            busy.value = true;
            try {
              await requestCancel(ref, agreementId, reason);
              if (context.mounted) { Navigator.pop(context); _toast(context, tr.requestSentTheyHave24Hours); }
            } catch (e) { if (context.mounted) _toast(context, failureText(e)); }
            finally { busy.value = false; }
          },
          style: FilledButton.styleFrom(backgroundColor: _red, foregroundColor: Colors.white),
          child: Text(busy.value ? tr.sendingcf765 : tr.sendRequest),
        )),
      ])),
    );
  }
}

/// Shown on checkout screens next to the fee line.
class CheckoutFeeNote extends StatelessWidget {
  const CheckoutFeeNote({super.key, required this.fee});
  final num fee;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(top: 6),
        child: Text(tr.checkoutFeeNote(_naira(fee)), style: const TextStyle(fontSize: 12, height: 1.4, color: _muted)),
      );
}

/// Refund progress on cancelled agreements and receipts.
class RefundStatusTile extends ConsumerWidget {
  const RefundStatusTile({super.key, required this.agreementId});
  final String agreementId;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final loaded = ref.watch(refundStatusProvider(agreementId));
    final r = loaded.value;
    if (r == null && loaded.hasError) return _LoadFailed(text: tr.refundStatusLoadFailed, onRetry: () => ref.invalidate(refundStatusProvider(agreementId)));
    final x = RefundSummary.of(List<Map>.from(r?['refunds'] ?? const []));
    if (x == null) {
      if (r?['refundChecking'] == true) return _Card(tone: _Tone.info, icon: Icons.manage_search, title: tr.refundBeingChecked, body: tr.refundBeingCheckedBody);
      if (r?['refundDue'] != true) return const SizedBox.shrink();
      return _Card(tone: _Tone.info, icon: Icons.hourglass_top, title: tr.refundBeingProcessed, body: tr.refundBeingProcessedBody);
    }
    final st = x.status;
    final steps = [tr.started, tr.sent, tr.arrived];
    final at = st == 'SUCCESSFUL' ? 2 : st == 'FAILED' ? 0 : 1;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: _line)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(tr.refund('${_naira(x.amount)}'), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: _ink))),
          if (st == 'FAILED') Text(tr.delayedCleerIsOnIt, style: TextStyle(fontSize: 12, color: _red)),
        ]),
        const SizedBox(height: 10),
        Row(children: [
          for (final (i, s) in steps.indexed) ...[
            Icon(i <= at ? Icons.check_circle : Icons.radio_button_unchecked, size: 18, color: i <= at ? _green : _line),
            const SizedBox(width: 4),
            Text(s, style: TextStyle(fontSize: 12, color: i <= at ? _ink : _muted)),
            if (i < steps.length - 1) const Expanded(child: Divider(indent: 6, endIndent: 6)),
          ],
        ]),
        const SizedBox(height: 8),
        Text(
          (x.feeRefunded ? tr.includesThePaymentFee : (x.feeKept > 0 ? tr.thePaymentFeeIsnTRefundable('${_naira(x.feeKept)}') : '')) +
              tr.goesBackToTheMethodYou,
          style: const TextStyle(fontSize: 12, height: 1.4, color: _muted)),
      ]),
    );
  }
}

/// A request that failed says so and can be tried again: a missing section would look like "nothing to do".
class _LoadFailed extends StatelessWidget {
  const _LoadFailed({required this.text, required this.onRetry});
  final String text;
  final VoidCallback onRetry;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 12),
        child: Row(children: [
          Expanded(child: Text(text, style: const TextStyle(fontSize: 13, height: 1.4, color: _muted))),
          TextButton(onPressed: onRetry, child: Text(tr.tryAgain)),
        ]),
      );
}

enum _Tone { info, good, warn, bad }

class _Card extends StatelessWidget {
  const _Card({super.key, required this.tone, required this.icon, required this.title, required this.body, this.primary, this.secondary, this.rows = const [], this.link});
  final _Tone tone;
  final IconData icon;
  final String title, body;
  final (String, VoidCallback)? primary, secondary;
  /// A small sum under the text (label, amount); the last row is the total.
  final List<(String, String)> rows;
  /// A third, quieter action under the buttons.
  final (String, VoidCallback)? link;
  @override
  Widget build(BuildContext context) {
    final (bg, fg) = switch (tone) { _Tone.good => (_greenBg, _green), _Tone.warn => (_amberBg, _amber), _Tone.bad => (_redBg, _red), _Tone.info => (AppColors.infoLight, _navy) };
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(14)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [Icon(icon, size: 20, color: fg), const SizedBox(width: 8), Expanded(child: Text(title, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: fg)))]),
        const SizedBox(height: 6),
        Text(body, style: const TextStyle(fontSize: 13, height: 1.45, color: _ink)),
        if (rows.isNotEmpty) ...[
          const SizedBox(height: 10),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(10)),
            child: Column(children: [
              for (final (i, r) in rows.indexed) Padding(
                padding: const EdgeInsets.symmetric(vertical: 4),
                child: Row(children: [
                  Expanded(child: Text(r.$1, style: TextStyle(fontSize: 13, color: _ink, fontWeight: i == rows.length - 1 ? FontWeight.w700 : FontWeight.w400))),
                  Text(r.$2, style: TextStyle(fontSize: i == rows.length - 1 ? 15 : 13, color: _ink, fontWeight: i == rows.length - 1 ? FontWeight.w700 : FontWeight.w500)),
                ]),
              ),
            ]),
          ),
        ],
        if (primary != null || secondary != null) ...[
          const SizedBox(height: 12),
          // One under the other when the card carries a sum (longer labels); side by side otherwise.
          Flex(direction: rows.isNotEmpty ? Axis.vertical : Axis.horizontal, crossAxisAlignment: rows.isNotEmpty ? CrossAxisAlignment.stretch : CrossAxisAlignment.center, mainAxisSize: rows.isNotEmpty ? MainAxisSize.min : MainAxisSize.max, children: [
            if (primary != null) Flexible(flex: rows.isNotEmpty ? 0 : 1, fit: FlexFit.tight, child: SizedBox(height: 44, child: FilledButton(onPressed: primary!.$2,
              style: FilledButton.styleFrom(minimumSize: const Size(0, 44), padding: const EdgeInsets.symmetric(horizontal: 12), backgroundColor: tone == _Tone.bad ? _red : _mint, foregroundColor: tone == _Tone.bad ? Colors.white : AppColors.green1000), child: Text(primary!.$1)))),
            if (primary != null && secondary != null) const SizedBox(width: 8, height: 8),
            if (secondary != null) Flexible(flex: rows.isNotEmpty ? 0 : 1, fit: FlexFit.tight, child: SizedBox(height: 44, child: OutlinedButton(onPressed: secondary!.$2, style: OutlinedButton.styleFrom(minimumSize: const Size(0, 44), padding: const EdgeInsets.symmetric(horizontal: 12), foregroundColor: fg, side: BorderSide(color: fg)), child: Text(secondary!.$1)))),
          ]),
        ],
        if (link != null) Align(alignment: Alignment.centerLeft, child: TextButton(onPressed: link!.$2,
          style: TextButton.styleFrom(foregroundColor: fg, padding: const EdgeInsets.symmetric(horizontal: 4), minimumSize: const Size(0, 40)), child: Text(link!.$1))),
      ]),
    );
  }
}

/// The buyer's "Pay" step on an accepted deal. Also opened by a `?action=pay` link (WhatsApp).
/// Ava's floating button stays hidden while it is open, so it never sits on the bank-transfer footer.
Future<void> openPayIntoEscrow(BuildContext context, Agreement agreement) async {
  // Look-around mode: the sample deal can't be paid; the guest is asked to sign up.
  if (blockedInPreview(context)) return;
  await pushOverAppActions<void>(Navigator.of(context), MaterialPageRoute(fullscreenDialog: true,
    settings: const RouteSettings(name: payOverDealRouteName),
    builder: (_) => Scaffold(appBar: AppBar(title: Text(tr.payIntoEscrow)), body: SafeArea(child: PaymentOrchestratorView(agreement: agreement)))));
}


/// What the buyer is told about delivery before paying: the courier and its price (held for them), the seller
/// delivering it, or a carrier price the seller entered for a parcel going abroad (duty not included). Null when none.
String? deliverySummaryLine(Agreement agreement) {
  final d = agreement.deliveryChoiceSummary;
  if (d == null) return null;
  if (d['kind'] == 'SELF') {
    final riderFee = (d['fee'] as num?)?.toDouble();
    return riderFee != null && riderFee > 0 ? tr.reviewDeliveryOwnRider(_naira(riderFee)) : tr.reviewDeliverySelf;
  }
  final fee = (d['fee'] as num?)?.toDouble() ?? agreement.deliveryFee ?? 0;
  final eta = (d['etaHours'] as num?)?.toDouble();
  final days = eta == null ? null : (eta / 24).ceil();
  final parts = <String>[
    tr.reviewDeliveryLine('${d['courier'] ?? ''}', _naira(fee)) + (days == null ? '' : ' · ${tr.reviewEta(days)}'),
    if (d['enteredBySeller'] == true) tr.reviewEnteredBySeller else tr.reviewPriceHeld,
    if (agreement.shippedAbroad) tr.reviewDutiesNotIncluded,
  ];
  return parts.join('\n');
}
