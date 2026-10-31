import 'package:cleer_admin/ui/widgets/common.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// v7 · Cancellations: agreed cancellations above ₦50,000 wait here for a second look before the refund goes out,
/// plus recent cancellations with their fee handling and open seller fee recoveries.
const _reasonLabel = {
  'UNPAID': 'Before payment', 'PAY_EXPIRED': 'Not paid in 48h', 'NOT_ACCEPTED': 'Seller didn’t accept',
  'BUYER_BEFORE_ACCEPT': 'Buyer cancelled before accept', 'SELLER_DECLINED': 'Seller declined', 'MUTUAL': 'Agreed · buyer asked', 'SELLER_CANCEL': 'Agreed · seller asked',
  'SELLER_NO_DELIVERY': 'Seller didn’t deliver', 'DISPUTE_BUYER': 'Dispute → buyer', 'PROHIBITED': 'Prohibited item', 'ADMIN': 'Admin refund',
};
const _feeRule = {
  'BUYER_BEFORE_ACCEPT': 'Fee kept', 'MUTUAL': 'Fee kept', 'SELLER_CANCEL': 'Fee refunded · recovered from seller', 'NOT_ACCEPTED': 'Fee refunded (Cleer absorbs)', 'SELLER_DECLINED': 'Fee refunded (Cleer absorbs)',
  'SELLER_NO_DELIVERY': 'Fee refunded · recovered from seller', 'DISPUTE_BUYER': 'Fee refunded · recovered from seller', 'PROHIBITED': 'Fee refunded · recovered from seller',
};

class CancellationsPage extends ConsumerWidget {
  const CancellationsPage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => PageScaffold(
        title: 'Cancellations',
        subtitle: 'Agreed cancellations over ₦50,000 need approval before the refund goes out.',
        child: ViewBuilder(view: 'cancellations', builder: (context, d, refresh) {
          final review = List<Map>.from(d['review'] ?? const []);
          final recent = List<Map>.from(d['recent'] ?? const []);
          final fr = Map<String, dynamic>.from(d['feeRecoveries'] ?? const {});
          return ListView(children: [
            Wrap(spacing: 12, runSpacing: 12, children: [
              SizedBox(width: 220, child: Kpi(label: 'Waiting for review', value: '${review.length}', alert: review.isNotEmpty)),
              SizedBox(width: 220, child: Kpi(label: 'Open fee recoveries', value: naira(fr['openAmount'] as num?), hint: '${fr['open'] ?? 0} sellers')),
            ]),
            const SizedBox(height: 16),
            if (review.isEmpty) const Section(title: 'Review queue', child: Text('Nothing to review.')),
            for (final r in review)
              Padding(padding: const EdgeInsets.only(bottom: 10), child: Section(
                title: '${r['code']} · ${naira(r['amount'] as num?)} · ${r['description'] ?? ''}',
                trailing: Pill('Asked by ${r['requestedBy'] == 'BUYER' ? 'buyer' : 'seller'}', tone: PillTone.warn),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('“${r['reason'] ?? ''}”', style: const TextStyle(fontStyle: FontStyle.italic)),
                  const SizedBox(height: 8),
                  Wrap(spacing: 16, runSpacing: 4, children: [
                    Text('Buyer ${r['buyer']?['name'] ?? '—'}'),
                    Text('Seller ${r['seller']?['name'] ?? '—'}'),
                    Text('Paid ${naira(r['paid'] as num?)}${r['paidWith'] != null ? ' by ${r['paidWith']}' : ''}'),
                    Text('Requested ${when(r['requestedAt'] as String?)}'),
                  ]),
                  const SizedBox(height: 8),
                  Wrap(spacing: 6, runSpacing: 6, children: [
                    if ((r['minutesFundedToRequest'] as num?) != null && (r['minutesFundedToRequest'] as num) < 120)
                      Pill('Cancelled ${r['minutesFundedToRequest']} min after paying', tone: PillTone.bad),
                    if ((r['chatCount'] as num? ?? 0) == 0) const Pill('No chat between them', tone: PillTone.warn),
                    if ((r['amount'] as num? ?? 0) >= 500000) const Pill('High value', tone: PillTone.bad),
                  ]),
                  const SizedBox(height: 4),
                  const Text('Check for round-tripping: fast pay-then-cancel, no chat, new accounts, same device. Agreed cancellations keep the 2% fee.', style: TextStyle(fontSize: 12, color: Color(0xFF6D716D))),
                  const SizedBox(height: 10),
                  Wrap(spacing: 8, children: [
                    FilledButton(onPressed: () async {
                      if (await runAdminAction(context, ref, 'cancel.approve', {'agreementId': r['id']}, sensitive: true, confirmText: 'Approve and refund')) refresh();
                    }, child: const Text('Approve & refund')),
                    OutlinedButton(onPressed: () async {
                      if (await runAdminAction(context, ref, 'cancel.reject', {'agreementId': r['id']}, sensitive: true, confirmText: 'Reject; agreement continues')) refresh();
                    }, child: const Text('Reject')),
                    TextButton(onPressed: () => context.go('/transactions/${r['id']}'), child: const Text('Open agreement')),
                  ]),
                ]),
              )),
            const SizedBox(height: 8),
            Section(title: 'Open fee recoveries (taken from the seller’s next payout)', child: Column(children: [
              if ((fr['items'] as List? ?? const []).isEmpty) const Align(alignment: Alignment.centerLeft, child: Text('None.')),
              for (final x in List<Map>.from(fr['items'] ?? const []))
                ListTile(dense: true, contentPadding: EdgeInsets.zero,
                  title: Text('${naira(x['amount'] as num?)} · ${_reasonLabel[x['reason']] ?? x['reason']}'),
                  subtitle: Text('Seller ${x['sellerId']} · ${when(x['createdAt'] as String?)}'),
                  trailing: TextButton(onPressed: () async {
                    if (await runAdminAction(context, ref, 'fee.waive', {'id': x['id']}, sensitive: true, confirmText: 'Waive this fee')) refresh();
                  }, child: const Text('Waive'))),
            ])),
            const SizedBox(height: 10),
            Section(title: 'Last 30 days', child: Column(children: [
              for (final x in recent)
                ListTile(dense: true, contentPadding: EdgeInsets.zero, onTap: () => context.go('/transactions/${x['id']}'),
                  title: Text('${x['code']} · ${naira(x['amount'] as num?)}'),
                  subtitle: Text('${_reasonLabel[x['reason']] ?? x['reason']} · ${_feeRule[x['reason']] ?? 'No money moved'}'),
                  trailing: Text(when(x['cancelledAt'] as String?))),
            ])),
            const SizedBox(height: 24),
          ]);
        }),
      );
}
