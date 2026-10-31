import 'package:cleer_admin/l10n/tr.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer_admin/ui/widgets/common.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// v7 · Cancellations: agreed cancellations above ₦50,000 wait here for a second look before the refund goes out,
/// plus recent cancellations with their fee handling and open seller fee recoveries.
final _reasonLabel = {
  'UNPAID': tr.beforePayment, 'PAY_EXPIRED': tr.notPaidIn48h, 'NOT_ACCEPTED': tr.sellerDidnTAccept,
  'BUYER_BEFORE_ACCEPT': tr.buyerCancelledBeforeAccept, 'SELLER_DECLINED': tr.sellerDeclined, 'MUTUAL': tr.agreedBuyerAsked, 'SELLER_CANCEL': tr.agreedSellerAsked,
  'SELLER_NO_DELIVERY': tr.sellerDidnTDeliver, 'DISPUTE_BUYER': tr.disputeBuyer, 'PROHIBITED': tr.prohibitedItem, 'ADMIN': tr.adminRefund,
};
final _feeRule = {
  'BUYER_BEFORE_ACCEPT': tr.feeKept, 'MUTUAL': tr.feeKept, 'SELLER_CANCEL': tr.feeRefundedRecoveredFromSeller, 'NOT_ACCEPTED': tr.feeRefundedCleerAbsorbs, 'SELLER_DECLINED': tr.feeRefundedCleerAbsorbs,
  'SELLER_NO_DELIVERY': tr.feeRefundedRecoveredFromSeller, 'DISPUTE_BUYER': tr.feeRefundedRecoveredFromSeller, 'PROHIBITED': tr.feeRefundedRecoveredFromSeller,
};

class CancellationsPage extends ConsumerWidget {
  const CancellationsPage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => PageScaffold(
        title: tr.cancellations,
        subtitle: tr.agreedCancellationsOver50000Need,
        child: AdminView(view: 'cancellations', builder: (context, d, refresh) {
          final review = List<Map>.from(d['review'] ?? const []);
          final recent = List<Map>.from(d['recent'] ?? const []);
          final fr = Map<String, dynamic>.from(d['feeRecoveries'] ?? const {});
          return ListView(children: [
            Wrap(spacing: 12, runSpacing: 12, children: [
              SizedBox(width: 220, child: Kpi(label: tr.waitingForReview, value: '${review.length}', alert: review.isNotEmpty)),
              SizedBox(width: 220, child: Kpi(label: tr.openFeeRecoveries, value: naira(fr['openAmount'] as num?), hint: '${fr['open'] ?? 0} sellers')),
            ]),
            const SizedBox(height: 16),
            if (review.isEmpty) Section(title: tr.reviewQueue, child: Text(tr.nothingToReview)),
            for (final r in review)
              Padding(padding: const EdgeInsets.only(bottom: 10), child: Section(
                title: '${r['code']} · ${naira(r['amount'] as num?)} · ${r['description'] ?? ''}',
                trailing: Pill(tr.askedBy('${r['requestedBy'] == 'BUYER' ? 'buyer' : 'seller'}'), tone: PillTone.warn),
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('“${r['reason'] ?? ''}”', style: const TextStyle(fontStyle: FontStyle.italic)),
                  const SizedBox(height: 8),
                  Wrap(spacing: 16, runSpacing: 4, children: [
                    Text(tr.buyer72a3c('${r['buyer']?['name'] ?? '—'}')),
                    Text(tr.sellerf6982('${r['seller']?['name'] ?? '—'}')),
                    Text(tr.paid('${naira(r['paid'] as num?)}', '${r['paidWith'] != null ? ' by ${r['paidWith']}' : ''}')),
                    Text(tr.requested('${when(r['requestedAt'] as String?)}')),
                  ]),
                  const SizedBox(height: 8),
                  Wrap(spacing: 6, runSpacing: 6, children: [
                    if ((r['minutesFundedToRequest'] as num?) != null && (r['minutesFundedToRequest'] as num) < 120)
                      Pill(tr.cancelledMinAfterPaying('${r['minutesFundedToRequest']}'), tone: PillTone.bad),
                    if ((r['chatCount'] as num? ?? 0) == 0) Pill(tr.noChatBetweenThem, tone: PillTone.warn),
                    if ((r['amount'] as num? ?? 0) >= 500000) Pill(tr.highValue, tone: PillTone.bad),
                  ]),
                  const SizedBox(height: 4),
                  Text(tr.checkForRoundTrippingFastPay, style: TextStyle(fontSize: 12, color: AppColors.grey600)),
                  const SizedBox(height: 10),
                  Wrap(spacing: 8, children: [
                    FilledButton(onPressed: () async {
                      if (await runAdminAction(context, ref, 'cancel.approve', {'agreementId': r['id']}, sensitive: true, confirmText: tr.approveAndRefund)) refresh();
                    }, child: Text(tr.approveRefund)),
                    OutlinedButton(onPressed: () async {
                      if (await runAdminAction(context, ref, 'cancel.reject', {'agreementId': r['id']}, sensitive: true, confirmText: tr.rejectAgreementContinues)) refresh();
                    }, child: Text(tr.reject)),
                    TextButton(onPressed: () => context.go('/transactions/${r['id']}'), child: Text(tr.openAgreement)),
                  ]),
                ]),
              )),
            const SizedBox(height: 8),
            Section(title: tr.openFeeRecoveriesTakenFromThe, child: Column(children: [
              if ((fr['items'] as List? ?? const []).isEmpty) Align(alignment: Alignment.centerLeft, child: Text(tr.none)),
              for (final x in List<Map>.from(fr['items'] ?? const []))
                ListTile(dense: true, contentPadding: EdgeInsets.zero,
                  title: Text('${naira(x['amount'] as num?)} · ${_reasonLabel[x['reason']] ?? x['reason']}'),
                  subtitle: Text(tr.sellerc8b05('${x['sellerId']}', '${when(x['createdAt'] as String?)}')),
                  trailing: TextButton(onPressed: () async {
                    if (await runAdminAction(context, ref, 'fee.waive', {'id': x['id']}, sensitive: true, confirmText: tr.waiveThisFee)) refresh();
                  }, child: Text(tr.waive))),
            ])),
            const SizedBox(height: 10),
            Section(title: tr.last30Days, child: Column(children: [
              for (final x in recent)
                ListTile(dense: true, contentPadding: EdgeInsets.zero, onTap: () => context.go('/transactions/${x['id']}'),
                  title: Text('${x['code']} · ${naira(x['amount'] as num?)}'),
                  subtitle: Text('${_reasonLabel[x['reason']] ?? x['reason']} · ${_feeRule[x['reason']] ?? tr.noMoneyMoved}'),
                  trailing: Text(when(x['cancelledAt'] as String?))),
            ])),
            const SizedBox(height: 24),
          ]);
        }),
      );
}
