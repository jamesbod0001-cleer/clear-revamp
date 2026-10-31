import 'package:cleer_admin/data/admin_api.dart';
import 'package:cleer_admin/ui/widgets/common.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

const _statuses = ['', 'AWAITING_FUNDING', 'FUNDED', 'IN_PROGRESS', 'READY_FOR_RELEASE', 'DISPUTED', 'PROCESSING_RELEASE', 'RELEASED', 'CANCELLED', 'REJECTED'];

class TransactionsPage extends HookWidget {
  const TransactionsPage({super.key});
  @override
  Widget build(BuildContext context) {
    final status = useState('');
    final q = useState('');
    final ctl = useTextEditingController();
    return PageScaffold(
      title: 'Transactions',
      actions: [
        SizedBox(width: 260, child: TextField(controller: ctl, onSubmitted: (v) => q.value = v.trim(), decoration: const InputDecoration(isDense: true, prefixIcon: Icon(Icons.search), hintText: 'Code or description', border: OutlineInputBorder()))),
        const SizedBox(width: 8),
        DropdownButton<String>(value: status.value, items: [for (final s in _statuses) DropdownMenuItem(value: s, child: Text(s.isEmpty ? 'All statuses' : s))], onChanged: (v) => status.value = v ?? ''),
      ],
      child: ViewBuilder(view: 'transactions', params: {if (status.value.isNotEmpty) 'status': status.value, if (q.value.isNotEmpty) 'q': q.value}, builder: (context, d, _) {
        final rows = List<Map>.from(d);
        if (rows.isEmpty) return const Center(child: Text('No transactions match.'));
        return Card(child: ListView.separated(itemCount: rows.length, separatorBuilder: (_, __) => const Divider(height: 1), itemBuilder: (_, i) {
          final a = rows[i];
          return ListTile(
            onTap: () => context.go('/transactions/${a['id']}'),
            title: Text('${a['code']} · ${a['description']}', overflow: TextOverflow.ellipsis),
            subtitle: Text('${a['category']}${a['deliveryMethod'] != null ? ' · ${a['deliveryMethod']}' : ''} · ${when(a['createdAt'])}'),
            trailing: Wrap(spacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
              if (a['autoReleaseBlocked'] == true) const Pill('Release blocked', tone: PillTone.warn),
              Pill('${a['status']}', tone: toneFor(a['status'])),
              Text(naira(a['amount']), style: const TextStyle(fontWeight: FontWeight.w600)),
            ]),
          );
        }));
      }),
    );
  }
}

class TransactionDetailPage extends HookConsumerWidget {
  const TransactionDetailPage({super.key, required this.id});
  final String id;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final reveal = useState(false);
    final s = ref.watch(sessionProvider).value;
    return PageScaffold(
      title: 'Transaction',
      actions: [
        if (s?.can('pii.reveal') == true) TextButton.icon(onPressed: () => reveal.value = !reveal.value, icon: Icon(reveal.value ? Icons.visibility_off : Icons.visibility), label: Text(reveal.value ? 'Hide details' : 'Reveal details (audited)')),
        IconButton(onPressed: () => context.go('/transactions'), icon: const Icon(Icons.close)),
      ],
      child: ViewBuilder(view: 'transaction', params: {'id': id, 'reveal': reveal.value}, builder: (context, d, refresh) {
        final a = Map<String, dynamic>.from(d['agreement']);
        Widget party(String label, Map? u) => Expanded(child: Section(title: label, child: u == null ? const Text('—') : Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('${u['name']}', style: const TextStyle(fontWeight: FontWeight.w600)), Text('${u['phone']}'),
              const SizedBox(height: 6),
              Wrap(spacing: 6, children: [Pill('${u['tier']}', tone: PillTone.info), Pill('Trust ${u['trust'] ?? '—'}'), Pill('${u['status']}', tone: toneFor(u['status']))]),
              Text('Lifetime volume ${naira(u['lifetimeVolume'])}', style: Theme.of(context).textTheme.bodySmall),
              TextButton(onPressed: () => context.go('/risk/user/${u['id']}'), child: const Text('Open user')),
            ])));
        return ListView(children: [
          Section(title: '${a['shortCode']} · ${a['description']}', trailing: Pill('${a['status']}', tone: toneFor(a['status'])), child: Wrap(spacing: 24, runSpacing: 8, children: [
            Text('Amount ${naira(a['amount'])}'), Text('Category ${a['category']}'), Text('Created ${when(a['createdAt'])}'),
            if (a['releaseEligibleAt'] != null) Text('Release eligible ${when(a['releaseEligibleAt'])}'),
            if (a['autoReleaseBlocked'] == true) Pill('Auto-release blocked: ${a['autoReleaseBlockReason']}', tone: PillTone.warn),
            if (a['statusReason'] != null) Pill('${a['statusReason']}'),
          ])),
          const SizedBox(height: 12),
          Row(crossAxisAlignment: CrossAxisAlignment.start, children: [party('Buyer', d['buyer']), const SizedBox(width: 12), party('Seller', d['seller'])]),
          const SizedBox(height: 12),
          Section(title: 'Actions', child: Wrap(spacing: 8, runSpacing: 8, children: [
            if (a['activeShipmentId'] != null) OutlinedButton(onPressed: () => context.go('/deliveries/${a['activeShipmentId']}'), child: const Text('Open delivery')),
            if (a['autoReleaseBlocked'] == true && s?.can('dispute.decide') == true)
              OutlinedButton(onPressed: () async { if (await runAdminAction(context, ref, 'release.unblock', {'agreementId': id}, sensitive: true, confirmText: 'Unblock auto-release?')) refresh(); }, child: const Text('Unblock release')),
            if (a['payoutHold'] == true) Pill('Payout on hold: ${a['payoutHoldReason']}', tone: PillTone.bad),
            if (s?.can('payout.retry') == true && a['status'] == 'PROCESSING_RELEASE' && a['payoutHold'] == true) ...[
              FilledButton(onPressed: () async { if (await runAdminAction(context, ref, 'payout.retry', {'agreementId': id}, sensitive: true, confirmText: 'Retry the payout (3 more attempts)?')) refresh(); }, child: const Text('Retry payout')),
              OutlinedButton(onPressed: () async {
                final acct = TextEditingController(), bank = TextEditingController();
                final ok = await showDialog<bool>(context: context, builder: (dd) => AlertDialog(title: const Text('Change payout account'), content: SizedBox(width: 380, child: Column(mainAxisSize: MainAxisSize.min, children: [
                  const Text('Must be one of the seller’s saved payout accounts in their own name.'),
                  TextField(controller: acct, decoration: const InputDecoration(labelText: 'Account number')),
                  TextField(controller: bank, decoration: const InputDecoration(labelText: 'Bank code')),
                ])), actions: [TextButton(onPressed: () => Navigator.pop(dd, false), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(dd, true), child: const Text('Continue'))]));
                if (ok == true && context.mounted && await runAdminAction(context, ref, 'payout.changeDestination', {'agreementId': id, 'accountNumber': acct.text.trim(), 'bankCode': bank.text.trim()}, sensitive: true, confirmText: 'Update payout account?')) refresh();
              }, child: const Text('Change payout account')),
            ],
            if (s?.can('refund.issue') == true && ['FUNDED', 'IN_PROGRESS', 'READY_FOR_RELEASE', 'DISPUTED'].contains(a['status']))
              OutlinedButton(onPressed: () async { if (await _refundDialog(context, ref, id, a)) refresh(); }, child: const Text('Refund buyer')),
          ])),
          const SizedBox(height: 12),
          Section(title: 'Status history', child: Column(children: [for (final h in List<Map>.from(d['history'] ?? [])..sort((x, y) => '${x['createdAt']}'.compareTo('${y['createdAt']}')))
            ListTile(dense: true, contentPadding: EdgeInsets.zero, title: Text('${h['context']}: ${h['oldStatus'] ?? '—'} → ${h['newStatus']}'), subtitle: Text('${when(h['createdAt'])} · by ${h['changedBy']}'))])),
          const SizedBox(height: 12),
          Section(title: 'Chat (evidence)', child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final m in List<Map>.from(d['chat'] ?? []))
              Padding(padding: const EdgeInsets.only(bottom: 6), child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                SizedBox(width: 110, child: Text(when(m['createdAt']), style: Theme.of(context).textTheme.bodySmall)),
                Expanded(child: Text('${m['senderId'] == a['senderId'] ? 'Buyer' : m['senderId'] == a['recipientId'] ? 'Seller' : 'System'}: ${m['body'] ?? '[photo]'}')),
                if (m['flagged'] == true) Pill('${m['flagReason'] ?? 'Flagged'}', tone: PillTone.bad),
              ])),
            if ((d['chat'] as List?)?.isEmpty ?? true) const Text('No messages.'),
          ])),
          const SizedBox(height: 24),
        ]);
      }),
    );
  }
}

/// v7: the reason decides who carries the 2% payment fee (FEE_POLICY in amplify/functions/shared/rules.ts).
Future<bool> _refundDialog(BuildContext context, WidgetRef ref, String id, Map a) async {
  String reason = 'ADMIN';
  bool feeToBuyer = false, recover = false;
  final ok = await showDialog<bool>(context: context, builder: (d) => StatefulBuilder(builder: (d, set) => AlertDialog(
        title: const Text('Refund buyer'),
        content: SizedBox(width: 460, child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          for (final (v, l, h) in const [
            ('SELLER_NO_DELIVERY', 'Seller didn’t deliver', 'Fee refunded to buyer · taken from seller’s next payout'),
            ('PROHIBITED', 'Prohibited item', 'Fee refunded to buyer · taken from seller’s next payout'),
            ('ADMIN', 'Other (choose fee handling)', 'Use for goodwill or Cleer errors'),
          ])
            RadioListTile<String>(contentPadding: EdgeInsets.zero, value: v, groupValue: reason, onChanged: (x) => set(() => reason = x!), title: Text(l), subtitle: Text(h)),
          if (reason == 'ADMIN') ...[
            SwitchListTile(contentPadding: EdgeInsets.zero, value: feeToBuyer, onChanged: (x) => set(() => feeToBuyer = x), title: const Text('Refund the 2% fee to the buyer')),
            if (feeToBuyer) SwitchListTile(contentPadding: EdgeInsets.zero, value: recover, onChanged: (x) => set(() => recover = x), title: const Text('Recover the fee from the seller')),
          ],
        ])),
        actions: [TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Continue'))],
      )));
  if (ok != true || !context.mounted) return false;
  return runAdminAction(context, ref, 'refund.issue', {'agreementId': id, 'reason': reason, if (reason == 'ADMIN') 'feeToBuyer': feeToBuyer, if (reason == 'ADMIN') 'recoverFromSeller': recover}, sensitive: true, confirmText: 'Refund ${naira(a['amount'] as num?)}?');
}
