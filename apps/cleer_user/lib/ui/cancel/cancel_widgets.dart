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
const _navy = Color(0xFF030551), _ink = Color(0xFF1C211C), _muted = Color(0xFF6D716D), _line = Color(0xFFE6E8EB);
const _red = Color(0xFF9F1B1D), _redBg = Color(0xFFFBEEF2), _amber = Color(0xFF7A5320), _amberBg = Color(0xFFFDF0E1);
const _green = Color(0xFF005833), _greenBg = Color(0xFFEEFDF3), _mint = Color(0xFF60E491);
final _ngn = NumberFormat.currency(locale: 'en_NG', symbol: '₦', decimalDigits: 0);
String _naira(num v) => _ngn.format(v);
String _when(DateTime? d) => d == null ? '' : DateFormat('EEE d MMM, h:mm a').format(d);
String _left(DateTime? d) {
  if (d == null) return '';
  final m = d.difference(DateTime.now()).inMinutes;
  if (m <= 0) return 'now';
  return m >= 120 ? '${(m / 60).round()}h left' : '${m}m left';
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
    final req = o.request;
    final cards = <Widget>[
      // ---- before payment ----
      if (o.status == 'AWAITING_RECIPIENT' && o.isBuyer && o.paid == 0)
        _Card(tone: _Tone.info, icon: Icons.hourglass_top, title: 'Waiting for the seller to accept',
          body: 'You’ll pay once they accept. Nothing is charged until then.${o.acceptBy != null ? ' Expires ${_when(o.acceptBy)}.' : ''}'),
      if (o.status == 'AWAITING_FUNDING' && o.isBuyer && o.acceptedAt != null)
        _Card(tone: _Tone.good, icon: Icons.check_circle, title: 'Seller accepted · pay to lock it in',
          body: 'Pay within 48 hours (${_left(o.payBy)}). Your money stays in escrow until you confirm delivery.',
          primary: ('Pay ${_naira(agreement.amount ?? 0)}', () => Navigator.of(context).push(MaterialPageRoute(fullscreenDialog: true,
            builder: (_) => Scaffold(appBar: AppBar(title: const Text('Pay into escrow')), body: SafeArea(child: PaymentOrchestratorView(agreement: agreement))))))),
      if (o.status == 'AWAITING_FUNDING' && !o.isBuyer && o.acceptedAt != null)
        _Card(tone: _Tone.info, icon: Icons.hourglass_top, title: 'Waiting for the buyer to pay',
          body: 'They have until ${_when(o.payBy)}. Don’t send anything until the money is in escrow.'),

      // ---- cancel requests ----
      if (req?.status == 'PENDING' && req!.byMe)
        _Card(tone: _Tone.warn, icon: Icons.schedule, title: 'You asked to cancel',
          body: 'Waiting for a reply (${_left(req.respondBy)}). If they don’t answer, Cleer will decide.',
          secondary: ('Withdraw request', () => _run(context, () => withdrawCancel(ref, id), 'Request withdrawn'))),
      if (req?.status == 'PENDING' && !req!.byMe)
        _Card(tone: _Tone.bad, icon: Icons.help_outline, title: 'They want to cancel',
          body: '“${req.reason ?? ''}”\n${_mutualLine(o)} Reply by ${_when(req.respondBy)} or it goes to Cleer to decide.',
          primary: ('Agree to cancel', () => _confirmRespond(context, ref, o, true)),
          secondary: ('Decline', () => _confirmRespond(context, ref, o, false))),
      if (req?.status == 'REVIEW')
        const _Card(tone: _Tone.info, icon: Icons.verified_user_outlined, title: 'Cleer is checking this cancellation',
          body: 'Both of you agreed. Cancellations over ₦50,000 get a quick check, usually within 1 working day.'),
      if (req?.status == 'DECLINED' && req!.byMe)
        _Card(tone: _Tone.warn, icon: Icons.block, title: 'Cancel request declined',
          body: 'The agreement continues. If something is wrong, report a problem and Cleer will decide.'),
      if (req?.status == 'REVIEW_REJECTED')
        const _Card(tone: _Tone.warn, icon: Icons.block, title: 'Cancellation not approved',
          body: 'The agreement continues. Report a problem if something is wrong.'),

      // ---- seller didn't deliver ----
      if (o.canNoDelivery)
        _Card(tone: _Tone.bad, icon: Icons.local_shipping_outlined, title: 'Seller hasn’t delivered',
          body: 'Nothing was sent by the delivery date. Cancel now for a full refund of ${_naira(o.previews['SELLER_NO_DELIVERY']?.refund ?? o.paid)}, including the payment fee.',
          primary: ('Cancel & refund', () => _confirm(context, title: 'Cancel for non-delivery?',
            body: 'You get ${_naira(o.previews['SELLER_NO_DELIVERY']?.refund ?? o.paid)} back to the method you paid with: within 24h for transfer, USSD or OPay; 3–7 working days for cards.',
            cta: 'Cancel & refund', onYes: () => _run(context, () => cancelForNoDelivery(ref, id), 'Cancelled. Your refund has started.')))),
    ];

    final actions = <Widget>[
      if (o.canCancelNow || o.canDecline)
        TextButton.icon(onPressed: () => _confirmCancelNow(context, ref, o), icon: const Icon(Icons.close, size: 18),
          label: Text(o.canDecline ? 'Decline agreement' : 'Cancel agreement'), style: TextButton.styleFrom(foregroundColor: _red)),
      if (o.canRequest)
        TextButton.icon(onPressed: () => RequestCancelSheet.show(context, agreementId: id, options: o), icon: const Icon(Icons.undo, size: 18),
          label: const Text('Ask to cancel'), style: TextButton.styleFrom(foregroundColor: _red)),
      if (o.mustDispute)
        const Padding(padding: EdgeInsets.symmetric(vertical: 8), child: Text('It’s on its way, so cancelling now needs a dispute: tap Problem.', style: TextStyle(fontSize: 12, color: _muted))),
      if (!o.canNoDelivery && o.isBuyer && !o.shipped && o.noDeliveryFrom != null && o.noDeliveryFrom!.isAfter(DateTime.now()))
        Padding(padding: const EdgeInsets.only(top: 4), child: Text('If nothing is sent, you can cancel for a full refund from ${_when(o.noDeliveryFrom)}.', style: const TextStyle(fontSize: 12, color: _muted))),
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
        ? 'If you agree you get the full ${_naira(p.refund)} back, including the payment fee.'
        : 'If you agree the buyer gets ${_naira(p.refund)} back and you receive nothing. They chose to cancel, so their payment fee isn’t refunded.';
  }

  Future<void> _confirmRespond(BuildContext context, WidgetRef ref, CancelOptions o, bool accept) => _confirm(context,
      title: accept ? 'Agree to cancel?' : 'Decline the request?',
      body: accept
          ? '${_mutualLine(o)}${o.request?.needsReview == true ? ' Cleer checks cancellations over ₦50,000 before the refund.' : ''}'
          : 'The agreement continues. They can still report a problem for Cleer to decide.',
      cta: accept ? 'Agree to cancel' : 'Decline',
      onYes: () => _run(context, () => respondCancel(ref, agreement.id!, accept), accept ? 'Done' : 'Request declined'));

  Future<void> _confirmCancelNow(BuildContext context, WidgetRef ref, CancelOptions o) {
    final p = o.previews[o.canDecline ? 'SELLER_DECLINED' : 'BUYER_BEFORE_ACCEPT'];
    final body = o.canDecline
        ? 'The buyer gets ${_naira(p?.refund ?? o.paid)} back, including the payment fee.'
        : o.paid > 0 && p != null
            ? 'You get ${_naira(p.refund)} back. The ${_naira(p.feeKept)} payment fee isn’t refundable.'
            : 'Nothing has been paid, so there’s nothing to refund.';
    return _confirm(context, title: o.canDecline ? 'Decline this agreement?' : 'Cancel this agreement?', body: body,
        cta: o.canDecline ? 'Decline' : 'Yes, cancel',
        onYes: () => _run(context, () => cancelNow(ref, agreement.id!, decline: o.canDecline), o.canDecline ? 'Declined' : 'Cancelled'));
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
    _toast(context, o.mustDispute ? 'It’s on its way, so cancelling needs a dispute: tap Problem.' : 'This agreement can’t be cancelled right now.');
  } catch (e) { if (context.mounted) _toast(context, failureText(e)); }
}

Future<void> _confirm(BuildContext context, {required String title, required String body, required String cta, required Future<void> Function() onYes}) async {
  final ok = await showModalBottomSheet<bool>(context: context, showDragHandle: true, builder: (c) => SafeArea(child: Padding(
        padding: const EdgeInsets.fromLTRB(20, 0, 20, 16),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(title, style: const TextStyle(fontSize: 20, fontWeight: FontWeight.w600, color: _ink)),
          const SizedBox(height: 8),
          Text(body, style: const TextStyle(fontSize: 14, height: 1.45, color: _muted)),
          const SizedBox(height: 20),
          SizedBox(height: 48, child: FilledButton(onPressed: () => Navigator.pop(c, true), style: FilledButton.styleFrom(backgroundColor: _navy), child: Text(cta))),
          TextButton(onPressed: () => Navigator.pop(c, false), child: const Text('Not now')),
        ]),
      )));
  if (ok == true) await onYes();
}

class RequestCancelSheet extends HookConsumerWidget {
  const RequestCancelSheet({super.key, required this.agreementId, required this.options});
  final String agreementId;
  final CancelOptions options;

  static Future<void> show(BuildContext context, {required String agreementId, required CancelOptions options}) =>
      showModalBottomSheet(context: context, isScrollControlled: true, showDragHandle: true, builder: (_) => RequestCancelSheet(agreementId: agreementId, options: options));

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final chips = options.isBuyer
        ? const ['I no longer need it', 'Found it elsewhere', 'Seller is too slow', 'Ordered by mistake']
        : const ['Out of stock', 'Can’t deliver to that area', 'Price changed', 'Buyer asked me to'];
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
        const Text('Ask to cancel', style: TextStyle(fontSize: 20, fontWeight: FontWeight.w600, color: _ink)),
        const SizedBox(height: 6),
        const Text('The other side has 24 hours to agree. If they don’t reply, Cleer decides. Nothing is refunded until then.', style: TextStyle(fontSize: 14, height: 1.45, color: _muted)),
        const SizedBox(height: 14),
        Wrap(spacing: 8, runSpacing: 8, children: [
          for (final c in chips) ChoiceChip(label: Text(c), selected: picked.value == c, onSelected: (s) => picked.value = s ? c : null),
        ]),
        const SizedBox(height: 12),
        TextField(controller: text, maxLines: 3, maxLength: 300, decoration: const InputDecoration(hintText: 'Add details (optional)', border: OutlineInputBorder())),
        if (p != null) Container(
          margin: const EdgeInsets.only(top: 4, bottom: 12), padding: const EdgeInsets.all(12),
          decoration: BoxDecoration(color: const Color(0xFFF6F7F9), borderRadius: BorderRadius.circular(10)),
          child: Text(options.isBuyer
              ? 'If they agree, you get ${_naira(p.refund)} back. You’re choosing to cancel, so the ${_naira(p.feeKept)} payment fee isn’t refundable.'
              : 'If they agree, the buyer gets the full ${_naira(p.refund)} back, including the payment fee. The ${_naira(p.recoverFromSeller)} fee comes out of your next payout.',
            style: const TextStyle(fontSize: 13, height: 1.4, color: _ink)),
        ),
        SizedBox(height: 48, child: FilledButton(
          onPressed: reason.length < 5 || busy.value ? null : () async {
            busy.value = true;
            try {
              await requestCancel(ref, agreementId, reason);
              if (context.mounted) { Navigator.pop(context); _toast(context, 'Request sent. They have 24 hours to reply.'); }
            } catch (e) { if (context.mounted) _toast(context, failureText(e)); }
            finally { busy.value = false; }
          },
          style: FilledButton.styleFrom(backgroundColor: _navy),
          child: Text(busy.value ? 'Sending…' : 'Send request'),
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
        child: Text('${_naira(fee)} payment fee is charged by our payment processor and isn’t refundable if you cancel. '
            'If the seller doesn’t deliver or loses a dispute, you get it back.', style: const TextStyle(fontSize: 12, height: 1.4, color: _muted)),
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
    final steps = ['Started', 'Sent', 'Arrived'];
    final at = st == 'SUCCESSFUL' ? 2 : st == 'FAILED' ? 0 : 1;
    return Container(
      padding: const EdgeInsets.all(14),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: _line)),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          Expanded(child: Text('Refund ${_naira(x['amount'] as num? ?? 0)}', style: const TextStyle(fontSize: 15, fontWeight: FontWeight.w600, color: _ink))),
          if (st == 'FAILED') const Text('Delayed · Cleer is on it', style: TextStyle(fontSize: 12, color: _red)),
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
          (x['feeRefunded'] == true ? 'Includes the payment fee. ' : ((x['feeKept'] as num? ?? 0) > 0 ? 'The ${_naira(x['feeKept'] as num)} payment fee isn’t refundable. ' : '')) +
              'Goes back to the method you paid with: within 24h for transfer, USSD or OPay; 3–7 working days for cards.',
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
    final (bg, fg) = switch (tone) { _Tone.good => (_greenBg, _green), _Tone.warn => (_amberBg, _amber), _Tone.bad => (_redBg, _red), _Tone.info => (const Color(0xFFEFF3FB), _navy) };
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
              style: FilledButton.styleFrom(backgroundColor: tone == _Tone.good ? _mint : _navy, foregroundColor: tone == _Tone.good ? const Color(0xFF04190C) : Colors.white), child: Text(primary!.$1)))),
            if (primary != null && secondary != null) const SizedBox(width: 8),
            if (secondary != null) Expanded(child: SizedBox(height: 44, child: OutlinedButton(onPressed: secondary!.$2, style: OutlinedButton.styleFrom(foregroundColor: fg, side: BorderSide(color: fg)), child: Text(secondary!.$1)))),
          ]),
        ],
      ]),
    );
  }
}
