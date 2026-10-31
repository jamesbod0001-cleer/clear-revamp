import 'package:cleer_admin/data/admin_api.dart';
import 'package:cleer_admin/ui/widgets/common.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class DisputesPage extends HookWidget {
  const DisputesPage({super.key});
  @override
  Widget build(BuildContext context) {
    final status = useState('OPEN');
    return PageScaffold(
      title: 'Disputes',
      actions: [SegmentedButton<String>(segments: const [ButtonSegment(value: 'OPEN', label: Text('Open')), ButtonSegment(value: 'UNDER_REVIEW', label: Text('In review')), ButtonSegment(value: 'RESOLVED', label: Text('Resolved'))], selected: {status.value}, onSelectionChanged: (s) => status.value = s.first)],
      child: ViewBuilder(view: 'disputes', params: {'status': status.value}, builder: (context, d, _) {
        final rows = List<Map>.from(d)..sort((a, b) => (b['priority'] == 'HIGH' ? 1 : 0).compareTo(a['priority'] == 'HIGH' ? 1 : 0));
        if (rows.isEmpty) return const Center(child: Text('Nothing here.'));
        return Card(child: ListView.separated(itemCount: rows.length, separatorBuilder: (_, __) => const Divider(height: 1), itemBuilder: (_, i) {
          final x = rows[i];
          final overdue = x['respondBy'] != null && DateTime.parse(x['respondBy']).isBefore(DateTime.now()) && x['stage'] == 'AWAITING_RESPONSE';
          return ListTile(
            onTap: () => context.go('/disputes/${x['id']}'),
            title: Text('${x['reason']}'),
            subtitle: Text('Opened ${when(x['createdAt'])} · ${x['assigneeName'] ?? 'Unassigned'}'),
            trailing: Wrap(spacing: 6, children: [
              if (x['priority'] == 'HIGH') const Pill('High', tone: PillTone.bad),
              if (x['isLateClaim'] == true) const Pill('Late claim', tone: PillTone.warn),
              if (overdue) const Pill('Response overdue', tone: PillTone.bad),
              Pill('${x['stage']}', tone: toneFor(x['stage'])),
            ]),
          );
        }));
      }),
    );
  }
}

class DisputeDetailPage extends ConsumerWidget {
  const DisputeDetailPage({super.key, required this.id});
  final String id;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(sessionProvider).value;
    return PageScaffold(
      title: 'Dispute',
      actions: [IconButton(onPressed: () => context.go('/disputes'), icon: const Icon(Icons.close))],
      child: ViewBuilder(view: 'dispute', params: {'id': id}, builder: (context, d, refresh) {
        final dp = Map<String, dynamic>.from(d['dispute']);
        final a = Map<String, dynamic>.from(d['agreement'] ?? {});
        final open = dp['status'] != 'RESOLVED' && dp['status'] != 'DISMISSED';
        String side(String? uid) => uid == a['senderId'] ? 'Buyer' : uid == a['recipientId'] ? 'Seller' : 'Cleer';
        return ListView(children: [
          Section(
            title: '${dp['reason']} · ${naira(a['amount'])}',
            trailing: Wrap(spacing: 6, children: [if (dp['isLateClaim'] == true) const Pill('Late claim', tone: PillTone.warn), Pill('${dp['stage']}', tone: toneFor(dp['stage']))]),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Raised by ${side(dp['raisedById'])} · ${when(dp['createdAt'])} · respond by ${when(dp['respondBy'])}'),
              const SizedBox(height: 6),
              Text('${dp['description']}'),
              if (dp['decision'] != null) ...[const SizedBox(height: 8), Pill('Decision: ${dp['decision']}', tone: PillTone.good), Text('${dp['decisionNote'] ?? ''}')],
              const SizedBox(height: 8),
              TextButton(onPressed: () => context.go('/transactions/${dp['agreementId']}'), child: const Text('Open transaction')),
            ]),
          ),
          const SizedBox(height: 12),
          if (open) Section(title: 'Decide', child: Wrap(spacing: 8, runSpacing: 8, children: [
            OutlinedButton(onPressed: () async { if (await runAdminAction(context, ref, 'dispute.assign', {'disputeId': id})) refresh(); }, child: const Text('Assign to me')),
            OutlinedButton(onPressed: () => _requestInfo(context, ref, refresh), child: const Text('Request info')),
            if (s?.can('dispute.decide') == true) ...[
              FilledButton(onPressed: () async { if (await _decide(context, ref, 'RELEASE_TO_SELLER')) refresh(); }, child: const Text('Release to seller')),
              FilledButton(style: FilledButton.styleFrom(backgroundColor: const Color(0xFF9F1B1D)), onPressed: () async { if (await _decide(context, ref, 'REFUND_BUYER')) refresh(); }, child: const Text('Refund buyer')),
              OutlinedButton(onPressed: () async { if (await _decide(context, ref, 'SPLIT')) refresh(); }, child: const Text('Split')),
            ],
          ])),
          const SizedBox(height: 12),
          Section(title: 'Evidence', child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final e in List<Map>.from(d['evidence']))
              ListTile(dense: true, contentPadding: EdgeInsets.zero, leading: Pill('${e['side']}', tone: e['side'] == 'BUYER' ? PillTone.info : e['side'] == 'SELLER' ? PillTone.good : PillTone.neutral),
                  title: Text('${e['kind']}${e['note'] != null ? ' · ${e['note']}' : ''}'), subtitle: Text(when(e['createdAt'])), trailing: e['key'] != null ? FileChip(k: e['key']) : null),
            if ((d['evidence'] as List).isEmpty) const Text('No evidence submitted.'),
          ])),
          const SizedBox(height: 12),
          ProofChain(events: List.from(d['deliveryEvents'] ?? []), chain: d['chain']),
          const SizedBox(height: 12),
          Section(title: 'Messages', child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final m in List<Map>.from(d['messages'])) Padding(padding: const EdgeInsets.only(bottom: 6), child: Text('${m['senderRole']} · ${when(m['createdAt'])}: ${m['body']}')),
          ])),
          const SizedBox(height: 24),
        ]);
      }),
    );
  }

  Future<void> _requestInfo(BuildContext context, WidgetRef ref, VoidCallback refresh) async {
    final c = TextEditingController();
    const to = 'BOTH';
    final ok = await showDialog<bool>(context: context, builder: (d) => StatefulBuilder(builder: (d, set) => AlertDialog(
          title: const Text('Request information'),
          content: SizedBox(width: 420, child: Column(mainAxisSize: MainAxisSize.min, children: [
            const Text('Sent to both parties and added to the dispute thread.'),
            const SizedBox(height: 8),
            TextField(controller: c, maxLines: 3, decoration: const InputDecoration(hintText: 'e.g. Please upload an unboxing video and the courier receipt.', border: OutlineInputBorder())),
          ])),
          actions: [TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Send'))],
        )));
    if (ok == true && c.text.trim().isNotEmpty && context.mounted && await runAdminAction(context, ref, 'dispute.requestInfo', {'disputeId': id, 'body': c.text.trim(), 'to': to})) refresh();
  }

  Future<bool> _decide(BuildContext context, WidgetRef ref, String decision) async {
    int split = 50;
    bool prohibited = false;
    final note = TextEditingController();
    final ok = await showDialog<bool>(context: context, builder: (d) => StatefulBuilder(builder: (d, set) => AlertDialog(
          title: Text(switch (decision) { 'RELEASE_TO_SELLER' => 'Release to seller', 'REFUND_BUYER' => 'Refund buyer', _ => 'Split funds' }),
          content: SizedBox(width: 440, child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (decision == 'SPLIT') Row(children: [const Text('To seller'), Expanded(child: Slider(value: split.toDouble(), min: 10, max: 90, divisions: 8, label: '$split%', onChanged: (v) => set(() => split = v.round()))), Text('$split%')]),
            if (decision == 'REFUND_BUYER') CheckboxListTile(contentPadding: EdgeInsets.zero, value: prohibited, onChanged: (v) => set(() => prohibited = v ?? false), title: const Text('Prohibited item listed by the seller'), subtitle: const Text('Buyer gets the 2% fee back in every refund to them; it’s taken from the seller’s next payout.')),
            TextField(controller: note, maxLines: 3, decoration: const InputDecoration(labelText: 'Message to both parties', border: OutlineInputBorder())),
          ])),
          actions: [TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Continue'))],
        )));
    if (ok != true || !context.mounted) return false;
    return runAdminAction(context, ref, 'dispute.decide', {'disputeId': id, 'decision': decision, if (decision == 'SPLIT') 'splitPercentToSeller': split, if (decision == 'REFUND_BUYER') 'prohibited': prohibited, 'publicNote': note.text.trim().isEmpty ? null : note.text.trim()}, sensitive: true, confirmText: 'Record decision (cannot be undone)');
  }
}
