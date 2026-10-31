import 'package:cleer_admin/l10n/tr.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'dart:convert';

import 'package:cleer_admin/data/admin_api.dart';
import 'package:cleer_admin/ui/widgets/common.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

final _roles = ['SUPPORT_AGENT', 'RISK_ANALYST', 'FINANCE_OPS', 'SUPERVISOR', 'SUPER_ADMIN'];
final _skills = [tr.disputes, tr.payouts, tr.general, tr.fraud, tr.kycCac, tr.refunds, tr.escalations];
final _limits = [0, 500000, 1000000, 5000000];
final _perms = ['support.reply', 'account.actions', 'kyc.review', 'dispute.decide', 'refund.issue', 'payout.retry', 'risk.manage', 'delivery.manage', 'data.export', 'pii.reveal'];

/// People (roles, skills, refund limits, suspend/deactivate), approvals (four-eyes), audit log, insider-risk.
class TeamPage extends HookConsumerWidget {
  TeamPage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tab = useState(0);
    final s = ref.watch(sessionProvider).value;
    return PageScaffold(
      title: tr.team,
      actions: [
        if (s?.can('team.manage') == true) Padding(padding: EdgeInsets.only(right: 12), child: FilledButton.icon(onPressed: () => _invite(context, ref), icon: Icon(Icons.person_add_alt), label: Text(tr.invite))),
        SegmentedButton<int>(segments: [ButtonSegment(value: 0, label: Text(tr.people)), ButtonSegment(value: 1, label: Text(tr.approvals)), ButtonSegment(value: 2, label: Text(tr.auditLog)), ButtonSegment(value: 3, label: Text(tr.insiderRisk))], selected: {tab.value}, onSelectionChanged: (v) => tab.value = v.first),
      ],
      child: switch (tab.value) {
        0 => AdminView(view: 'team', builder: (context, d, refresh) {
            final staff = List<Map>.from(d['staff']);
            return ListView(children: [for (final p in staff) Padding(padding: const EdgeInsets.only(bottom: 10), child: _StaffCard(p: p, me: s!, refresh: refresh))]);
          }),
        1 => AdminView(view: 'team', builder: (context, d, refresh) {
            final ap = List<Map>.from(d['approvals']);
            return ListView(children: [
              _MyApprovals(onDone: refresh),
              const SizedBox(height: 12),
              Text(tr.waitingForASecondAdmin, style: Theme.of(context).textTheme.titleSmall),
              const SizedBox(height: 6),
              if (ap.isEmpty) Text(tr.nothingPendingRoleLimitPermissionAnd),
              for (final a in ap) Card(child: ListTile(
                title: Text(tr.requestedBy('${a['action']}', '${a['requestedByName']}')),
                subtitle: Text(tr.expires('${a['reason'] ?? ''}', '${when(a['createdAt'])}', '${when(a['expiresAt'])}', '${a['payload']}')),
                isThreeLine: true,
                trailing: a['requestedById'] == s?.id ? Pill(tr.yoursAnotherAdminMustApprove) : Wrap(spacing: 6, children: [
                  OutlinedButton(onPressed: () async { if (await runAdminAction(context, ref, 'approval.decide', {'id': a['id'], 'approve': false}, sensitive: true, confirmText: tr.rejectRequest)) refresh(); }, child: Text(tr.reject)),
                  FilledButton(onPressed: () async { if (await runAdminAction(context, ref, 'approval.decide', {'id': a['id'], 'approve': true}, sensitive: true, confirmText: tr.approveTheRequesterCanThenRun)) refresh(); }, child: Text(tr.approve)),
                ]),
              )),
            ]);
          }),
        2 => AdminView(view: 'audit', builder: (context, d, _) {
            final rows = List<Map>.from(d)..sort((a, b) => '${b['createdAt']}'.compareTo('${a['createdAt']}'));
            return Card(child: ListView.separated(itemCount: rows.length, separatorBuilder: (_, __) => const Divider(height: 1), itemBuilder: (_, i) {
              final l = rows[i];
              return ListTile(dense: true, leading: l['sensitive'] == true ? const Icon(Icons.priority_high, color: AppColors.error, size: 18) : const SizedBox(width: 18),
                  title: Text('${l['actorName']} · ${l['action']}'), subtitle: Text('${l['targetType'] ?? ''} ${l['targetId'] ?? ''} · ${l['reason'] ?? ''}'), trailing: Text(when(l['createdAt'])));
            }));
          }),
        _ => AdminView(view: 'insiderRisk', builder: (context, d, _) {
            final rows = List<Map>.from(d);
            return Card(child: ListView(children: [
              ListTile(title: Text(tr.last7DaysScoreSensitiveActions)),
              for (final r in rows) ListTile(
                title: Text('${r['name']} · ${r['role']}'),
                subtitle: Text(tr.sensitiveRevealsOffShift('${r['sensitive']}', '${r['reveals']}', '${r['offShift']}')),
                trailing: SizedBox(width: 160, child: Row(children: [
                  Expanded(child: LinearProgressIndicator(value: (r['score'] as num) / 100, color: (r['score'] as num) >= 70 ? AppColors.error : (r['score'] as num) >= 40 ? AppColors.amberStrong : AppColors.green700)),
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
          SizedBox(width: 110, child: Text(tr.role)),
          DropdownButton<String>(value: p['role'], items: [for (final r in _roles) DropdownMenuItem(value: r, child: Text(r))],
              onChanged: self || !me.can('role.change') ? null : (v) => act('staff.role.change', {'role': v}, confirm: tr.changeRoleToNeedsASecond('${v}'))),
        ]),
        Row(children: [
          SizedBox(width: 110, child: Text(tr.refundLimit)),
          Wrap(spacing: 6, children: [for (final l in _limits) ChoiceChip(label: Text(naira(l)), selected: (p['refundLimit'] ?? 0) == l, onSelected: self ? null : (_) => act('staff.update', {'refundLimit': l}, sensitive: false))]),
        ]),
        const SizedBox(height: 6),
        Wrap(spacing: 6, runSpacing: 6, children: [for (final k in _skills) FilterChip(label: Text(k), selected: skills.contains(k), onSelected: (v) => act('staff.update', {'skills': v ? [...skills, k] : skills.where((x) => x != k).toList()}, sensitive: false))]),
        if (me.can('role.change') && !self) ExpansionTile(tilePadding: EdgeInsets.zero, title: Text(tr.permissionOverrides), children: [
          Wrap(spacing: 6, runSpacing: 6, children: [for (final perm in _perms) Builder(builder: (_) {
            final o = (p['permissionOverrides'] is Map ? p['permissionOverrides'] as Map : const {})[perm];
            return InputChip(label: Text(perm), selected: o == true, avatar: o == false ? const Icon(Icons.block, size: 16) : null,
                onPressed: () => act('staff.permission.override', {'permission': perm, 'value': o != true}, confirm: tr.needsASecondAdmin('${o == true ? tr.remove : tr.grant}', '${perm}')));
          })]),
        ]),
        if (!self) Wrap(spacing: 8, children: [
          if (p['status'] == 'ACTIVE') OutlinedButton(onPressed: () => act('staff.suspend', {'suspend': true}, confirm: tr.suspendTheyAreSignedOutImmediately('${p['name']}')), child: Text(tr.suspend)),
          if (p['status'] == 'SUSPENDED') OutlinedButton(onPressed: () => act('staff.suspend', {'suspend': false}, confirm: tr.reinstateb1cab('${p['name']}')), child: Text(tr.reinstate)),
          if (p['status'] != 'DEACTIVATED') TextButton(style: TextButton.styleFrom(foregroundColor: AppColors.error), onPressed: () => act('staff.deactivate', {}, confirm: tr.deactivateOpenDisputesReturnToThe('${p['name']}')), child: Text(tr.deactivate)),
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
  Widget build(BuildContext context, WidgetRef ref) => AdminView(view: 'myApprovals', builder: (context, d, refresh) {
        final rows = List<Map>.from(d);
        if (rows.isEmpty) return const SizedBox.shrink();
        return Section(title: tr.myRequests, child: Column(children: [
          for (final a in rows) ListTile(
            dense: true, contentPadding: EdgeInsets.zero,
            title: Text('${a['action']}'), subtitle: Text('${a['reason'] ?? ''} · ${when(a['createdAt'])}'),
            trailing: a['status'] == 'APPROVED'
                ? FilledButton(onPressed: () async {
                    final payload = Map<String, dynamic>.from(a['payload'] is String ? jsonDecode(a['payload']) : a['payload']);
                    if (await runAdminAction(context, ref, a['action'], {...payload, 'approvalId': a['id']}, sensitive: true, confirmText: tr.runApprovedAction)) { refresh(); onDone(); }
                  }, child: Text(tr.run))
                : Pill('${a['status']}', tone: toneFor(a['status'])),
          ),
        ]));
      });
}

Future<void> _invite(BuildContext context, WidgetRef ref) async {
  final name = TextEditingController(), email = TextEditingController(), phone = TextEditingController(text: '+234');
  String role = 'SUPPORT_AGENT';
  final ok = await showDialog<bool>(context: context, builder: (d) => StatefulBuilder(builder: (d, set) => AlertDialog(
        title: Text(tr.inviteATeamMember),
        content: SizedBox(width: 420, child: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: name, decoration: InputDecoration(labelText: tr.fullName)),
          TextField(controller: email, decoration: InputDecoration(labelText: tr.workEmail)),
          TextField(controller: phone, decoration: InputDecoration(labelText: tr.phone234)),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(value: role, items: [for (final r in _roles) DropdownMenuItem(value: r, child: Text(r))], onChanged: (v) => set(() => role = v!), decoration: InputDecoration(labelText: tr.role)),
          const SizedBox(height: 8),
          Text(tr.theyGetAnEmailWithA),
        ])),
        actions: [TextButton(onPressed: () => Navigator.pop(d, false), child: Text(tr.cancel)), FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(tr.sendInvite))],
      )));
  if (ok == true && context.mounted) {
    await runAdminAction(context, ref, 'staff.invite', {'name': name.text.trim(), 'email': email.text.trim(), 'phone': phone.text.replaceAll(' ', ''), 'role': role}, sensitive: true, confirmText: tr.inviteAs('${name.text.trim()}', '${role}'));
    ref.invalidate(viewProvider(vk('team')));
  }
}
