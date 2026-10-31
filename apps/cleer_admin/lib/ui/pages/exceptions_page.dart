import 'package:cleer_admin/data/admin_api.dart';
import 'package:cleer_admin/ui/widgets/common.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Every edge case lands here with a suggested action. Severity HIGH first.
const playbook = {
  'ACCOUNT_TAKEOVER': ['Freeze account + sign out everywhere', 'Call the registered phone; confirm recent changes', 'Reverse payout-account changes made in the last 24h', 'Unfreeze only after NIN selfie re-check (second admin)'],
  'PAYOUT_FAILED': ['Check bank status / account name', 'If name mismatch: ask user for an account in their legal name', 'Retry payout from the transaction'],
  'CHARGEBACK': ['Pull proof chain + chat as evidence', 'Respond to the card network before the deadline', 'Freeze buyer if pattern repeats'],
  'DUPLICATE_ACCOUNT': ['Compare device, bank, phone', 'Freeze the newer account if same person', 'Keep funds in escrow until resolved'],
  'NAME_MISMATCH': ['Compare NIMC name vs account / bank name', 'Approve in ID & CAC if it’s a spelling variant', 'Reject if a different person'],
  'COURIER_LOST': ['Open claim with courier', 'Keep funds in escrow', 'Refund buyer if courier confirms loss'],
  'LATE_CLAIM': ['Compare seller packing photos/video with buyer evidence', 'Check handover code + GPS', 'Decide in the dispute'],
  'SILENT_BUYER': ['Review proof chain', 'Call buyer twice over 24h', 'Release if proof is consistent (Unblock release)'],
  'LIMIT_BREACH': ['Check for split transactions across accounts', 'Ask user to verify NIN / CAC'],
  'SUSPICIOUS_LINK': ['Review chat', 'Warn sender; restrict if repeated', 'Report look-alike domains for takedown'],
  'INSIDER_RISK': ['Review staff audit log', 'Revoke temporary access', 'Escalate to super admin'],
  'CANCEL_REVIEW': ['Open Cancellations', 'Look for pay-then-cancel within minutes, no chat, linked devices', 'Approve to refund (fee kept) or reject so the agreement continues'],
  'UNAUTHORISED_CANCEL': ['The cancel was reverted automatically', 'Check the user’s app version; old builds must update', 'Repeated attempts → review the account'],
  'FEE_RECOVERY': ['Seller has no payouts coming; contact them or waive in Cancellations'],
  'OTHER': ['Read the summary and route to the right queue'],
};

class ExceptionsPage extends HookConsumerWidget {
  const ExceptionsPage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = useState('OPEN');
    final s = ref.watch(sessionProvider).value;
    return PageScaffold(
      title: 'Exceptions',
      actions: [SegmentedButton<String>(segments: const [ButtonSegment(value: 'OPEN', label: Text('Open')), ButtonSegment(value: 'IN_PROGRESS', label: Text('In progress')), ButtonSegment(value: 'RESOLVED', label: Text('Resolved'))], selected: {status.value}, onSelectionChanged: (v) => status.value = v.first)],
      child: ViewBuilder(view: 'exceptions', params: {'status': status.value}, builder: (context, d, refresh) {
        final rows = List<Map>.from(d)..sort((a, b) => _sev(b['severity']).compareTo(_sev(a['severity'])));
        if (rows.isEmpty) return const Center(child: Text('No cases.'));
        return ListView(children: [
          for (final e in rows)
            Padding(padding: const EdgeInsets.only(bottom: 10), child: Section(
              title: '${e['kind']} · ${e['summary']}',
              trailing: Pill('${e['severity']}', tone: toneFor(e['severity'])),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                if (e['suggestedAction'] != null) Text('Suggested: ${e['suggestedAction']}', style: const TextStyle(fontWeight: FontWeight.w600)),
                const SizedBox(height: 6),
                for (final (i, step) in (playbook[e['kind']] ?? playbook['OTHER']!).indexed) Text('${i + 1}. $step'),
                const SizedBox(height: 8),
                Wrap(spacing: 8, runSpacing: 8, children: [
                  if (e['agreementId'] != null) OutlinedButton(onPressed: () => context.go('/transactions/${e['agreementId']}'), child: const Text('Transaction')),
                  if (e['userId'] != null) OutlinedButton(onPressed: () => context.go('/risk/user/${e['userId']}'), child: const Text('User')),
                  if (s?.can('risk.manage') == true && e['status'] == 'OPEN') OutlinedButton(onPressed: () async { if (await runAdminAction(context, ref, 'exception.update', {'id': e['id'], 'status': 'IN_PROGRESS'})) refresh(); }, child: const Text('Take it')),
                  if (s?.can('risk.manage') == true && e['status'] != 'RESOLVED') FilledButton(onPressed: () async {
                    final c = TextEditingController();
                    final ok = await showDialog<bool>(context: context, builder: (dd) => AlertDialog(title: const Text('Resolution'), content: SizedBox(width: 400, child: TextField(controller: c, autofocus: true, maxLines: 3)), actions: [TextButton(onPressed: () => Navigator.pop(dd, false), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(dd, true), child: const Text('Resolve'))]));
                    if (ok == true && c.text.trim().isNotEmpty && context.mounted && await runAdminAction(context, ref, 'exception.update', {'id': e['id'], 'status': 'RESOLVED', 'resolution': c.text.trim()})) refresh();
                  }, child: const Text('Resolve')),
                ]),
                if (e['resolution'] != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text('Resolution: ${e['resolution']}')),
              ]),
            )),
        ]);
      }),
    );
  }
}

int _sev(String? s) => switch (s) { 'HIGH' => 3, 'MEDIUM' => 2, _ => 1 };
