import 'package:cleer_admin/l10n/tr.dart';
import 'package:cleer_admin/data/admin_api.dart';
import 'package:cleer_admin/ui/widgets/common.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

const _statuses = [
  '',
  'DRAFT',
  'AWAITING_RECIPIENT',
  'AWAITING_FUNDING',
  'FUNDED',
  'IN_PROGRESS',
  'READY_FOR_RELEASE',
  'DISPUTED',
  'PROCESSING_RELEASE',
  'RELEASED',
  'CANCELLED',
  'REJECTED',
];

class TransactionsPage extends HookWidget {
  const TransactionsPage({super.key});
  @override
  Widget build(BuildContext context) {
    final status = useState('');
    final q = useState('');
    final ctl = useTextEditingController();
    void clearFilters() {
      ctl.clear();
      q.value = '';
      status.value = '';
    }

    return PageScaffold(
      title: tr.transactions,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Wrap(
            spacing: 12,
            runSpacing: 12,
            children: [
              SizedBox(
                width: MediaQuery.sizeOf(context).width < 600
                    ? double.infinity
                    : 300,
                child: TextField(
                  controller: ctl,
                  onSubmitted: (v) => q.value = v.trim(),
                  decoration: InputDecoration(
                    isDense: true,
                    prefixIcon: const Icon(Icons.search),
                    hintText: tr.codeOrDescription,
                    border: const OutlineInputBorder(),
                  ),
                ),
              ),
              DropdownButton<String>(
                value: status.value,
                items: [
                  for (final s in _statuses)
                    DropdownMenuItem(
                      value: s,
                      child: Text(s.isEmpty ? tr.allStatuses : s),
                    ),
                ],
                onChanged: (v) => status.value = v ?? '',
              ),
              if (status.value.isNotEmpty || q.value.isNotEmpty)
                TextButton.icon(
                  onPressed: clearFilters,
                  icon: const Icon(Icons.filter_alt_off_outlined),
                  label: Text(tr.showAllTransactions),
                ),
            ],
          ),
          const SizedBox(height: 12),
          Expanded(
            child: AdminView(
              view: 'transactions',
              params: {
                if (status.value.isNotEmpty) 'status': status.value,
                if (q.value.isNotEmpty) 'q': q.value,
              },
              builder: (context, d, _) {
                final rows = List<Map>.from(d);
                if (rows.isEmpty)
                  return Center(child: Text(tr.noTransactionsMatch));
                return Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    Text(tr.transactionsShowingCount(rows.length)),
                    const SizedBox(height: 8),
                    Expanded(
                      child: Card(
                        child: ListView.separated(
                          itemCount: rows.length,
                          separatorBuilder: (_, _) => const Divider(height: 1),
                          itemBuilder: (context, i) {
                            final a = rows[i];
                            final compact =
                                MediaQuery.sizeOf(context).width < 760;
                            final indicators = Wrap(
                              spacing: 8,
                              runSpacing: 6,
                              crossAxisAlignment: WrapCrossAlignment.center,
                              children: [
                                if (a['autoReleaseBlocked'] == true)
                                  Pill(tr.releaseBlocked, tone: PillTone.warn),
                                Pill(
                                  '${a['status']}',
                                  tone: toneFor(a['status']),
                                ),
                                Text(
                                  naira(a['amount']),
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                              ],
                            );
                            return ListTile(
                              onTap: () =>
                                  context.go('/transactions/${a['id']}'),
                              title: Column(
                                crossAxisAlignment: CrossAxisAlignment.start,
                                children: [
                                  Text(
                                    '${a['code']} · ${a['description'] ?? ''}',
                                    maxLines: compact ? 3 : 1,
                                    overflow: TextOverflow.ellipsis,
                                  ),
                                  if (compact) ...[
                                    const SizedBox(height: 8),
                                    indicators,
                                  ],
                                ],
                              ),
                              subtitle: Text(
                                '${a['category']}${a['deliveryMethod'] != null ? ' · ${a['deliveryMethod']}' : ''} · ${when(a['createdAt'])}',
                              ),
                              trailing: compact ? null : indicators,
                            );
                          },
                        ),
                      ),
                    ),
                  ],
                );
              },
            ),
          ),
        ],
      ),
    );
  }
}

class TransactionDetailPage extends HookConsumerWidget {
  const TransactionDetailPage({super.key, required this.id});
  final String id;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final reveal = useState(false);
    final revealReason = useState<String?>(null);
    final s = ref.watch(sessionProvider).value;
    return PageScaffold(
      title: tr.transaction,
      actions: [
        if (s?.can('pii.reveal') == true)
          TextButton.icon(
            onPressed: () async {
              if (reveal.value) {
                reveal.value = false;
                revealReason.value = null;
                return;
              }
              final reason = await requestDataRevealReason(context);
              if (reason != null && context.mounted) {
                revealReason.value = reason;
                reveal.value = true;
              }
            },
            icon: Icon(reveal.value ? Icons.visibility_off : Icons.visibility),
            label: Text(
              reveal.value ? tr.hideDetails : tr.revealDetailsAudited,
            ),
          ),
        IconButton(
          onPressed: () => context.go('/transactions'),
          icon: const Icon(Icons.close),
        ),
      ],
      child: AdminView(
        view: 'transaction',
        params: {
          'id': id,
          'reveal': reveal.value,
          if (revealReason.value != null) 'reason': revealReason.value,
        },
        builder: (context, d, refresh) {
          final a = Map<String, dynamic>.from(d['agreement']);
          Widget party(String label, Map? u) => Expanded(
            child: Section(
              title: label,
              child: u == null
                  ? const Text('—')
                  : Column(
                      crossAxisAlignment: CrossAxisAlignment.start,
                      children: [
                        Text(
                          '${u['name']}',
                          style: const TextStyle(fontWeight: FontWeight.w600),
                        ),
                        Text('${u['phone']}'),
                        const SizedBox(height: 6),
                        Wrap(
                          spacing: 6,
                          children: [
                            Pill('${u['tier']}', tone: PillTone.info),
                            Pill(tr.trust('${u['trust'] ?? '—'}')),
                            Pill('${u['status']}', tone: toneFor(u['status'])),
                          ],
                        ),
                        Text(
                          tr.lifetimeVolume('${naira(u['lifetimeVolume'])}'),
                          style: Theme.of(context).textTheme.bodySmall,
                        ),
                        TextButton(
                          onPressed: () => context.go('/risk/user/${u['id']}'),
                          child: Text(tr.openUser),
                        ),
                      ],
                    ),
            ),
          );
          return ListView(
            children: [
              Section(
                title: '${a['shortCode']} · ${a['description']}',
                trailing: Pill('${a['status']}', tone: toneFor(a['status'])),
                child: Wrap(
                  spacing: 24,
                  runSpacing: 8,
                  children: [
                    Text(tr.amount('${naira(a['amount'])}')),
                    Text(tr.category('${a['category']}')),
                    Text(tr.created('${when(a['createdAt'])}')),
                    if (a['releaseEligibleAt'] != null)
                      Text(
                        tr.releaseEligible('${when(a['releaseEligibleAt'])}'),
                      ),
                    if (a['autoReleaseBlocked'] == true)
                      Pill(
                        tr.autoReleaseBlocked('${a['autoReleaseBlockReason']}'),
                        tone: PillTone.warn,
                      ),
                    if (a['statusReason'] != null) Pill('${a['statusReason']}'),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Row(
                crossAxisAlignment: CrossAxisAlignment.start,
                children: [
                  party(tr.buyer, d['buyer']),
                  const SizedBox(width: 12),
                  party(tr.seller, d['seller']),
                ],
              ),
              const SizedBox(height: 12),
              Section(
                title: tr.actions,
                child: Wrap(
                  spacing: 8,
                  runSpacing: 8,
                  children: [
                    if (a['activeShipmentId'] != null)
                      OutlinedButton(
                        onPressed: () =>
                            context.go('/deliveries/${a['activeShipmentId']}'),
                        child: Text(tr.openDelivery),
                      ),
                    if (a['autoReleaseBlocked'] == true &&
                        s?.can('dispute.decide') == true)
                      OutlinedButton(
                        onPressed: () async {
                          if (await runAdminAction(
                            context,
                            ref,
                            'release.unblock',
                            {'agreementId': id},
                            sensitive: true,
                            confirmText: tr.unblockAutoRelease,
                          ))
                            refresh();
                        },
                        child: Text(tr.unblockRelease),
                      ),
                    if (a['payoutHold'] == true)
                      Pill(
                        tr.payoutOnHold('${a['payoutHoldReason']}'),
                        tone: PillTone.bad,
                      ),
                    if (s?.can('payout.retry') == true &&
                        a['status'] == 'PROCESSING_RELEASE' &&
                        a['payoutHold'] == true) ...[
                      FilledButton(
                        onPressed: () async {
                          if (await runAdminAction(
                            context,
                            ref,
                            'payout.retry',
                            {'agreementId': id},
                            sensitive: true,
                            confirmText: tr.retryThePayout3MoreAttempts,
                          ))
                            refresh();
                        },
                        child: Text(tr.retryPayout),
                      ),
                      OutlinedButton(
                        onPressed: () async {
                          final acct = TextEditingController(),
                              bank = TextEditingController();
                          final ok = await showDialog<bool>(
                            context: context,
                            builder: (dd) => AlertDialog(
                              title: Text(tr.changePayoutAccount),
                              content: SizedBox(
                                width: 380,
                                child: Column(
                                  mainAxisSize: MainAxisSize.min,
                                  children: [
                                    Text(tr.mustBeOneOfTheSeller),
                                    TextField(
                                      controller: acct,
                                      decoration: InputDecoration(
                                        labelText: tr.accountNumber,
                                      ),
                                    ),
                                    TextField(
                                      controller: bank,
                                      decoration: InputDecoration(
                                        labelText: tr.bankCode,
                                      ),
                                    ),
                                  ],
                                ),
                              ),
                              actions: [
                                TextButton(
                                  onPressed: () => Navigator.pop(dd, false),
                                  child: Text(tr.cancel),
                                ),
                                FilledButton(
                                  onPressed: () => Navigator.pop(dd, true),
                                  child: Text(tr.continue2e026),
                                ),
                              ],
                            ),
                          );
                          if (ok == true &&
                              context.mounted &&
                              await runAdminAction(
                                context,
                                ref,
                                'payout.changeDestination',
                                {
                                  'agreementId': id,
                                  'accountNumber': acct.text.trim(),
                                  'bankCode': bank.text.trim(),
                                },
                                sensitive: true,
                                confirmText: tr.updatePayoutAccount,
                              ))
                            refresh();
                        },
                        child: Text(tr.changePayoutAccount),
                      ),
                    ],
                    if (s?.can('refund.issue') == true &&
                        [
                          'AWAITING_RECIPIENT',
                          'FUNDED',
                          'IN_PROGRESS',
                          'READY_FOR_RELEASE',
                          'DISPUTED',
                          'CANCELLED',
                          'REJECTED',
                        ].contains(a['status']))
                      OutlinedButton(
                        onPressed: () async {
                          if (await _refundDialog(context, ref, id, a))
                            refresh();
                        },
                        child: Text(tr.refundBuyer),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Section(
                title: tr.statusHistory,
                child: Column(
                  children: [
                    for (final h
                        in List<Map>.from(d['history'] ?? [])..sort(
                          (x, y) => '${x['createdAt']}'.compareTo(
                            '${y['createdAt']}',
                          ),
                        ))
                      ListTile(
                        dense: true,
                        contentPadding: EdgeInsets.zero,
                        title: Text(
                          '${h['context']}: ${h['oldStatus'] ?? '—'} → ${h['newStatus']}',
                        ),
                        subtitle: Text(
                          tr.bydf245(
                            '${when(h['createdAt'])}',
                            '${h['changedBy']}',
                          ),
                        ),
                      ),
                  ],
                ),
              ),
              const SizedBox(height: 12),
              Section(
                title: tr.chatEvidence,
                child: Column(
                  crossAxisAlignment: CrossAxisAlignment.start,
                  children: [
                    for (final m in List<Map>.from(d['chat'] ?? []))
                      Padding(
                        padding: EdgeInsets.only(bottom: 6),
                        child: Row(
                          crossAxisAlignment: CrossAxisAlignment.start,
                          children: [
                            SizedBox(
                              width: 110,
                              child: Text(
                                when(m['createdAt']),
                                style: Theme.of(context).textTheme.bodySmall,
                              ),
                            ),
                            Expanded(
                              child: Text(
                                '${m['senderId'] == a['senderId']
                                    ? tr.buyer
                                    : m['senderId'] == a['recipientId']
                                    ? tr.seller
                                    : tr.system}: ${m['body'] ?? '[photo]'}',
                              ),
                            ),
                            if (m['flagged'] == true)
                              Pill(
                                '${m['flagReason'] ?? tr.flagged}',
                                tone: PillTone.bad,
                              ),
                          ],
                        ),
                      ),
                    if ((d['chat'] as List?)?.isEmpty ?? true)
                      Text(tr.noMessages),
                  ],
                ),
              ),
              SizedBox(height: 24),
            ],
          );
        },
      ),
    );
  }
}

/// v7: the reason decides who carries the 2% payment fee (FEE_POLICY in amplify/functions/shared/rules.ts).
Future<bool> _refundDialog(
  BuildContext context,
  WidgetRef ref,
  String id,
  Map a,
) async {
  String reason = 'ADMIN';
  bool feeToBuyer = false, recover = false;
  final ok = await showDialog<bool>(
    context: context,
    builder: (d) => StatefulBuilder(
      builder: (d, set) => AlertDialog(
        title: Text(tr.refundBuyer),
        content: SizedBox(
          width: 460,
          child: Column(
            mainAxisSize: MainAxisSize.min,
            crossAxisAlignment: CrossAxisAlignment.start,
            children: [
              for (final (v, l, h) in [
                (
                  'SELLER_NO_DELIVERY',
                  tr.sellerDidnTDeliver,
                  tr.feeRefundedToBuyerTakenFrom,
                ),
                (
                  'PROHIBITED',
                  tr.prohibitedItem,
                  tr.feeRefundedToBuyerTakenFrom,
                ),
                (
                  'ADMIN',
                  tr.otherChooseFeeHandling,
                  tr.useForGoodwillOrCleerErrors,
                ),
              ])
                RadioListTile<String>(
                  contentPadding: EdgeInsets.zero,
                  value: v,
                  groupValue: reason,
                  onChanged: (x) => set(() => reason = x!),
                  title: Text(l),
                  subtitle: Text(h),
                ),
              if (reason == 'ADMIN') ...[
                SwitchListTile(
                  contentPadding: EdgeInsets.zero,
                  value: feeToBuyer,
                  onChanged: (x) => set(() => feeToBuyer = x),
                  title: Text(tr.refundThe2FeeToThe),
                ),
                if (feeToBuyer)
                  SwitchListTile(
                    contentPadding: EdgeInsets.zero,
                    value: recover,
                    onChanged: (x) => set(() => recover = x),
                    title: Text(tr.recoverTheFeeFromTheSeller),
                  ),
              ],
            ],
          ),
        ),
        actions: [
          TextButton(
            onPressed: () => Navigator.pop(d, false),
            child: Text(tr.cancel),
          ),
          FilledButton(
            onPressed: () => Navigator.pop(d, true),
            child: Text(tr.continue2e026),
          ),
        ],
      ),
    ),
  );
  if (ok != true || !context.mounted) return false;
  return runAdminAction(
    context,
    ref,
    'refund.issue',
    {
      'agreementId': id,
      'reason': reason,
      if (reason == 'ADMIN') 'feeToBuyer': feeToBuyer,
      if (reason == 'ADMIN') 'recoverFromSeller': recover,
    },
    sensitive: true,
    confirmText: tr.refund('${naira(a['amount'] as num?)}'),
  );
}
