import 'package:cleer_admin/ui/widgets/common.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

// v6 · macros follow the rules in design_handoff_cleer_app/README.md §4.
const _playbooks = {
  'Payment pending': 'Hi! Bank transfers can take up to 30 minutes to reflect. Your money is safe — if it’s not showing after 30 minutes, reply here with your bank receipt and we’ll trace it.',
  'Release timing': 'Funds release as soon as the buyer confirms. Otherwise the buyer has 24 hours after proof of delivery to report a problem (2 hours for perishables), then the money releases automatically. In-person handovers release the moment the buyer gives their code.',
  'Inspection reminder': 'Please check your item now. We remind you at 12h, 4h and 1h left. After the deadline the money goes to the seller and can’t be reversed.',
  'Dispute timeline': 'Your money stays locked. The other side has 48 hours to respond, and Cleer decides within 72 hours of your report.',
  'Refund timing': 'Refunds to bank transfer, USSD or OPay arrive within 24 hours of a decision. Card refunds take 3–7 working days. The 2% payment fee isn’t refundable unless the seller was at fault.',
  'How to cancel': 'Before payment, either of you can cancel from the agreement and nothing is charged. After payment, tap Ask to cancel: the other side has 24 hours to agree, or Cleer decides. If the item is already on its way, tap Problem instead.',
  'Seller not delivering': 'If nothing is sent by the delivery date (or 5 days after payment if no date was set), you can cancel 48 hours later from the agreement and get everything back, including the payment fee.',
  'Why the fee wasn’t refunded': 'Our payment processor keeps the 2% fee on every payment. When a buyer cancels by choice or both sides agree, it isn’t refunded. When the seller is at fault, Cleer refunds it and recovers it from the seller.',
  'Payout name mismatch': 'For your safety, payouts can only go to a bank account in your verified legal name. Please add an account in your own name under Profile → Payout account. A new payout bank holds its first payout for 24 hours.',
  'Limit reached': 'Phone-only accounts can transact up to ₦10,000 in total. Verify your NIN or BVN with a selfie in Profile → Verify ID (2 minutes) for a ₦1,000,000 account limit. Registered businesses (CAC) get ₦20,000,000.',
  'Signing up from abroad': 'You don’t need a Nigerian number. Choose “Live outside Nigeria?” on the phone screen, get your code by WhatsApp or email, verify your NIN or BVN with a selfie, then send ₦50 from a Nigerian account in your name. We refund it straight away.',
  'Trusted person': 'If you’re abroad, add a trusted person on the agreement. They get an SMS link, check the item, then give the rider the code. They can report a problem with photos and only release the money if you allow it.',
};

/// Shared team inbox: threads Ada handed to a human (WAITING_HUMAN) and ones a human is handling.
class SupportPage extends HookWidget {
  const SupportPage({super.key});
  @override
  Widget build(BuildContext context) {
    final status = useState('WAITING_HUMAN');
    return PageScaffold(
      title: 'Support inbox',
      actions: [SegmentedButton<String>(segments: const [ButtonSegment(value: 'WAITING_HUMAN', label: Text('Waiting')), ButtonSegment(value: 'HUMAN', label: Text('Mine & team')), ButtonSegment(value: 'RESOLVED', label: Text('Resolved'))], selected: {status.value}, onSelectionChanged: (s) => status.value = s.first)],
      child: ViewBuilder(view: 'support', params: {'status': status.value}, builder: (context, d, _) {
        final rows = List<Map>.from(d);
        if (rows.isEmpty) return const Center(child: Text('Inbox zero.'));
        return Card(child: ListView.separated(itemCount: rows.length, separatorBuilder: (_, __) => const Divider(height: 1), itemBuilder: (_, i) {
          final t = rows[i];
          final waitMin = DateTime.now().difference(DateTime.parse(t['createdAt'])).inMinutes;
          return ListTile(
            onTap: () => context.go('/support/${t['id']}'),
            title: Text('${t['subject'] ?? 'Conversation'}'),
            subtitle: Text('${t['assignedAdminName'] ?? 'Unassigned'} · ${when(t['createdAt'])}'),
            trailing: Pill(waitMin > 60 ? 'Waiting ${waitMin ~/ 60}h' : 'Waiting ${waitMin}m', tone: waitMin > 30 ? PillTone.bad : PillTone.warn),
          );
        }));
      }),
    );
  }
}

class SupportThreadPage extends HookConsumerWidget {
  const SupportThreadPage({super.key, required this.id});
  final String id;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = useTextEditingController();
    useListenable(c);
    return PageScaffold(
      title: 'Conversation',
      actions: [IconButton(onPressed: () => context.go('/support'), icon: const Icon(Icons.close))],
      child: ViewBuilder(view: 'supportThread', params: {'id': id}, builder: (context, d, refresh) {
        final t = Map<String, dynamic>.from(d['thread'] ?? {});
        Future<void> send(bool resolve) async {
          if (c.text.trim().isEmpty && !resolve) return;
          if (await runAdminAction(context, ref, 'support.reply', {'threadId': id, 'text': c.text.trim().isEmpty ? 'This conversation has been resolved. Reply any time if you need more help.' : c.text.trim(), 'resolve': resolve})) { c.clear(); refresh(); }
        }
        return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(flex: 3, child: Card(child: Column(children: [
            Expanded(child: ListView(padding: const EdgeInsets.all(16), children: [
              for (final m in List<Map>.from(d['messages']))
                Align(
                  alignment: m['sender'] == 'USER' ? Alignment.centerLeft : Alignment.centerRight,
                  child: Container(
                    margin: const EdgeInsets.only(bottom: 8), padding: const EdgeInsets.all(10), constraints: const BoxConstraints(maxWidth: 480),
                    decoration: BoxDecoration(color: m['sender'] == 'USER' ? const Color(0xFFF0F1F3) : m['sender'] == 'AI' ? const Color(0xFFF1F4FF) : const Color(0xFFEEFDF3), borderRadius: BorderRadius.circular(12)),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('${m['senderName'] ?? m['sender']} · ${when(m['createdAt'])}', style: Theme.of(context).textTheme.labelSmall), Text('${m['text']}')]),
                  ),
                ),
            ])),
            if (t['status'] != 'RESOLVED') Padding(padding: const EdgeInsets.all(12), child: Row(children: [
              Expanded(child: TextField(controller: c, minLines: 1, maxLines: 4, decoration: const InputDecoration(hintText: 'Reply…', border: OutlineInputBorder()))),
              const SizedBox(width: 8),
              FilledButton(onPressed: c.text.trim().isEmpty ? null : () => send(false), child: const Text('Send')),
              const SizedBox(width: 6),
              OutlinedButton(onPressed: () => send(true), child: const Text('Resolve')),
            ])),
          ]))),
          const SizedBox(width: 12),
          SizedBox(width: 300, child: ListView(children: [
            Section(title: 'Context', child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Pill('${t['status']}', tone: toneFor(t['status'])),
              const SizedBox(height: 8),
              TextButton(onPressed: () => context.go('/risk/user/${t['userId']}'), child: const Text('Open user')),
              if (t['agreementId'] != null) TextButton(onPressed: () => context.go('/transactions/${t['agreementId']}'), child: const Text('Open transaction')),
            ])),
            const SizedBox(height: 12),
            Section(title: 'Playbooks', child: Column(children: [for (final e in _playbooks.entries) ListTile(dense: true, contentPadding: EdgeInsets.zero, title: Text(e.key), trailing: const Icon(Icons.north_west, size: 16), onTap: () => c.text = e.value)])),
          ])),
        ]);
      }),
    );
  }
}
