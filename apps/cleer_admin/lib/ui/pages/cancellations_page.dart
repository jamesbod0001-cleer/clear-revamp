import 'package:cleer_admin/l10n/tr.dart';
import 'package:cleer_admin/ui/widgets/common.dart';
import 'package:cleer_admin/ui/widgets/kit.dart';
import 'package:cleer_admin/ui/widgets/labels.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// v7 · Cancellations: agreed cancellations above ₦50,000 wait here for a second look before the refund goes out,
/// plus recent cancellations with their fee handling and open seller fee recoveries.
const _reasonLabel = {
  'UNPAID': 'Cancelled before anyone paid', 'PAY_EXPIRED': 'Buyer did not pay within 48 hours', 'NOT_ACCEPTED': 'Seller did not accept in time',
  'BUYER_BEFORE_ACCEPT': 'Buyer cancelled before the seller accepted', 'SELLER_DECLINED': 'Seller declined the deal', 'MUTUAL': 'Both agreed (buyer asked)', 'SELLER_CANCEL': 'Both agreed (seller asked)',
  'SELLER_NO_DELIVERY': 'Seller did not deliver', 'DISPUTE_BUYER': 'Dispute decided for the buyer', 'PROHIBITED': 'Item is not allowed on Cleer', 'PARCEL_LOST': 'Parcel lost by the courier', 'CUSTOMER_NO_SHOW': 'Deposit order not collected', 'ADMIN': 'Refunded by staff',
};
const _kept = 'Cleer kept the fee', _fromSeller = 'Buyer got the fee back; the seller owes it', _absorbed = 'Buyer got the fee back; Cleer covered it';
const _feeRule = {
  'BUYER_BEFORE_ACCEPT': _kept, 'MUTUAL': _kept, 'SELLER_CANCEL': _fromSeller, 'NOT_ACCEPTED': _absorbed, 'SELLER_DECLINED': _absorbed,
  'SELLER_NO_DELIVERY': _fromSeller, 'DISPUTE_BUYER': _fromSeller, 'PROHIBITED': _fromSeller,
};

String _reason(Object? code) => _reasonLabel[code] ?? codeWords(code);
const _gap = SizedBox(height: 12);

class CancellationsPage extends ConsumerWidget {
  const CancellationsPage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => PageScaffold(
        title: tr.cancellations,
        subtitle: 'When a buyer and seller agree to cancel a deal over ₦50,000, someone here must check it before the refund goes out.',
        child: AdminView(view: 'cancellations', builder: (context, d, refresh) {
          final review = List<Map>.from(d['review'] ?? const []);
          final recent = List<Map>.from(d['recent'] ?? const []);
          final fr = Map<String, dynamic>.from(d['feeRecoveries'] ?? const {});
          final recoveries = List<Map>.from(fr['items'] ?? const []);
          final owing = (fr['open'] as num?) ?? 0;
          final cc = Map<String, dynamic>.from(d['cleerCovered'] ?? const {});
          final covered = List<Map>.from(cc['items'] ?? const []);
          // Fee recoveries only carry the deal's id; show its short code when another list on this page has it.
          final dealCode = {for (final x in [...review, ...recent]) '${x['id']}': '${x['code'] ?? ''}'};
          return ListView(padding: const EdgeInsets.only(bottom: 24), children: [
            KitRow(perRow: 3, children: [
              KitStat(icon: Icons.rate_review_outlined, label: tr.waitingForReview, value: '${review.length}',
                  hint: review.isEmpty ? 'Nothing to check' : 'Check these first', tone: review.isEmpty ? PillTone.good : PillTone.warn),
              KitStat(icon: Icons.account_balance_wallet_outlined, label: 'Old seller debts', value: naira(fr['openAmount'] as num?),
                  hint: owing == 0 ? 'None left' : owing == 1 ? '1 to write off' : '$owing to write off', tone: owing == 0 ? PillTone.good : PillTone.warn),
              KitStat(icon: Icons.event_busy_outlined, label: 'Cancelled in the last 30 days', value: '${recent.length}', hint: 'Deals where money was involved'),
            ]),
            _gap,
            if (review.isEmpty)
              const KitTile(
                icon: Icons.rate_review_outlined,
                title: 'Waiting for your review',
                help: 'Cancellations that need a second look before the buyer is refunded appear here.',
                child: KitEmpty('No cancellations are waiting for review.'),
              ),
            for (final r in review) ...[_Review(r: r, refresh: refresh), _gap],
            if (review.isEmpty) _gap,
            KitTile(
              icon: Icons.account_balance_wallet_outlined,
              title: 'Old seller debts',
              help: 'Left over from the old rule that billed a seller’s next payout after a cancellation. Nothing is taken from payouts any more, so write each one off. A second admin must approve.',
              child: KitTable(
                columns: const ['Amount', 'Where it came from', 'Deal', 'Since', '', ''],
                flex: const [2, 4, 2, 3, 2, 2],
                empty: 'No old debts are left.',
                rows: [
                  for (final x in recoveries)
                    KitTableRow([
                      KitTable.cell(naira(x['amount'] as num?), strong: true, lines: 1),
                      KitTable.cell(_reason(x['reason'])),
                      KitTable.cell((dealCode['${x['agreementId']}'] ?? '').isEmpty ? '—' : dealCode['${x['agreementId']}']!, lines: 1),
                      KitTable.cell(when(x['createdAt'] as String?), muted: true, lines: 1),
                      TextButton(onPressed: () => context.go('/risk/user/${x['sellerId']}'), child: Text(tr.openSeller)),
                      TextButton(
                        key: ValueKey('writeoff-${x['id']}'),
                        onPressed: () async { if (await runAdminAction(context, ref, 'debt.writeOff', {'id': x['id']}, sensitive: true, confirmText: 'Write off ${naira(x['amount'] as num?)}')) refresh(); },
                        child: Text(tr.writeOff),
                      ),
                    ]),
                ],
              ),
            ),
            _gap,
            KitTile(
              key: const ValueKey('cleer-covered-delivery'),
              icon: Icons.local_shipping_outlined,
              title: 'Delivery Cleer paid for: ${naira(cc['amount'] as num?)} on ${cc['count'] ?? 0} parcels',
              help: 'Parcels the buyer refused for the seller’s fault (wrong, damaged, not as described, late) where the case went the buyer’s way. The buyer got the delivery back and Cleer paid the rider. A seller with 3 of these is sent to Risk.',
              child: KitTable(
                columns: const ['Paid', 'Why refused', 'Seller’s count', 'Deal', 'When', ''],
                flex: const [2, 3, 2, 2, 3, 2],
                empty: 'Cleer has not paid for any refused delivery in the last 30 days.',
                rows: [
                  for (final x in covered)
                    KitTableRow([
                      KitTable.cell(naira(x['amount'] as num?), strong: true, lines: 1),
                      KitTable.cell(codeWords(x['reason'])),
                      KitTable.cell('${x['sellerCount'] ?? 1}', lines: 1),
                      KitTable.cell((dealCode['${x['agreementId']}'] ?? '').isEmpty ? '—' : dealCode['${x['agreementId']}']!, lines: 1),
                      KitTable.cell(when(x['createdAt'] as String?), muted: true, lines: 1),
                      TextButton(onPressed: () => context.go('/risk/user/${x['sellerId']}'), child: Text(tr.openSeller)),
                    ], onTap: () => context.go('/transactions/${x['agreementId']}')),
                ],
              ),
            ),
            _gap,
            KitTile(
              icon: Icons.event_busy_outlined,
              title: 'Cancelled in the last 30 days',
              help: 'Each cancelled deal, why it was cancelled and what happened to the Cleer fee. Tap one to open the deal.',
              child: KitTable(
                columns: const ['Deal', 'Amount', 'Why it was cancelled', 'What happened to the fee', 'Cancelled'],
                flex: const [2, 2, 4, 4, 3],
                empty: 'No deals were cancelled in the last 30 days.',
                rows: [
                  for (final x in recent)
                    KitTableRow([
                      KitTable.cell('${x['code'] ?? '—'}', strong: true, lines: 1),
                      KitTable.cell(naira(x['amount'] as num?), lines: 1),
                      KitTable.cell(_reason(x['reason'])),
                      KitTable.cell(_feeRule[x['reason']] ?? 'No money moved', muted: true),
                      KitTable.cell(when(x['cancelledAt'] as String?), muted: true, lines: 1),
                    ], onTap: () => context.go('/transactions/${x['id']}')),
                ],
              ),
            ),
          ]);
        }),
      );
}

/// One cancellation waiting for a decision: who asked and why, what to check, then approve or reject.
class _Review extends ConsumerWidget {
  const _Review({required this.r, required this.refresh});
  final Map r;
  final VoidCallback refresh;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final byBuyer = r['requestedBy'] == 'BUYER';
    final minutes = r['minutesFundedToRequest'] as num?;
    final amount = r['amount'] as num? ?? 0;
    final warnings = <(PillTone, String)>[
      if (minutes != null && minutes < 120) (PillTone.bad, 'They asked to cancel only $minutes minutes after paying.'),
      if ((r['chatCount'] as num? ?? 0) == 0) (PillTone.warn, 'The buyer and seller never sent each other a message.'),
      if (amount >= 500000) (PillTone.bad, 'This is a large amount (₦500,000 or more).'),
    ];
    final phone = MediaQuery.sizeOf(context).width < 600;
    final asked = Pill(byBuyer ? 'Waiting for review · buyer asked' : 'Waiting for review · seller asked', tone: PillTone.warn);
    return KitTile(
      icon: Icons.rate_review_outlined, tone: PillTone.warn,
      title: '${r['code'] ?? 'Deal'} · ${r['description'] ?? 'No description'}',
      help: 'Both sides agreed to cancel. Check it, then approve the refund or reject it.',
      trailing: phone ? null : asked,
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (phone) Padding(padding: const EdgeInsets.only(bottom: 8), child: asked),
        KitRow(children: [
          KitFacts(labelWidth: 130, [
            ('Deal amount', KitFacts.text(naira(r['amount'] as num?))),
            ('Buyer paid', KitFacts.text('${naira(r['paid'] as num?)}${r['paidWith'] != null ? ' by ${codeWords(r['paidWith']).toLowerCase()}' : ''}')),
            ('Buyer', KitFacts.text('${r['buyer']?['name'] ?? '—'}')),
            ('Seller', KitFacts.text('${r['seller']?['name'] ?? '—'}')),
            ('Who asked', KitFacts.text(byBuyer ? 'The buyer' : 'The seller')),
            ('Asked on', KitFacts.text(when(r['requestedAt'] as String?))),
            ('Their reason', KitFacts.text('${r['reason'] ?? ''}'.trim().isEmpty ? 'No reason given' : '“${r['reason']}”')),
          ]),
          Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            const KitSub('Check before you approve', first: true),
            if (warnings.isEmpty) const KitBanner('No warning signs on this one.', tone: PillTone.good),
            for (final (i, (tone, text)) in warnings.indexed) Padding(padding: EdgeInsets.only(top: i == 0 ? 0 : 8), child: KitBanner(text, tone: tone)),
            const SizedBox(height: 8),
            Text(tr.somePeoplePayAndCancelQuickly,
                style: TextStyle(fontSize: 12.5, color: kitMuted, height: 1.35)),
          ]),
        ]),
        const KitSub('What you can do'),
        KitAction(
          primary: true,
          title: 'Approve the cancellation',
          text: 'The deal is cancelled and the buyer gets the money back. You will be asked for a reason.',
          button: tr.approveRefund,
          onPressed: () async {
            if (await runAdminAction(context, ref, 'cancel.approve', {'agreementId': r['id']}, sensitive: true, confirmText: tr.approveAndRefund)) refresh();
          },
        ),
        KitAction(
          danger: true,
          title: 'Reject the cancellation',
          text: 'No refund goes out and the deal carries on as before. You will be asked for a reason.',
          button: tr.reject,
          onPressed: () async {
            if (await runAdminAction(context, ref, 'cancel.reject', {'agreementId': r['id']}, sensitive: true, confirmText: tr.rejectAgreementContinues)) refresh();
          },
        ),
        KitAction(
          title: 'Look at the whole deal first',
          text: 'See the two people, the chat and everything that happened.',
          button: 'Open the deal',
          onPressed: () => context.go('/transactions/${r['id']}'),
        ),
      ]),
    );
  }
}
