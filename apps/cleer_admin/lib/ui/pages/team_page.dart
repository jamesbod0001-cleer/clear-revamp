import 'dart:convert';

import 'package:cleer_admin/data/admin_api.dart';
import 'package:cleer_admin/ui/widgets/common.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

const _roles = ['SUPPORT_AGENT', 'RISK_ANALYST', 'FINANCE_OPS', 'SUPERVISOR', 'SUPER_ADMIN'];
const _skills = ['Disputes', 'Payouts', 'General', 'Fraud', 'KYC/CAC', 'Refunds', 'Escalations'];
const _limits = [0, 500000, 1000000, 5000000];
const _perms = ['support.reply', 'account.actions', 'kyc.review', 'dispute.decide', 'refund.issue', 'payout.retry', 'risk.manage', 'delivery.manage', 'data.export', 'pii.reveal'];

/// People (roles, skills, refund limits, suspend/deactivate), approvals (four-eyes), audit log, insider-risk.
class TeamPage extends HookConsumerWidget {
  const TeamPage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tab = useState(0);
    final s = ref.watch(sessionProvider).value;
    return PageScaffold(
      title: 'Team',
      actions: [
        if (s?.can('team.manage') == true) Padding(padding: const EdgeInsets.only(right: 12), child: FilledButton.icon(onPressed: () => _invite(context, ref), icon: const Icon(Icons.person_add_alt), label: const Text('Invite'))),
        SegmentedButton<int>(segments: const [ButtonSegment(value: 0, label: Text('People')), ButtonSegment(value: 1, label: Text('Approvals')), ButtonSegment(value: 2, label: Text('Audit log')), ButtonSegment(value: 3, label: Text('Insider risk'))], selected: {tab.value}, onSelectionChanged: (v) => tab.value = v.first),
      ],
      child: switch (tab.value) {
        0 => ViewBuilder(view: 'team', builder: (context, d, refresh) {
            final staff = List<Map>.from(d['staff']);
            return ListView(children: [for (final p in staff) Padding(padding: const EdgeInsets.only(bottom: 10), child: _StaffCard(p: p, me: s!, refresh: refresh))]);
          }),
        1 => ViewBuilder(view: 'team', builder: (context, d, refresh) {
            final ap = List<Map>.from(d['approvals']);
            return ListView(children: [
              _MyApprovals(onDone: refresh),
              const SizedBox(height: 12),
              Text('Waiting for a second admin', style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 6),
              if (ap.isEmpty) const Text('Nothing pending. Role, limit, permission and export changes need a second admin.'),
              for (final a in ap) Card(child: ListTile(
                title: Text('${a['action']} · requested by ${a['requestedByName']}'),
                subtitle: Text('${a['reason'] ?? ''} · ${when(a['createdAt'])} · expires ${when(a['expiresAt'])}\n${a['payload']}'),
                isThreeLine: true,
                trailing: a['requestedById'] == s?.id ? const Pill('Yours — another admin must approve') : Wrap(spacing: 6, children: [
                  OutlinedButton(onPressed: () async { if (await runAdminAction(context, ref, 'approval.decide', {'id': a['id'], 'approve': false}, sensitive: true, confirmText: 'Reject request?')) refresh(); }, child: const Text('Reject')),
                  FilledButton(onPressed: () async { if (await runAdminAction(context, ref, 'approval.decide', {'id': a['id'], 'approve': true}, sensitive: true, confirmText: 'Approve? The requester can then run it once.')) refresh(); }, child: const Text('Approve')),
                ]),
              )),
            ]);
          }),
        2 => ViewBuilder(view: 'audit', builder: (context, d, _) {
            final rows = List<Map>.from(d)..sort((a, b) => '${b['createdAt']}'.compareTo('${a['createdAt']}'));
            return Card(child: ListView.separated(itemCount: rows.length, separatorBuilder: (_, __) => const Divider(height: 1), itemBuilder: (_, i) {
              final l = rows[i];
              return ListTile(dense: true, leading: l['sensitive'] == true ? const Icon(Icons.priority_high, color: Color(0xFF9F1B1D), size: 18) : const SizedBox(width: 18),
                  title: Text('${l['actorName']} · ${l['action']}'), subtitle: Text('${l['targetType'] ?? ''} ${l['targetId'] ?? ''} · ${l['reason'] ?? ''}'), trailing: Text(when(l['createdAt'])));
            }));
          }),
        _ => ViewBuilder(view: 'insiderRisk', builder: (context, d, _) {
            final rows = List<Map>.from(d);
            return Card(child: ListView(children: [
              const ListTile(title: Text('Last 7 days · score = sensitive actions ×3 + data reveals ×4 + off-shift actions ×6')),
              for (final r in rows) ListTile(
                title: Text('${r['name']} · ${r['role']}'),
                subtitle: Text('${r['sensitive']} sensitive · ${r['reveals']} reveals · ${r['offShift']} off-shift'),
                trailing: SizedBox(width: 160, child: Row(children: [
                  Expanded(child: LinearProgressIndicator(value: (r['score'] as num) / 100, color: (r['score'] as num) >= 70 ? const Color(0xFF9F1B1D) : (r['score'] as num) >= 40 ? const Color(0xFFB86E00) : const Color(0xFF3B935C))),
                  const SizedBox(width: 8), Text('${r['score']}'),
                ])),
              ),
            ]));
          }),
      },
    );
  }
}

class _StaffCard extends ConsumerWidget {
  const _StaffCard({required this.p, required this.me, required this.refresh});
  final Map p;
  final StaffSession me;
  final VoidCallback refresh;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final self = p['id'] == me.id;
    final skills = Set<String>.from(p['skills'] ?? []);
    Future<void> act(String a, Map<String, dynamic> payload, {bool sensitive = true, String? confirm}) async { if (await runAdminAction(context, ref, a, {'staffId': p['id'], ...payload}, sensitive: sensitive, confirmText: confirm)) refresh(); }
    return Section(
      title: '${p['name']} · ${p['email']}',
      trailing: Wrap(spacing: 6, children: [Pill('${p['presence'] ?? 'OFFLINE'}'), Pill('${p['status']}', tone: toneFor(p['status']))]),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(children: [
          const SizedBox(width: 110, child: Text('Role')),
          DropdownButton<String>(value: p['role'], items: [for (final r in _roles) DropdownMenuItem(value: r, child: Text(r))],
              onChanged: self || !me.can('role.change') ? null : (v) => act('staff.role.change', {'role': v}, confirm: 'Change role to $v? Needs a second admin.')),
        ]),
        Row(children: [
          const SizedBox(width: 110, child: Text('Refund limit')),
          Wrap(spacing: 6, children: [for (final l in _limits) ChoiceChip(label: Text(naira(l)), selected: (p['refundLimit'] ?? 0) == l, onSelected: self ? null : (_) => act('staff.update', {'refundLimit': l}, sensitive: false))]),
        ]),
        const SizedBox(height: 6),
        Wrap(spacing: 6, runSpacing: 6, children: [for (final k in _skills) FilterChip(label: Text(k), selected: skills.contains(k), onSelected: (v) => act('staff.update', {'skills': v ? [...skills, k] : skills.where((x) => x != k).toList()}, sensitive: false))]),
        if (me.can('role.change') && !self) ExpansionTile(tilePadding: EdgeInsets.zero, title: const Text('Permission overrides'), children: [
          Wrap(spacing: 6, runSpacing: 6, children: [for (final perm in _perms) Builder(builder: (_) {
            final o = (p['permissionOverrides'] is Map ? p['permissionOverrides'] as Map : const {})[perm];
            return InputChip(label: Text(perm), selected: o == true, avatar: o == false ? const Icon(Icons.block, size: 16) : null,
                onPressed: () => act('staff.permission.override', {'permission': perm, 'value': o != true}, confirm: '${o == true ? 'Remove' : 'Grant'} $perm? Needs a second admin.'));
          })]),
        ]),
        if (!self) Wrap(spacing: 8, children: [
          if (p['status'] == 'ACTIVE') OutlinedButton(onPressed: () => act('staff.suspend', {'suspend': true}, confirm: 'Suspend ${p['name']}? They are signed out immediately.'), child: const Text('Suspend')),
          if (p['status'] == 'SUSPENDED') OutlinedButton(onPressed: () => act('staff.suspend', {'suspend': false}, confirm: 'Reinstate ${p['name']}?'), child: const Text('Reinstate')),
          if (p['status'] != 'DEACTIVATED') TextButton(style: TextButton.styleFrom(foregroundColor: const Color(0xFF9F1B1D)), onPressed: () => act('staff.deactivate', {}, confirm: 'Deactivate ${p['name']}? Open disputes return to the queue. Needs a second admin.'), child: const Text('Deactivate')),
        ]),
      ]),
    );
  }
}


/// Requests I made: run the approved ones (one-shot), see rejected/pending.
class _MyApprovals extends ConsumerWidget {
  const _MyApprovals({required this.onDone});
  final VoidCallback onDone;
  @override
  Widget build(BuildContext context, WidgetRef ref) => ViewBuilder(view: 'myApprovals', builder: (context, d, refresh) {
        final rows = List<Map>.from(d);
        if (rows.isEmpty) return const SizedBox.shrink();
        return Section(title: 'My requests', child: Column(children: [
          for (final a in rows) ListTile(
            dense: true, contentPadding: EdgeInsets.zero,
            title: Text('${a['action']}'), subtitle: Text('${a['reason'] ?? ''} · ${when(a['createdAt'])}'),
            trailing: a['status'] == 'APPROVED'
                ? FilledButton(onPressed: () async {
                    final payload = Map<String, dynamic>.from(a['payload'] is String ? jsonDecode(a['payload']) : a['payload']);
                    if (await runAdminAction(context, ref, a['action'], {...payload, 'approvalId': a['id']}, sensitive: true, confirmText: 'Run approved action?')) { refresh(); onDone(); }
                  }, child: const Text('Run'))
                : Pill('${a['status']}', tone: toneFor(a['status'])),
          ),
        ]));
      });
}

Future<void> _invite(BuildContext context, WidgetRef ref) async {
  final name = TextEditingController(), email = TextEditingController(), phone = TextEditingController(text: '+234');
  String role = 'SUPPORT_AGENT';
  final ok = await showDialog<bool>(context: context, builder: (d) => StatefulBuilder(builder: (d, set) => AlertDialog(
        title: const Text('Invite a team member'),
        content: SizedBox(width: 420, child: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: name, decoration: const InputDecoration(labelText: 'Full name')),
          TextField(controller: email, decoration: const InputDecoration(labelText: 'Work email')),
          TextField(controller: phone, decoration: const InputDecoration(labelText: 'Phone (+234…)')),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(value: role, items: [for (final r in _roles) DropdownMenuItem(value: r, child: Text(r))], onChanged: (v) => set(() => role = v!), decoration: const InputDecoration(labelText: 'Role')),
          const SizedBox(height: 8),
          const Text('They get an email with a temporary password and must set up an authenticator app on first sign-in.'),
        ])),
        actions: [TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Send invite'))],
      )));
  if (ok == true && context.mounted) {
    await runAdminAction(context, ref, 'staff.invite', {'name': name.text.trim(), 'email': email.text.trim(), 'phone': phone.text.replaceAll(' ', ''), 'role': role}, sensitive: true, confirmText: 'Invite ${name.text.trim()} as $role?');
    ref.invalidate(viewProvider(vk('team')));
  }
}
