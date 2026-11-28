import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart' show failureText;
import 'package:cleer/domain/providers/v7/cancel_providers.dart';
import 'package:cleer/ui/payment_orchestrator/widgets/payment_orchestrator_view.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';

/// v7 · everything cancel/refund on Agreement details, driven by the server's cancelOptions.
/// Literal colours (same palette as DeliveredItemCard) so it works without extra theme tokens.
const _navy = AppColors.secondary, _ink = AppColors.grey1000, _muted = AppColors.grey600, _line = AppColors.border;
const _red = AppColors.error, _redBg = AppColors.errorLight, _amber = AppColors.amberText, _amberBg = AppColors.amberTint;
const _green = AppColors.success, _greenBg = AppColors.successLight, _mint = AppColors.primary;
final _ngn = NumberFormat.currency(locale: 'en_NG', symbol: '₦', decimalDigits: 0);
String _naira(num v) => _ngn.format(v);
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
  const AgreementCancelSection({super.key, required this.agreement});
  final Agreement agreement;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final id = agreement.id!;
    final o = ref.watch(cancelOptionsProvider(id)).value;
    if (o == null) return const SizedBox.shrink();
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
      // ---- before payment ----
      if (o.status == 'AWAITING_RECIPIENT' && o.isBuyer && o.paid == 0)
        _Card(tone: _Tone.info, icon: Icons.hourglass_top, title: tr.waitingForTheSellerToAccept,
          body: tr.youLlPayOnceTheyAccept('${o.acceptBy != null ? tr.expires('${_when(o.acceptBy)}') : ''}')),
      if (o.status == 'AWAITING_FUNDING' && o.isBuyer && o.acceptedAt != null)
        _Card(tone: _Tone.good, icon: Icons.check_circle, title: tr.sellerAcceptedPayToLockIt,
          body: tr.payWithin48HoursYourMoney('${_left(o.payBy)}'),
          primary: (tr.pay('${_naira(agreement.amount)}'), () => Navigator.of(context).push(MaterialPageRoute(fullscreenDialog: true,
            builder: (_) => Scaffold(appBar: AppBar(title: Text(tr.payIntoEscrow)), body: SafeArea(child: PaymentOrchestratorView(agreement: agreement))))))),
      if (o.status == 'AWAITING_FUNDING' && !o.isBuyer && o.acceptedAt != null)
        _Card(tone: _Tone.info, icon: Icons.hourglass_top, title: tr.waitingForTheBuyerToPay,
          body: tr.theyHaveUntilDonTSend('${_when(o.payBy)}')),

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
          label: Text(o.canDecline ? tr.declineAgreement6da26 : tr.cancelAgreement), style: TextButton.styleFrom(foregroundColor: _red)),
      if (o.canRequest)
        TextButton.icon(onPressed: () => RequestCancelSheet.show(context, agreementId: id, options: o), icon: const Icon(Icons.undo, size: 18),
          label: Text(tr.askToCancel), style: TextButton.styleFrom(foregroundColor: _red)),
      if (o.mustDispute)
        Padding(padding: EdgeInsets.symmetric(vertical: 8), child: Text(tr.itSOnItsWaySo913c8, style: TextStyle(fontSize: 12, color: _muted))),
      if (!o.canNoDelivery && o.isBuyer && !o.shipped && o.noDeliveryFrom != null && o.noDeliveryFrom!.isAfter(DateTime.now()))
        Padding(padding: const EdgeInsets.only(top: 4), child: Text(tr.ifNothingIsSentYouCan('${_when(o.noDeliveryFrom)}'), style: const TextStyle(fontSize: 12, color: _muted))),
    ];
    if (cards.isEmpty && actions.isEmpty) return const SizedBox.shrink();
    return Padding(padding: const EdgeInsets.only(bottom: 12), child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, spacing: 10, children: [
      ...cards,
      if (actions.isNotEmpty) Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: actions),
    ]));
  }

  // Responding: a buyer is answering the SELLER's request (full refund); a seller is answering the BUYER's (fee kept).
  String _mutualLine(CancelOptions o) {
    final p = o.previews[o.isBuyer ? 'SELLER_CANCEL' : 'MUTUAL'];
    if (p == null) return '';
    return o.isBuyer
        ? tr.ifYouAgreeYouGetThe('${_naira(p.refund)}')
        : tr.ifYouAgreeTheBuyerGets('${_naira(p.refund)}');
  }

  Future<void> _confirmRespond(BuildContext context, WidgetRef ref, CancelOptions o, bool accept) => _confirm(context,
      title: accept ? tr.agreeToCancelbe389 : tr.declineTheRequest,
      body: accept
          ? '${_mutualLine(o)}${o.request?.needsReview == true ? tr.cleerChecksCancellationsOver50000 : ''}'
          : tr.theAgreementContinuesTheyCanStill,
      cta: accept ? tr.agreeToCancel : tr.decline,
      onYes: () => _run(context, () => respondCancel(ref, agreement.id!, accept), accept ? tr.done : tr.requestDeclined));

  Future<void> _confirmCancelNow(BuildContext context, WidgetRef ref, CancelOptions o) {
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

/// Top-bar "Cancel agreement" entry point: asks the server what's allowed, then shows the right sheet.
Future<void> startCancelFlow(BuildContext context, WidgetRef ref, Agreement agreement) async {
  try {
    final o = await ref.read(cancelOptionsProvider(agreement.id!).future);
    if (!context.mounted) return;
    final section = AgreementCancelSection(agreement: agreement);
    if (o.canCancelNow || o.canDecline) return section._confirmCancelNow(context, ref, o);
    if (o.canRequest) return RequestCancelSheet.show(context, agreementId: agreement.id!, options: o);
    _toast(context, o.mustDispute ? tr.itSOnItsWaySo : tr.thisAgreementCanTBeCancelled);
  } catch (e) { if (context.mounted) _toast(context, failureText(e)); }
}

Future<void> _confirm(BuildContext context, {required String title, required String body, required String cta, required Future<void> Function() onYes}) async {
  final ok = await showModalBottomSheet<bool>(context: context, showDragHandle: true, builder: (c) => SafeArea(child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600, color: _ink)),
          const SizedBox(height: 8),
          Text(body, style: const TextStyle(fontSize: 14, height: 1.45, color: _muted)),
          SizedBox(height: 20),
          SizedBox(height: 48, child: FilledButton(onPressed: () => Navigator.pop(c, true), style: FilledButton.styleFrom(backgroundColor: _navy), child: Text(cta))),
          TextButton(onPressed: () => Navigator.pop(c, false), child: Text(tr.notNow)),
        ]),
      )));
  if (ok == true) await onYes();
}

class RequestCancelSheet extends HookConsumerWidget {
  RequestCancelSheet({super.key, required this.agreementId, required this.options});
  final String agreementId;
  final CancelOptions options;

  static Future<void> show(BuildContext context, {required String agreementId, required CancelOptions options}) =>
      showModalBottomSheet(context: context, isScrollControlled: true, showDragHandle: true, builder: (_) => RequestCancelSheet(agreementId: agreementId, options: options));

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
              : tr.ifTheyAgreeTheBuyerGets('${_naira(p.refund)}', '${_naira(p.recoverFromSeller)}'),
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
          style: FilledButton.styleFrom(backgroundColor: _navy),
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
        child: Text(tr.paymentFeeIsChargedByOur('${_naira(fee)}') +
            tr.ifTheSellerDoesnTDeliver, style: const TextStyle(fontSize: 12, height: 1.4, color: _muted)),
      );
}

/// Refund progress on cancelled agreements and receipts.
class RefundStatusTile extends ConsumerWidget {
  const RefundStatusTile({super.key, required this.agreementId});
  final String agreementId;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final r = ref.watch(refundStatusProvider(agreementId)).value;
    final refunds = List<Map>.from(r?['refunds'] ?? const []);
    if (refunds.isEmpty) return const SizedBox.shrink();
    final x = refunds.last;
    final st = x['status'] as String?;
    final steps = [tr.started, tr.sent, tr.arrived];
    final at = st == 'SUCCESSFUL' ? 2 : st == 'FAILED' ? 0 : 1;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: _line)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text(tr.refund('${_naira(x['amount'] as num? ?? 0)}'), style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: _ink))),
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
          (x['feeRefunded'] == true ? tr.includesThePaymentFee : ((x['feeKept'] as num? ?? 0) > 0 ? tr.thePaymentFeeIsnTRefundable('${_naira(x['feeKept'] as num)}') : '')) +
              tr.goesBackToTheMethodYou,
          style: const TextStyle(fontSize: 12, height: 1.4, color: _muted)),
      ]),
    );
  }
}

enum _Tone { info, good, warn, bad }

class _Card extends StatelessWidget {
  const _Card({required this.tone, required this.icon, required this.title, required this.body, this.primary, this.secondary});
  final _Tone tone;
  final IconData icon;
  final String title, body;
  final (String, VoidCallback)? primary, secondary;
  @override
  Widget build(BuildContext context) {
    final (bg, fg) = switch (tone) { _Tone.good => (_greenBg, _green), _Tone.warn => (_amberBg, _amber), _Tone.bad => (_redBg, _red), _Tone.info => (AppColors.cFFEFF3FB, _navy) };
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(14)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Row(children: [Icon(icon, size: 20, color: fg), const SizedBox(width: 8), Expanded(child: Text(title, style: TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: fg)))]),
        const SizedBox(height: 6),
        Text(body, style: const TextStyle(fontSize: 13, height: 1.45, color: _ink)),
        if (primary != null || secondary != null) ...[
          const SizedBox(height: 12),
          Row(children: [
            if (primary != null) Expanded(child: SizedBox(height: 44, child: FilledButton(onPressed: primary!.$2,
              style: FilledButton.styleFrom(minimumSize: const Size(0, 44), padding: const EdgeInsets.symmetric(horizontal: 12), backgroundColor: tone == _Tone.good ? _mint : _navy, foregroundColor: tone == _Tone.good ? AppColors.green1000 : Colors.white), child: Text(primary!.$1)))),
            if (primary != null && secondary != null) const SizedBox(width: 8),
            if (secondary != null) Expanded(child: SizedBox(height: 44, child: OutlinedButton(onPressed: secondary!.$2, style: OutlinedButton.styleFrom(minimumSize: const Size(0, 44), padding: const EdgeInsets.symmetric(horizontal: 12), foregroundColor: fg, side: BorderSide(color: fg)), child: Text(secondary!.$1)))),
          ]),
        ],
      ]),
    );
  }
}
