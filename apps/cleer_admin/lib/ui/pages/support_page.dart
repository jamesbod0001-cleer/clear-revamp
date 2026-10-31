import 'package:cleer_admin/l10n/tr.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer_admin/ui/widgets/common.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

// v6 · macros follow the rules in design_handoff_cleer_app/README.md §4.
final _playbooks = {
  'Payment pending': tr.hiBankTransfersCanTakeUp,
  'Release timing': tr.fundsReleaseAsSoonAsThe,
  'Inspection reminder': tr.pleaseCheckYourItemNowWe,
  'Dispute timeline': tr.yourMoneyStaysLockedTheOther,
  'Refund timing': tr.refundsToBankTransferUssdOr,
  'How to cancel': tr.beforePaymentEitherOfYouCan,
  'Seller not delivering': tr.ifNothingIsSentByThe,
  'Why the fee wasn’t refunded': tr.ourPaymentProcessorKeepsThe2,
  'Payout name mismatch': tr.forYourSafetyPayoutsCanOnly,
  'Limit reached': tr.phoneOnlyAccountsCanTransactUp,
  'Signing up from abroad': tr.youDonTNeedANigerian,
  'Trusted person': tr.ifYouReAbroadAddA,
};

/// Shared team inbox: threads AVA handed to a human (WAITING_HUMAN) and ones a human is handling.
class SupportPage extends HookWidget {
  SupportPage({super.key});
  @override
  Widget build(BuildContext context) {
    final status = useState('WAITING_HUMAN');
    return PageScaffold(
      title: tr.supportInbox,
      actions: [SegmentedButton<String>(segments: [ButtonSegment(value: 'WAITING_HUMAN', label: Text(tr.waiting)), ButtonSegment(value: 'HUMAN', label: Text(tr.mineTeam)), ButtonSegment(value: 'RESOLVED', label: Text(tr.resolved))], selected: {status.value}, onSelectionChanged: (s) => status.value = s.first)],
      child: AdminView(view: 'support', params: {'status': status.value}, builder: (context, d, _) {
        final rows = List<Map>.from(d);
        if (rows.isEmpty) return Center(child: Text(tr.inboxZero));
        return Card(child: ListView.separated(itemCount: rows.length, separatorBuilder: (_, __) => const Divider(height: 1), itemBuilder: (_, i) {
          final t = rows[i];
          final waitMin = DateTime.now().difference(DateTime.parse(t['createdAt'])).inMinutes;
          return ListTile(
            onTap: () => context.go('/support/${t['id']}'),
            title: Text('${t['subject'] ?? tr.conversation}'),
            subtitle: Text('${t['assignedAdminName'] ?? tr.unassigned} · ${when(t['createdAt'])}'),
            trailing: Pill(waitMin > 60 ? tr.waitingH('${waitMin ~/ 60}') : tr.waitingM('${waitMin}'), tone: waitMin > 30 ? PillTone.bad : PillTone.warn),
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
      title: tr.conversation,
      actions: [IconButton(onPressed: () => context.go('/support'), icon: const Icon(Icons.close))],
      child: AdminView(view: 'supportThread', params: {'id': id}, builder: (context, d, refresh) {
        final t = Map<String, dynamic>.from(d['thread'] ?? {});
        Future<void> send(bool resolve) async {
          if (c.text.trim().isEmpty && !resolve) return;
          if (await runAdminAction(context, ref, 'support.reply', {'threadId': id, 'text': c.text.trim().isEmpty ? tr.thisConversationHasBeenResolvedReply : c.text.trim(), 'resolve': resolve})) { c.clear(); refresh(); }
        }
        return Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(flex: 3, child: Card(child: Column(children: [
            Expanded(child: ListView(padding: const EdgeInsets.all(16), children: [
              if ((t['handoffSummary'] as String?)?.isNotEmpty == true)
                Card(child: ListTile(title: Text(tr.avaHandoffNote), subtitle: Text(t['handoffSummary'] as String))),
              for (final m in List<Map>.from(d['messages']))
                Align(
                  alignment: m['sender'] == 'USER' ? Alignment.centerLeft : Alignment.centerRight,
                  child: Container(
                    margin: const EdgeInsets.only(bottom: 8), padding: const EdgeInsets.all(10), constraints: const BoxConstraints(maxWidth: 480),
                    decoration: BoxDecoration(color: m['sender'] == 'USER' ? AppColors.surfaceSoft : m['sender'] == 'AI' ? AppColors.blueWash : AppColors.successLight, borderRadius: BorderRadius.circular(12)),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [Text('${m['senderName'] ?? m['sender']} · ${when(m['createdAt'])}', style: Theme.of(context).textTheme.labelSmall), Text('${m['text']}')]),
                  ),
                ),
            ])),
            if (t['status'] != 'RESOLVED') Padding(padding: const EdgeInsets.all(12), child: Row(children: [
              Expanded(child: TextField(controller: c, minLines: 1, maxLines: 4, decoration: InputDecoration(hintText: tr.reply, border: OutlineInputBorder()))),
              const SizedBox(width: 8),
              FilledButton(onPressed: c.text.trim().isEmpty ? null : () => send(false), child: Text(tr.send)),
              const SizedBox(width: 6),
              OutlinedButton(onPressed: () => send(true), child: Text(tr.resolve)),
            ])),
          ]))),
          const SizedBox(width: 12),
          SizedBox(width: 300, child: ListView(children: [
            Section(title: tr.context, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Pill('${t['status']}', tone: toneFor(t['status'])),
              const SizedBox(height: 8),
              TextButton(onPressed: () => context.go('/risk/user/${t['userId']}'), child: Text(tr.openUser)),
              if (t['agreementId'] != null) TextButton(onPressed: () => context.go('/transactions/${t['agreementId']}'), child: Text(tr.openTransaction)),
            ])),
            const SizedBox(height: 12),
            Section(title: tr.playbooks, child: Column(children: [for (final e in _playbooks.entries) ListTile(dense: true, contentPadding: EdgeInsets.zero, title: Text(e.key), trailing: const Icon(Icons.north_west, size: 16), onTap: () => c.text = e.value)])),
          ])),
        ]);
      }),
    );
  }
}
