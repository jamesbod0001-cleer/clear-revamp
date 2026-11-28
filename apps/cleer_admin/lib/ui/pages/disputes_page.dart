import 'package:cleer_admin/l10n/tr.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer_admin/data/admin_api.dart';
import 'package:cleer_admin/ui/widgets/common.dart';
import 'package:cleer_admin/ui/widgets/dispute_copilot.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class DisputesPage extends HookWidget {
  DisputesPage({super.key});
  @override
  Widget build(BuildContext context) {
    final status = useState('OPEN');
    return PageScaffold(
      title: tr.disputes,
      actions: [SegmentedButton<String>(segments: [ButtonSegment(value: 'OPEN', label: Text(tr.open)), ButtonSegment(value: 'UNDER_REVIEW', label: Text(tr.inReview)), ButtonSegment(value: 'RESOLVED', label: Text(tr.resolved))], selected: {status.value}, onSelectionChanged: (s) => status.value = s.first)],
      child: AdminView(view: 'disputes', params: {'status': status.value}, builder: (context, d, _) {
        final rows = List<Map>.from(d)..sort((a, b) => (b['priority'] == 'HIGH' ? 1 : 0).compareTo(a['priority'] == 'HIGH' ? 1 : 0));
        if (rows.isEmpty) return Center(child: Text(tr.nothingHere));
        return Card(child: ListView.separated(itemCount: rows.length, separatorBuilder: (_, __) => const Divider(height: 1), itemBuilder: (_, i) {
          final x = rows[i];
          final overdue = x['respondBy'] != null && DateTime.parse(x['respondBy']).isBefore(DateTime.now()) && x['stage'] == 'AWAITING_RESPONSE';
          return ListTile(
            onTap: () => context.go('/disputes/${x['id']}'),
            title: Text('${x['reason']}'),
            subtitle: Text(tr.opened('${when(x['createdAt'])}', '${x['assigneeName'] ?? tr.unassigned}')),
            trailing: Wrap(spacing: 6, children: [
              if (x['priority'] == 'HIGH') Pill(tr.high, tone: PillTone.bad),
              if (x['isLateClaim'] == true) Pill(tr.lateClaim, tone: PillTone.warn),
              if (overdue) Pill(tr.responseOverdue, tone: PillTone.bad),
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
      title: tr.dispute,
      actions: [IconButton(onPressed: () => context.go('/disputes'), icon: const Icon(Icons.close))],
      child: AdminView(view: 'dispute', params: {'id': id}, builder: (context, d, refresh) {
        final dp = Map<String, dynamic>.from(d['dispute']);
        final a = Map<String, dynamic>.from(d['agreement'] ?? {});
        final canRequest = s?.can('support.reply') == true;
        final open = dp['status'] != 'RESOLVED' && dp['status'] != 'DISMISSED';
        String side(String? uid) => uid == a['senderId'] ? tr.buyer : uid == a['recipientId'] ? tr.seller : tr.cleer;
        return ListView(children: [
          Section(
            title: '${dp['reason']} · ${naira(a['amount'])}',
            trailing: Wrap(spacing: 6, children: [if (dp['isLateClaim'] == true) Pill(tr.lateClaim, tone: PillTone.warn), Pill('${dp['stage']}', tone: toneFor(dp['stage']))]),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(tr.raisedByRespondBy('${side(dp['raisedById'])}', '${when(dp['createdAt'])}', '${when(dp['respondBy'])}')),
              const SizedBox(height: 6),
              Text('${dp['description']}'),
              if (dp['decision'] != null) ...[const SizedBox(height: 8), Pill(tr.decision('${dp['decision']}'), tone: PillTone.good), Text('${dp['decisionNote'] ?? ''}')],
              const SizedBox(height: 8),
              TextButton(onPressed: () => context.go('/transactions/${dp['agreementId']}'), child: Text(tr.openTransaction)),
            ]),
          ),
          const SizedBox(height: 12),
          DisputeCopilot(
            disputeId: id,
            onDraftRequest: open && canRequest
                ? (draft) => _requestInfo(context, ref, refresh, draft: draft)
                : null,
          ),
          const SizedBox(height: 12),
          if (open) Section(title: tr.decide, child: Wrap(spacing: 8, runSpacing: 8, children: [
            OutlinedButton(onPressed: () async { if (await runAdminAction(context, ref, 'dispute.assign', {'disputeId': id})) refresh(); }, child: Text(tr.assignToMe)),
            if (canRequest) OutlinedButton(onPressed: () => _requestInfo(context, ref, refresh), child: Text(tr.requestInfo)),
            if (s?.can('dispute.decide') == true) ...[
              if (d['reason'] != 'booking_no_show') FilledButton(onPressed: () async { if (await _decide(context, ref, 'RELEASE_TO_SELLER')) refresh(); }, child: Text(tr.releaseToSeller)),
              FilledButton(style: FilledButton.styleFrom(backgroundColor: AppColors.error), onPressed: () async { if (await _decide(context, ref, 'REFUND_BUYER')) refresh(); }, child: Text(tr.refundBuyer)),
              OutlinedButton(onPressed: () async { if (await _decide(context, ref, 'SPLIT', bookingNoShow: d['reason'] == 'booking_no_show')) refresh(); }, child: Text(d['reason'] == 'booking_no_show' ? tr.awardBookingDeposit : tr.split)),
            ],
          ])),
          const SizedBox(height: 12),
          Section(title: tr.evidence, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final e in List<Map>.from(d['evidence']))
              ListTile(dense: true, contentPadding: EdgeInsets.zero, leading: Pill('${e['side']}', tone: e['side'] == 'BUYER' ? PillTone.info : e['side'] == 'SELLER' ? PillTone.good : PillTone.neutral),
                  title: Text('${e['kind']}${e['note'] != null ? ' · ${e['note']}' : ''}'), subtitle: Text(when(e['createdAt'])), trailing: e['key'] != null ? FileChip(k: e['key']) : null),
            if ((d['evidence'] as List).isEmpty) Text(tr.noEvidenceSubmitted),
          ])),
          const SizedBox(height: 12),
          ProofChain(events: List.from(d['deliveryEvents'] ?? []), chain: d['chain']),
          const SizedBox(height: 12),
          Section(title: tr.messages, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            for (final m in List<Map>.from(d['messages'])) Padding(padding: const EdgeInsets.only(bottom: 6), child: Text('${m['senderRole']} · ${when(m['createdAt'])}: ${m['body']}')),
          ])),
          const SizedBox(height: 24),
        ]);
      }),
    );
  }

  Future<void> _requestInfo(
    BuildContext context,
    WidgetRef ref,
    VoidCallback refresh, {
    String? draft,
  }) async {
    final body = await showDialog<String>(
      context: context,
      builder: (_) => _EvidenceRequestDialog(draft: draft),
    );
    if (body == null || !context.mounted) return;
    final sent = await runAdminAction(context, ref, 'dispute.requestInfo', {
      'disputeId': id,
      'body': body,
      'to': 'BOTH',
    });
    if (sent && context.mounted) refresh();
  }

  Future<bool> _decide(BuildContext context, WidgetRef ref, String decision, {bool bookingNoShow = false}) async {
    int split = bookingNoShow ? 30 : 50;
    bool prohibited = false;
    final note = TextEditingController();
    final ok = await showDialog<bool>(context: context, builder: (d) => StatefulBuilder(builder: (d, set) => AlertDialog(
          title: Text(switch (decision) { 'RELEASE_TO_SELLER' => tr.releaseToSeller, 'REFUND_BUYER' => tr.refundBuyer, _ => tr.splitFunds }),
          content: SizedBox(width: 440, child: Column(mainAxisSize: MainAxisSize.min, children: [
            if (decision == 'SPLIT' && bookingNoShow) Text(tr.bookingDepositDecision),
            if (decision == 'SPLIT' && !bookingNoShow) Row(children: [Text(tr.toSeller), Expanded(child: Slider(value: split.toDouble(), min: 10, max: 90, divisions: 8, label: '$split%', onChanged: (v) => set(() => split = v.round()))), Text('$split%')]),
            if (decision == 'REFUND_BUYER') CheckboxListTile(contentPadding: EdgeInsets.zero, value: prohibited, onChanged: (v) => set(() => prohibited = v ?? false), title: Text(tr.prohibitedItemListedByTheSeller), subtitle: Text(tr.buyerGetsThe2FeeBack)),
            TextField(controller: note, maxLines: 3, decoration: InputDecoration(labelText: tr.messageToBothParties, border: OutlineInputBorder())),
          ])),
          actions: [TextButton(onPressed: () => Navigator.pop(d, false), child: Text(tr.cancel)), FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(tr.continue2e026))],
        )));
    if (ok != true || !context.mounted) return false;
    return runAdminAction(context, ref, 'dispute.decide', {'disputeId': id, 'decision': decision, if (decision == 'SPLIT') 'splitPercentToSeller': split, if (decision == 'REFUND_BUYER') 'prohibited': prohibited, 'publicNote': note.text.trim().isEmpty ? null : note.text.trim()}, sensitive: true, confirmText: tr.recordDecisionCannotBeUndone);
  }
}

class _EvidenceRequestDialog extends HookWidget {
  const _EvidenceRequestDialog({this.draft});

  final String? draft;

  @override
  Widget build(BuildContext context) {
    final controller = useTextEditingController(text: draft);
    useListenable(controller);
    final body = controller.text.trim();
    return AlertDialog(
      scrollable: true,
      title: Text(tr.requestInformation),
      content: SizedBox(
        width: 420,
        child: Column(
          mainAxisSize: MainAxisSize.min,
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(tr.sentToBothPartiesAndAdded),
            if (draft != null) ...[
              const SizedBox(height: 8),
              Text(tr.reviewEvidenceRequest),
            ],
            const SizedBox(height: 8),
            TextField(
              controller: controller,
              maxLength: 1000,
              maxLines: 5,
              decoration: InputDecoration(
                hintText: tr.eGPleaseUploadAnUnboxing,
                border: const OutlineInputBorder(),
              ),
            ),
          ],
        ),
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr.cancel),
        ),
        FilledButton(
          onPressed: body.isEmpty || body.length > 1000
              ? null
              : () => Navigator.pop(context, body),
          child: Text(tr.send),
        ),
      ],
    );
  }
}
