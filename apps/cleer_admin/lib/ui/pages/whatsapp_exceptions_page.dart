import 'dart:convert';

import 'package:cleer_admin/data/admin_api.dart';
import 'package:cleer_admin/ui/widgets/common.dart';
import 'package:cleer_admin/ui/widgets/dispute_copilot.dart';
import 'package:cleer_admin/ui/widgets/kit.dart';
import 'package:cleer_admin/ui/widgets/labels.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

const _sev = {'HIGH': 'High', 'MEDIUM': 'Medium', 'LOW': 'Low'};
String _age(Object? minutes) {
  final m = (minutes as num?)?.toInt() ?? 0;
  if (m < 60) return '$m min';
  if (m < 24 * 60) return '${m ~/ 60} h';
  return '${m ~/ (24 * 60)} d';
}

/// Plain words for a WhatsApp case's kind.
String waCaseTitle(Object? kind) => switch ('$kind') {
      'USER_REPORT' => 'Buyer reported a problem · payout held',
      'PAYOUT_FAILED' => 'Payout to the seller failed',
      'CHARGEBACK' => 'Card payment reversed by the bank',
      'NAME_MISMATCH' => 'Payout name does not match',
      'COURIER_LOST' => 'Courier lost the parcel',
      'DELIVERY_BOOKING' => 'Courier booking needs checking',
      'LATE_CLAIM' => 'Problem reported after delivery',
      'SILENT_BUYER' => 'Buyer has not confirmed delivery',
      'CANCEL_REVIEW' => 'Cancellation needs a decision',
      'SUSPICIOUS_LINK' => 'Suspicious link in chat',
      _ => codeWords(kind),
    };

/// WhatsApp sales exceptions: anything the system would not decide by itself on a deal made or paid in WhatsApp.
class WhatsAppExceptionsPage extends ConsumerWidget {
  const WhatsAppExceptionsPage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(sessionProvider).value;
    return PageScaffold(
      title: 'WhatsApp sales exceptions',
      subtitle: 'Anything the system would not decide by itself on a WhatsApp sale. Most severe first, then oldest. Nothing here is decided by AI.',
      actions: [
        if (s?.can('team.manage') == true)
          OutlinedButton.icon(key: const Key('openSwitches'), onPressed: () => context.go('/whatsapp-exceptions/switches'), icon: const Icon(Icons.power_settings_new, size: 18), label: const Text('Emergency switches')),
      ],
      child: AdminView(view: 'whatsappExceptions', builder: (context, d, refresh) {
        final rows = [for (final r in d['rows'] as List? ?? []) Map<String, dynamic>.from(r)];
        final high = rows.where((r) => r['severity'] == 'HIGH').length;
        return ListView(padding: const EdgeInsets.only(bottom: 24), children: [
          KitRow(perRow: 3, children: [
            KitStat(label: 'Open cases', value: '${rows.length}', icon: Icons.inbox_outlined),
            KitStat(label: 'High severity', value: '$high', hint: 'Target: someone on it within ${d['targetHighMinutes'] ?? 60} min', icon: Icons.error_outline, tone: high > 0 ? PillTone.bad : PillTone.neutral),
            KitStat(label: 'Past the target', value: '${d['late'] ?? 0}', hint: 'High, untaken, over an hour old', icon: Icons.timer_outlined, tone: (d['late'] ?? 0) > 0 ? PillTone.bad : PillTone.good),
          ]),
          const SizedBox(height: 12),
          if (d['partial'] == true) const Padding(padding: EdgeInsets.only(bottom: 12), child: KitBanner('Only the newest WhatsApp deals were checked.', tone: PillTone.warn)),
          KitTile(
            title: 'Cases',
            icon: Icons.chat_outlined,
            child: KitTable(
              columns: const ['Case', 'Severity', 'Owner', 'Age', ''],
              flex: const [5, 2, 2, 1, 2],
              empty: 'No open WhatsApp sales cases.',
              rows: [
                for (final r in rows)
                  KitTableRow([
                    Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      KitTable.cell(waCaseTitle(r['kind']), strong: true, lines: 1),
                      KitTable.cell('${r['summary']}', muted: true, lines: 1),
                    ]),
                    Pill(_sev['${r['severity']}'] ?? 'Low', tone: toneFor(r['severity'])),
                    KitTable.cell('${r['owner']}${r['taken'] == true ? ' · taken' : ''}'),
                    KitTable.cell(_age(r['ageMinutes'])),
                    r['late'] == true ? const Pill('Past target', tone: PillTone.bad) : const SizedBox.shrink(),
                  ], onTap: () => context.go('/whatsapp-exceptions/${Uri.encodeComponent('${r['id']}')}')),
              ],
            ),
          ),
        ]);
      }),
    );
  }
}

/// One WhatsApp case: what happened, the evidence with people masked, and a decision that a second admin approves.
class WhatsAppCasePage extends HookConsumerWidget {
  const WhatsAppCasePage({super.key, required this.id});
  final String id;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final picked = useState<String?>(null);
    final split = useState(50);
    final s = ref.watch(sessionProvider).value;
    final mine = ref.watch(viewProvider(vk('myApprovals'))).value;
    return PageScaffold(
      title: 'WhatsApp sales case',
      subtitle: 'Admin › WhatsApp sales exceptions › $id',
      child: AdminView(view: 'whatsappException', params: {'id': id}, builder: (context, d, refresh) {
        final c = Map<String, dynamic>.from(d['case'] ?? {});
        final deal = d['deal'] == null ? null : Map<String, dynamic>.from(d['deal']);
        final buyer = d['buyer'] == null ? null : Map<String, dynamic>.from(d['buyer']);
        final seller = d['seller'] == null ? null : Map<String, dynamic>.from(d['seller']);
        final ev = Map<String, dynamic>.from(d['evidence'] ?? {});
        final decisions = [for (final x in d['decisions'] as List? ?? []) Map<String, dynamic>.from(x)];
        final chosen = decisions.where((x) => x['decision'] == picked.value).firstOrNull;
        // This person's own request for this case, if they already asked: a second admin must approve it.
        Map? request;
        for (final a in (mine is List ? mine : const [])) {
          if (a is! Map || a['action'] != 'waCase.decide') continue;
          final payload = a['payload'] is String ? (jsonDecode(a['payload']) as Map?) : a['payload'] as Map?;
          if (payload?['caseId'] == c['id'] && ['PENDING', 'APPROVED'].contains(a['status'])) request = a;
        }
        return ListView(padding: const EdgeInsets.only(bottom: 24), children: [
          KitTile(
            title: waCaseTitle(c['kind']),
            help: '${c['summary']}',
            icon: Icons.chat_outlined,
            tone: toneFor(c['severity']),
            trailing: Pill('${_sev['${c['severity']}'] ?? 'Low'} · ${c['owner']}', tone: toneFor(c['severity'])),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              const KitSub('What happened', first: true),
              for (final t in d['timeline'] as List? ?? [])
                Padding(padding: const EdgeInsets.only(bottom: 4), child: Text('• ${t['step']}  ·  ${when(t['at'] as String?)}', style: const TextStyle(fontSize: 13.5, color: kitInk))),
              Text('• ${waCaseTitle(c['kind'])}  ·  ${when(c['createdAt'] as String?)}', style: const TextStyle(fontSize: 13.5, color: AppColors.error, fontWeight: FontWeight.w600)),
              if (deal != null) Padding(padding: const EdgeInsets.only(top: 10), child: OutlinedButton(onPressed: () => context.go('/transactions/${deal['id']}'), child: Text('Open deal ${deal['code'] ?? ''}'))),
            ]),
          ),
          const SizedBox(height: 12),
          KitTile(
            title: 'Evidence (personal details hidden)',
            icon: Icons.folder_open_outlined,
            child: KitFacts([
              if (deal != null) ('Deal', KitFacts.text('${deal['code'] ?? '—'} · ${naira(deal['amount'])} · ${codeWords(deal['status'])}${deal['onHold'] == true ? ' · payout on hold' : ''}')),
              ('Buyer', KitFacts.text(buyer == null ? '—' : '${buyer['name']} · ${buyer['phone'] ?? ''}')),
              ('Seller', KitFacts.text(seller == null ? '—' : '${seller['name']} · ${seller['phone'] ?? ''}')),
              ('Dispute files', KitFacts.text('${ev['files'] ?? 0} on file · private')),
              ('Chat', KitFacts.text('${ev['chatMessages'] ?? 0} messages · open the deal to read them')),
              ('Delivery', KitFacts.text('${ev['deliveryUpdates'] ?? 0} updates${ev['lastDelivery'] == null ? '' : ' · last: ${codeWords(ev['lastDelivery']['type'])}'}')),
            ]),
          ),
          const SizedBox(height: 12),
          if (d['aiSummary'] == 'DISPUTE_COPILOT' && d['dispute'] != null) ...[
            DisputeCopilot(disputeId: '${d['dispute']['id']}'),
            const SizedBox(height: 12),
          ] else
            const Padding(padding: EdgeInsets.only(bottom: 12), child: KitBanner('No AI summary for this case: Ava summarises cases that have a dispute. Read the evidence above.', icon: Icons.smart_toy_outlined)),
          KitTile(
            title: 'Decision',
            icon: Icons.gavel_outlined,
            help: 'Choose an outcome. Money decisions need a second approver: you cannot approve your own.',
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              if (c['status'] == 'RESOLVED')
                const KitBanner('This case is resolved.', tone: PillTone.good)
              else if (request != null && request['status'] == 'PENDING')
                const KitBanner('Waiting for a second approver. You cannot approve your own money decision.', tone: PillTone.warn)
              else if (request != null && request['status'] == 'APPROVED')
                KitBanner('Approved by a second admin. Carry it out now.', tone: PillTone.good, action: FilledButton(
                  key: const Key('carryOut'),
                  onPressed: () async { if (await runAdminAction(context, ref, 'approval.execute', {'id': request!['id']})) { refresh(); ref.invalidate(viewProvider(vk('myApprovals'))); } },
                  child: const Text('Carry out')))
              else if (decisions.isEmpty)
                Text(s?.can('refund.issue') == true || s?.can('dispute.decide') == true
                    ? 'No money decision is possible on this deal now. Use the deal page or Problems to fix.'
                    : 'Your role cannot make money decisions. Ask Finance or Disputes.', style: const TextStyle(fontSize: 13, color: kitMuted))
              else ...[
                Wrap(spacing: 8, runSpacing: 8, children: [
                  for (final x in decisions)
                    ChoiceChip(key: Key('decide-${x['decision']}'), label: Text('${x['label']}'), selected: picked.value == x['decision'], onSelected: (_) => picked.value = '${x['decision']}'),
                ]),
                if (picked.value == 'SPLIT') Padding(padding: const EdgeInsets.only(top: 10), child: Row(children: [
                  const Text('Seller’s share', style: TextStyle(fontSize: 13)),
                  Expanded(child: Slider(value: split.value.toDouble(), min: 10, max: 90, divisions: 8, label: '${split.value}%', onChanged: (v) => split.value = v.round())),
                  Text('${split.value}% to the seller', style: const TextStyle(fontSize: 13, fontWeight: FontWeight.w600)),
                ])),
                if (chosen != null) Padding(padding: const EdgeInsets.only(top: 12), child: FilledButton(
                  key: const Key('askSecondApprover'),
                  onPressed: () async {
                    await runAdminAction(context, ref, 'waCase.decide', {
                      'caseId': c['id'], 'agreementId': deal?['id'], 'action': chosen['action'], 'decision': chosen['decision'],
                      if (d['dispute'] != null && chosen['action'] == 'dispute.decide') 'disputeId': d['dispute']['id'],
                      if (chosen['decision'] == 'SPLIT') 'splitPercentToSeller': split.value,
                    }, sensitive: true, confirmText: '${chosen['label']}? A second admin must approve before any money moves.');
                    ref.invalidate(viewProvider(vk('myApprovals')));
                  },
                  child: const Text('Send for second approval'),
                )),
              ],
              if (c['status'] == 'OPEN' && s?.can('risk.manage') == true) Padding(padding: const EdgeInsets.only(top: 12), child: OutlinedButton(
                onPressed: () async { if (await runAdminAction(context, ref, 'exception.update', {'id': c['id'], 'status': 'IN_PROGRESS'})) refresh(); },
                child: const Text('Take this case'))),
            ]),
          ),
        ]);
      }),
    );
  }
}

/// Emergency switches for WhatsApp selling. Each works alone; only a super admin may change one, with a reason.
class EmergencySwitchesPage extends ConsumerWidget {
  const EmergencySwitchesPage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => PageScaffold(
        title: 'Emergency switches',
        subtitle: 'Each switch works alone. Turning one off never stops order tracking, and never deletes money records.',
        child: AdminView(view: 'opsSwitches', builder: (context, d, refresh) {
          final rows = [for (final r in d['rows'] as List? ?? []) Map<String, dynamic>.from(r)];
          final canChange = d['canChange'] == true;
          return ListView(padding: const EdgeInsets.only(bottom: 24), children: [
            if (!canChange) const Padding(padding: EdgeInsets.only(bottom: 12), child: KitBanner('Only a super admin can change these switches.', tone: PillTone.info)),
            for (final r in rows)
              KitAction(
                title: '${r['label']} · ${r['enabled'] == true ? 'On' : 'Off'}',
                text: '${r['off']}${r['updatedAt'] == null ? '' : '\nLast changed ${when(r['updatedAt'] as String?)}${r['updatedByName'] == null ? '' : ' by ${r['updatedByName']}'}${r['reason'] == null ? '' : ': ${r['reason']}'}'}',
                control: Switch(
                  key: Key('switch-${r['key']}'),
                  value: r['enabled'] == true,
                  onChanged: !canChange ? null : (on) async {
                    if (await runAdminAction(context, ref, 'opsSwitch.set', {'key': r['key'], 'enabled': on}, sensitive: true,
                        confirmText: on ? 'Turn ${r['label']} back on?' : 'Turn ${r['label']} off?')) refresh();
                  },
                ),
              ),
            const SizedBox(height: 4),
            const KitBanner('When to use: unauthorised money movement, one seller’s data shown to another, a forged payment accepted, or a repeat charge. Turn off what is affected, keep the evidence, and call finance and compliance.', tone: PillTone.bad),
          ]);
        }),
      );
}
