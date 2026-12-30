import 'dart:convert';

import 'package:cleer_admin/data/admin_api.dart';
import 'package:cleer_admin/data/staff_rules.dart';
import 'package:cleer_admin/l10n/tr.dart';
import 'package:cleer_admin/ui/widgets/common.dart';
import 'package:cleer_admin/ui/widgets/kit.dart';
import 'package:cleer_admin/ui/widgets/labels.dart';
import 'package:cleer_admin/ui/widgets/my_requests.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

final _roles = ['SUPPORT_AGENT', 'RISK_ANALYST', 'FINANCE_OPS', 'SUPERVISOR', 'SUPER_ADMIN'];
final _skills = [tr.disputes, tr.payouts, tr.general, tr.fraud, tr.kycCac, tr.refunds, tr.escalations];
final _limits = [0, 500000, 1000000, 5000000];
/// Zones staff commonly work from. Shifts are read in the staff member's own zone (daylight saving included).
const _zones = {'Africa/Lagos': 'Lagos (WAT)', 'Europe/London': 'London', 'America/New_York': 'US Eastern', 'America/Chicago': 'US Central', 'America/Denver': 'US Mountain', 'America/Los_Angeles': 'US Pacific'};
final _perms = ['customers.read', 'account.access', 'support.reply', 'account.actions', 'kyc.review', 'dispute.decide', 'refund.issue', 'payout.retry', 'risk.manage', 'delivery.manage', 'data.export', 'pii.reveal'];

const _gap = SizedBox(height: 12);

// Plain words for codes that have no entry in labels.dart.
const _presenceWords = {'ONLINE': 'Online now', 'AWAY': 'Away', 'OFFLINE': 'Offline'};
const _staffStatusWords = {'ACTIVE': 'Active', 'SUSPENDED': 'Suspended', 'DEACTIVATED': 'Deactivated'};
const _targetWords = {
  'User': 'Customer', 'StaffMember': 'Staff member', 'Agreement': 'Deal', 'ApprovalRequest': 'Approval request', 'Dispute': 'Dispute',
  'IdentityVerification': 'ID check', 'BusinessVerification': 'Business check', 'ExceptionCase': 'Exception', 'Payout': 'Payout', 'Refund': 'Refund',
  'Transaction': 'Payment', 'Shipment': 'Delivery', 'SupportThread': 'Support case', 'Storefront': 'Store', 'StaffSecurityPolicy': 'Security rules', 'StaffAccessGrant': 'Temporary access',
};
const _extraActions = {'copilot.dispute': 'Asked Ava about a dispute'};

String _presence(Object? code) => _presenceWords['${code ?? 'OFFLINE'}'] ?? codeWords(code);
String _staffStatus(Object? code) => _staffStatusWords['$code'] ?? codeWords(code);

/// An audit action in plain words. Handles "attempt:x" (a sensitive action was started; a second row follows when it
/// went through), "denied:x" (tried and was stopped) and "approval.request:x".
String _did(Object? code) {
  final c = '${code ?? ''}';
  if (c.startsWith('attempt:')) return 'Started: ${_did(c.substring(8))}';
  if (c.startsWith('denied:')) return 'Tried, not allowed: ${_did(c.substring(7))}';
  if (c.startsWith('approval.request:')) return 'Asked for approval: ${_did(c.substring(17))}';
  return _extraActions[c] ?? actionName(c);
}

String _shortId(Object? id) {
  final s = '${id ?? ''}';
  return s.length > 10 ? '${s.substring(0, 8)}…' : s;
}

/// What a waiting request would change, as short lines. Reads the stored details; never shows them raw.
List<String> _requestDetails(Map a, Map<String, String> staffNames) {
  dynamic p;
  try {
    final raw = a['payload'];
    p = raw is String ? jsonDecode(raw) : raw;
  } catch (_) {}
  if (p is! Map) return const [];
  final out = <String>[];
  for (final e in p.entries) {
    final k = '${e.key}', v = e.value;
    if (k == 'value' && v == null) out.add('Change: follow the role again');
    if (v == null || v is Map) continue;
    switch (k) {
      case 'staffId': out.add('Staff member: ${staffNames['$v'] ?? _shortId(v)}');
      case 'userId': out.add('Customer ID: $v');
      case 'role': out.add('New role: ${roleName(v)}');
      case 'permission': out.add('Permission: ${permissionName(v)}');
      case 'value': out.add(v == true ? 'Change: give it' : 'Change: take it away');
      case 'minutes': out.add('For $v minutes');
      case 'suspend': out.add(v == true ? 'Suspend' : 'Reinstate');
      case 'amount' || 'refundLimit' when v is num: out.add('${codeWords(k)}: ${naira(v)}');
      case 'id': out.add('Reference: ${_shortId(v)}');
      default: out.add('${codeWords(k)}: ${v is List ? v.join(', ') : v is bool ? (v ? 'Yes' : 'No') : v}');
    }
  }
  return out;
}

/// People (roles, skills, refund limits, suspend/deactivate), approvals (four-eyes), audit log, insider-risk.
class TeamPage extends HookConsumerWidget {
  TeamPage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final tab = useState(0);
    final picked = useState<String?>(null);
    final s = ref.watch(sessionProvider).value;
    // Number waiting, shown on the Approvals tab. Reads the same data the People and Approvals tabs load.
    final teamView = ref.watch(viewProvider(vk('team')));
    final waiting = teamView.maybeWhen(data: (d) => (d['approvals'] as List?)?.length ?? 0, orElse: () => 0);
    // The roles this person may invite someone as, from the server (the same rules it checks on the invite).
    final inviteRoles = teamView.maybeWhen(data: (d) => roleChoices(_roles, [for (final r in d['inviteRoles'] as List? ?? const []) '$r']), orElse: () => const <String>[]);
    return PageScaffold(
      title: tr.team,
      subtitle: 'Who works here and what each person may do, changes waiting for a second admin, and a record of what staff did.',
      actions: [
        if (s?.can('team.manage') == true && inviteRoles.isNotEmpty) FilledButton.icon(key: const Key('inviteSomeone'), onPressed: () => _invite(context, ref, inviteRoles), icon: const Icon(Icons.person_add_alt, size: 18), label: Text(tr.inviteSomeone)),
        KitSwitch<int>(options: const {0: 'People', 1: 'Approvals', 2: 'Roles & permissions', 3: 'Activity log', 4: 'Unusual activity'}, counts: {1: waiting}, value: tab.value, onChanged: (v) => tab.value = v),
      ],
      child: switch (tab.value) {
        0 => AdminView(view: 'team', builder: (context, d, refresh) => _People(staff: List<Map>.from(d['staff']), me: s!, refresh: refresh, picked: picked)),
        1 => AdminView(view: 'team', builder: (context, d, refresh) => _Approvals(
            approvals: List<Map>.from(d['approvals']), staffNames: {for (final p in List<Map>.from(d['staff'] ?? const [])) '${p['id']}': '${p['name']}'}, me: s, refresh: refresh)),
        2 => AdminView(view: 'team', builder: (context, d, _) => RolesMatrix(roles: Map<String, dynamic>.from(d['roles'] ?? {}), secondAdmin: List<String>.from(d['secondAdmin'] ?? const []))),
        3 => AdminView(view: 'audit', builder: (context, d, _) => _ActivityLog(rows: List<Map>.from(d)..sort((a, b) => '${b['createdAt']}'.compareTo('${a['createdAt']}')))),
        _ => AdminView(view: 'insiderRisk', builder: (context, d, _) => _UnusualActivity(rows: List<Map>.from(d))),
      },
    );
  }
}

class _People extends StatelessWidget {
  const _People({required this.staff, required this.me, required this.refresh, required this.picked});
  final List<Map> staff;
  final StaffSession me;
  final VoidCallback refresh;
  final ValueNotifier<String?> picked;
  @override
  Widget build(BuildContext context) {
    final wide = MediaQuery.sizeOf(context).width >= 1000;
    int count(bool Function(Map) f) => staff.where(f).length;
    Map? chosen;
    for (final p in staff) {
      if (p['id'] == picked.value) chosen = p;
    }
    if (chosen == null && wide && staff.isNotEmpty) chosen = staff.first;

    final stats = KitRow(perRow: 4, children: [
      KitStat(label: 'Staff', value: '${staff.length}', hint: 'Everyone with a login', icon: Icons.groups_outlined),
      KitStat(label: 'Online now', value: '${count((p) => p['presence'] == 'ONLINE')}', hint: 'Signed in and working', icon: Icons.circle, tone: PillTone.good),
      KitStat(label: 'Suspended', value: '${count((p) => p['status'] == 'SUSPENDED')}', hint: 'Blocked until reinstated', icon: Icons.pause_circle_outline, tone: count((p) => p['status'] == 'SUSPENDED') > 0 ? PillTone.warn : PillTone.neutral),
      KitStat(label: 'Deactivated', value: '${count((p) => p['status'] == 'DEACTIVATED')}', hint: 'No longer on the team', icon: Icons.person_off_outlined),
    ]);

    final list = KitTile(
      icon: Icons.badge_outlined,
      title: 'Everyone on the team',
      help: 'Choose a person to see their details and change what they can do.',
      child: KitTable(
        columns: const ['Name', 'Role', 'Status'], flex: const [5, 3, 3],
        empty: 'No staff yet. Use “Invite someone” to add the first person.',
        rows: [
          for (final p in staff)
            KitTableRow([
              Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                Text('${p['name']}${p['id'] == me.id ? ' (you)' : ''}', maxLines: 1, overflow: TextOverflow.ellipsis,
                    style: TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: p['id'] == chosen?['id'] ? AppColors.secondary : kitInk)),
                Text('${p['email']}', maxLines: 1, overflow: TextOverflow.ellipsis, style: const TextStyle(fontSize: 12.5, color: kitMuted)),
              ]),
              KitTable.cell(roleName(p['role'])),
              Wrap(spacing: 6, runSpacing: 4, children: [
                Pill(_staffStatus(p['status']), tone: toneFor(p['status'])),
                if (p['status'] == 'ACTIVE' && p['presence'] == 'ONLINE') const Pill('Online now', tone: PillTone.info),
              ]),
            ], onTap: () => picked.value = '${p['id']}'),
        ],
      ),
    );

    if (wide) {
      return ListView(padding: const EdgeInsets.only(bottom: 24), children: [
        stats, _gap,
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(flex: 5, child: list),
          const SizedBox(width: 12),
          Expanded(flex: 6, child: chosen == null ? const SizedBox.shrink() : _StaffCard(key: ValueKey(chosen['id']), p: chosen, me: me, refresh: refresh)),
        ]),
      ]);
    }
    if (chosen != null) {
      return ListView(padding: const EdgeInsets.only(bottom: 24), children: [
        Align(alignment: Alignment.centerLeft, child: TextButton.icon(onPressed: () => picked.value = null, icon: const Icon(Icons.arrow_back, size: 18), label: Text(tr.backToEveryone))),
        _StaffCard(key: ValueKey(chosen['id']), p: chosen, me: me, refresh: refresh),
      ]);
    }
    return ListView(padding: const EdgeInsets.only(bottom: 24), children: [stats, _gap, list]);
  }
}

class _StaffCard extends ConsumerWidget {
  const _StaffCard({super.key, required this.p, required this.me, required this.refresh});
  final Map p;
  final StaffSession me;
  final VoidCallback refresh;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final self = p['id'] == me.id;
    // Only what the server says this person may do to them: roles, permissions, and suspending or changing them.
    final grants = StaffGrants.of(p['grants']);
    final manage = grants.manage && !self;
    final skills = Set<String>.from(p['skills'] ?? []);
    final zone = _zones[p['timeZone']] ?? 'Lagos (WAT)';
    Future<void> act(String a, Map<String, dynamic> payload, {bool sensitive = true, String? confirm}) async { if (await runAdminAction(context, ref, a, {'staffId': p['id'], ...payload}, sensitive: sensitive, confirmText: confirm)) refresh(); }
    Future<void> changeShift() async {
      final c = TextEditingController(text: '${p['shift'] ?? '09:00–17:00'}');
      final v = await showDialog<String>(context: context, builder: (d) => AlertDialog(
        title: Text(tr.shiftHours),
        content: TextField(controller: c, autofocus: true, decoration: InputDecoration(helperText: 'Start and end, like 09:00–17:00, in $zone time')),
        actions: [TextButton(onPressed: () => Navigator.pop(d), child: Text(tr.cancel)), FilledButton(onPressed: () => Navigator.pop(d, c.text.trim().replaceAll('-', '–')), child: Text(tr.save))],
      ));
      c.dispose();
      if (v != null && v.isNotEmpty) await act('staff.update', {'shift': v}, sensitive: false);
    }

    Widget pick<T>({required T value, required Map<T, String> items, required ValueChanged<T?>? onChanged}) => Align(
          alignment: Alignment.centerLeft,
          child: DropdownButton<T>(value: value, isDense: true, underline: const SizedBox.shrink(), style: Theme.of(context).textTheme.bodyMedium?.copyWith(fontSize: 13.5, fontWeight: FontWeight.w500, color: kitInk),
              items: [for (final e in items.entries) DropdownMenuItem(value: e.key, child: Text(e.value))], onChanged: onChanged),
        );
    final overrides = permissionOverridesOf(p['permissionOverrides']);
    final narrow = MediaQuery.sizeOf(context).width < 480;

    return KitTile(
      icon: Icons.person_outline, tone: toneFor(p['status']),
      title: '${p['name']}${self ? ' (you)' : ''}',
      help: '${p['email']}',
      trailing: narrow ? null : Wrap(spacing: 6, runSpacing: 4, children: [Pill(_presence(p['presence'])), Pill(_staffStatus(p['status']), tone: toneFor(p['status']))]),
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        if (narrow) Padding(padding: const EdgeInsets.only(bottom: 10), child: Wrap(spacing: 6, runSpacing: 4, children: [Pill(_presence(p['presence'])), Pill(_staffStatus(p['status']), tone: toneFor(p['status']))])),
        if (self) const Padding(padding: EdgeInsets.only(bottom: 10), child: KitBanner('This is your own login. Another admin has to change your role, hours or refund limit.')),
        KitFacts(labelWidth: narrow ? 104 : 160, [
          ('Role', pick<String>(value: p['role'] as String, items: {for (final r in roleChoices(_roles, grants.roles, current: p['role'] as String)) r: roleName(r)},
              onChanged: self || grants.roles.isEmpty ? null : (v) => act('staff.role.change', {'role': v}, confirm: 'Change ${p['name']}’s role to ${roleName(v)}? A second admin must approve.'))),
          ('Time zone', pick<String>(value: _zones.containsKey(p['timeZone']) ? p['timeZone'] as String : 'Africa/Lagos', items: _zones,
              onChanged: !manage ? null : (v) => act('staff.update', {'timeZone': v}, sensitive: false))),
          ('Shift hours', Wrap(crossAxisAlignment: WrapCrossAlignment.center, spacing: 8, children: [
            KitFacts.text('${p['shift'] ?? '09:00–17:00'}'),
            if (manage) TextButton(style: TextButton.styleFrom(visualDensity: VisualDensity.compact, padding: const EdgeInsets.symmetric(horizontal: 8)), onPressed: changeShift, child: Text(tr.change)),
          ])),
          ('Refund limit', Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Wrap(spacing: 6, runSpacing: 6, children: [for (final l in _limits) ChoiceChip(label: Text(l == 0 ? 'No refunds' : naira(l)), selected: (p['refundLimit'] ?? 0) == l, onSelected: !manage ? null : (_) => act('staff.update', {'refundLimit': l}, sensitive: false))]),
            Padding(padding: EdgeInsets.only(top: 4), child: Text(tr.theLargestSingleRefundThisPerson, style: TextStyle(fontSize: 12.5, color: kitMuted))),
          ])),
          ('Handles', Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Wrap(spacing: 6, runSpacing: 6, children: [for (final k in _skills) FilterChip(label: Text(k == tr.kycCac ? 'ID and business checks' : k), selected: skills.contains(k), onSelected: !manage ? null : (v) => act('staff.update', {'skills': v ? [...skills, k] : skills.where((x) => x != k).toList()}, sensitive: false))]),
            Padding(padding: EdgeInsets.only(top: 4), child: Text(tr.theKindsOfWorkThisPerson, style: TextStyle(fontSize: 12.5, color: kitMuted))),
          ])),
        ]),
        if (grants.permissions && !self) ...[
          const KitSub('Extra permissions'),
          Padding(padding: const EdgeInsets.only(bottom: 8), child: Text(
              tr.extraPermissionsExplained,
              style: const TextStyle(fontSize: 12.5, color: kitMuted, height: 1.35))),
          Wrap(spacing: 6, runSpacing: 6, children: [for (final perm in _perms) Builder(builder: (_) {
            final o = overrides[perm], next = nextPermissionOverride(o, canGive: grants.give.contains(perm));
            return Tooltip(message: permissionHelp(perm), child: InputChip(label: Text(permissionName(perm)), selected: o == true, avatar: o == false ? const Icon(Icons.block, size: 16) : null,
                onPressed: () => act('staff.permission.override', {'permission': perm, 'value': next}, confirm: '${permissionOverrideAsk(next, permissionName(perm), '${p['name']}')} A second admin must approve.')));
          })]),
        ],
        if (manage) ...[
          const KitSub('Stop or restore access'),
          if (p['status'] == 'ACTIVE') KitAction(title: 'Suspend', text: 'Signs them out straight away and blocks sign-in until you reinstate them.', button: tr.suspend, danger: true,
              onPressed: () => act('staff.suspend', {'suspend': true}, confirm: tr.suspendTheyAreSignedOutImmediately('${p['name']}'))),
          if (p['status'] == 'SUSPENDED') KitAction(title: 'Reinstate', text: 'Lets them sign in and work again.', button: tr.reinstate,
              onPressed: () => act('staff.suspend', {'suspend': false}, confirm: tr.reinstateb1cab('${p['name']}'))),
          if (p['status'] != 'DEACTIVATED') KitAction(title: 'Deactivate', text: 'For someone who has left. Their open disputes go back to the queue. Needs a second admin.', button: tr.deactivate, danger: true,
              onPressed: () => act('staff.deactivate', {}, confirm: tr.deactivateOpenDisputesReturnToThe('${p['name']}'))),
          if (p['status'] == 'DEACTIVATED') const KitBanner('This person is deactivated and cannot sign in.', tone: PillTone.neutral),
        ],
      ]),
    );
  }
}

class _Approvals extends ConsumerWidget {
  const _Approvals({required this.approvals, required this.staffNames, required this.me, required this.refresh});
  final List<Map> approvals;
  final Map<String, String> staffNames;
  final StaffSession? me;
  final VoidCallback refresh;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final mine = approvals.where((a) => a['requestedById'] == me?.id).length;
    final narrow = MediaQuery.sizeOf(context).width < 480;
    return ListView(padding: const EdgeInsets.only(bottom: 24), children: [
      KitRow(perRow: 3, children: [
        KitStat(label: 'Waiting for approval', value: '${approvals.length}', hint: 'All open requests', icon: Icons.hourglass_empty, tone: approvals.isEmpty ? PillTone.neutral : PillTone.warn),
        KitStat(label: 'Asked by someone else', value: '${approvals.length - mine}', hint: 'You can approve what your own role may do', icon: Icons.how_to_reg_outlined, tone: approvals.length - mine > 0 ? PillTone.warn : PillTone.neutral),
        KitStat(label: 'Asked by you', value: '$mine', hint: 'Another admin must decide', icon: Icons.outbox_outlined),
      ]),
      _gap,
      MyRequests(onDone: refresh),
      KitTile(
        icon: Icons.rule_outlined, tone: approvals.isEmpty ? PillTone.neutral : PillTone.warn,
        title: 'Waiting for a second admin',
        help: 'Sensitive changes, such as roles, permissions, limits and data exports, need two people. One person asks, a different admin approves or rejects. '
            'You can only approve something your own role is allowed to do, so role and permission changes need a super admin. A request expires after 24 hours.',
        child: approvals.isEmpty
            ? const KitEmpty('Nothing is waiting for approval.')
            : Column(children: [
                for (final (i, a) in approvals.indexed)
                  Container(
                    margin: EdgeInsets.only(top: i == 0 ? 0 : 10),
                    padding: const EdgeInsets.fromLTRB(14, 12, 14, 12),
                    decoration: BoxDecoration(border: Border.all(color: kitLine), borderRadius: BorderRadius.circular(10)),
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Expanded(child: Text(actionName(a['action']), style: const TextStyle(fontSize: 14.5, fontWeight: FontWeight.w600, color: kitInk))),
                        const SizedBox(width: 8),
                        const Pill('Waiting', tone: PillTone.warn),
                      ]),
                      const SizedBox(height: 6),
                      KitFacts(labelWidth: narrow ? 96 : 160, [
                        ('Asked by', KitFacts.text('${a['requestedByName'] ?? '—'}${a['requestedById'] == me?.id ? ' (you)' : ''}')),
                        ('Why', KitFacts.text('${a['reason'] ?? ''}'.isEmpty ? 'No reason given' : '${a['reason']}')),
                        if (_requestDetails(a, staffNames).isNotEmpty) ('What changes', KitFacts.text(_requestDetails(a, staffNames).join('\n'))),
                        ('Asked', KitFacts.text(when(a['createdAt']))),
                        ('Expires', KitFacts.text(when(a['expiresAt']))),
                      ]),
                      const SizedBox(height: 8),
                      if (a['requestedById'] == me?.id)
                        const KitBanner('You asked for this, so you cannot approve it. Another admin must decide.', tone: PillTone.neutral)
                      else
                        Wrap(spacing: 8, runSpacing: 8, children: [
                          FilledButton(onPressed: () async { if (await runAdminAction(context, ref, 'approval.decide', {'id': a['id'], 'approve': true}, sensitive: true, confirmText: 'Approve this request? The person who asked can then carry it out once.')) refresh(); }, child: Text(tr.approve)),
                          OutlinedButton(style: OutlinedButton.styleFrom(foregroundColor: AppColors.error, side: const BorderSide(color: AppColors.redBorder)),
                              onPressed: () async { if (await runAdminAction(context, ref, 'approval.decide', {'id': a['id'], 'approve': false}, sensitive: true, confirmText: 'Reject this request?')) refresh(); }, child: Text(tr.reject)),
                        ]),
                    ]),
                  ),
              ]),
      ),
    ]);
  }
}

class _ActivityLog extends StatelessWidget {
  const _ActivityLog({required this.rows});
  final List<Map> rows;
  @override
  Widget build(BuildContext context) {
    final sensitive = rows.where((l) => l['sensitive'] == true).length;
    final stopped = rows.where((l) => isRefusedAction(l['action'])).length;
    return ListView(padding: const EdgeInsets.only(bottom: 24), children: [
      KitRow(perRow: 3, children: [
        KitStat(label: 'Entries shown', value: '${rows.length}', hint: 'The newest 300, newest first', icon: Icons.list_alt_outlined),
        KitStat(label: 'Sensitive actions', value: '$sensitive', hint: 'Money, access or personal details', icon: Icons.priority_high, tone: sensitive > 0 ? PillTone.warn : PillTone.neutral),
        KitStat(label: 'Stopped attempts', value: '$stopped', hint: 'Tried without permission', icon: Icons.block, tone: stopped > 0 ? PillTone.bad : PillTone.neutral),
      ]),
      _gap,
      KitTile(
        icon: Icons.history, title: 'What staff did',
        help: 'Every action a staff member takes is recorded here, newest first. A sensitive action is written down when it starts and again when it goes through; one that was refused is marked “Stopped”.',
        child: KitTable(
          columns: const ['When', 'Who', 'What they did', 'About', 'Reason given'], flex: const [2, 3, 5, 3, 5],
          empty: 'Nothing has been recorded yet.',
          rows: [
            for (final l in rows)
              KitTableRow([
                KitTable.cell(when(l['createdAt']), muted: true),
                KitTable.cell('${l['actorName'] ?? '—'}', strong: true),
                Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  Text(_did(l['action']), style: const TextStyle(fontSize: 13.5, color: kitInk)),
                  if (isRefusedAction(l['action'])) const Pill('Stopped', tone: PillTone.bad) else if (l['sensitive'] == true) const Pill('Sensitive', tone: PillTone.warn),
                ]),
                l['targetType'] == null && l['targetId'] == null
                    ? KitTable.cell('—', muted: true)
                    : Column(crossAxisAlignment: CrossAxisAlignment.start, mainAxisSize: MainAxisSize.min, children: [
                        if (l['targetType'] != null) KitTable.cell(_targetWords['${l['targetType']}'] ?? codeWords(l['targetType'])),
                        if (l['targetId'] != null) Tooltip(message: '${l['targetId']}', child: Text(tr.id('${_shortId(l['targetId'])}'), style: const TextStyle(fontSize: 12, color: kitMuted))),
                      ]),
                KitTable.cell('${l['reason'] ?? ''}'.isEmpty ? '—' : '${l['reason']}', lines: 3),
              ]),
          ],
        ),
      ),
    ]);
  }
}

class _UnusualActivity extends StatelessWidget {
  const _UnusualActivity({required this.rows});
  final List<Map> rows;
  static PillTone _tone(num score) => score >= 70 ? PillTone.bad : score >= 40 ? PillTone.warn : PillTone.good;
  static String _level(num score) => score >= 70 ? 'Look into it' : score >= 40 ? 'Keep an eye on' : 'Normal';
  @override
  Widget build(BuildContext context) {
    int band(PillTone t) => rows.where((r) => _tone(r['score'] as num) == t).length;
    return ListView(padding: const EdgeInsets.only(bottom: 24), children: [
      KitRow(perRow: 3, children: [
        KitStat(label: 'Look into it', value: '${band(PillTone.bad)}', hint: 'Score 70 or more', icon: Icons.error_outline, tone: band(PillTone.bad) > 0 ? PillTone.bad : PillTone.neutral),
        KitStat(label: 'Keep an eye on', value: '${band(PillTone.warn)}', hint: 'Score 40 to 69', icon: Icons.visibility_outlined, tone: band(PillTone.warn) > 0 ? PillTone.warn : PillTone.neutral),
        KitStat(label: 'Normal', value: '${band(PillTone.good)}', hint: 'Score under 40', icon: Icons.check_circle_outline, tone: PillTone.good),
      ]),
      _gap,
      KitTile(
        icon: Icons.policy_outlined, title: 'Staff activity in the last 7 days',
        help: 'A score out of 100 for each staff member. It goes up with sensitive actions, looking at hidden personal details, and working outside shift hours. '
            'A high score is a reason to check the activity log, not proof that anything is wrong.',
        child: KitTable(
          columns: const ['Staff member', 'Role', 'Sensitive actions', 'Details viewed', 'Outside shift', 'Score'], flex: const [4, 3, 2, 2, 2, 5],
          empty: 'No staff activity to show.',
          rows: [
            for (final r in rows)
              KitTableRow([
                KitTable.cell('${r['name']}', strong: true),
                KitTable.cell(roleName(r['role'])),
                KitTable.cell('${r['sensitive']}'),
                KitTable.cell('${r['reveals']}'),
                KitTable.cell('${r['offShift']}'),
                Row(children: [
                  SizedBox(width: 28, child: Text('${r['score']}', style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w700, color: kitInk))),
                  Expanded(child: ClipRRect(borderRadius: BorderRadius.circular(4), child: LinearProgressIndicator(minHeight: 6, value: (r['score'] as num) / 100, backgroundColor: kitLine, color: kitTone(_tone(r['score'] as num)).$2))),
                  const SizedBox(width: 8),
                  Pill(_level(r['score'] as num), tone: _tone(r['score'] as num)),
                ]),
              ]),
          ],
        ),
      ),
    ]);
  }
}

/// [roles]: the roles this person may invite someone as (the team view's inviteRoles).
Future<void> _invite(BuildContext context, WidgetRef ref, List<String> roles) async {
  final name = TextEditingController(), email = TextEditingController(), phone = TextEditingController();
  String role = roles.contains('SUPPORT_AGENT') ? 'SUPPORT_AGENT' : roles.first, zone = 'Africa/Lagos';
  final ok = await showDialog<bool>(context: context, builder: (d) => StatefulBuilder(builder: (d, set) => AlertDialog(
        title: Text(tr.inviteATeamMember),
        content: SizedBox(width: 420, child: SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, children: [
          TextField(controller: name, decoration: InputDecoration(labelText: tr.fullName)),
          TextField(controller: email, decoration: InputDecoration(labelText: tr.workEmail)),
          TextField(controller: phone, keyboardType: TextInputType.phone, decoration: const InputDecoration(labelText: 'Phone with country code', hintText: '+1 551 000 0000 or +234 803 000 0000')),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(initialValue: zone, items: [for (final z in _zones.entries) DropdownMenuItem(value: z.key, child: Text(z.value))], onChanged: (v) => set(() => zone = v!), decoration: const InputDecoration(labelText: 'Works in time zone')),
          const SizedBox(height: 8),
          DropdownButtonFormField<String>(key: const Key('inviteRole'), initialValue: role, items: [for (final r in roles) DropdownMenuItem(value: r, child: Text(roleName(r)))], onChanged: (v) => set(() => role = v!), decoration: InputDecoration(labelText: tr.role)),
          const SizedBox(height: 8),
          Text(tr.theyGetAnEmailWithA),
        ]))),
        actions: [TextButton(onPressed: () => Navigator.pop(d, false), child: Text(tr.cancel)), FilledButton(onPressed: () => Navigator.pop(d, true), child: Text(tr.sendInvite))],
      )));
  if (ok == true && context.mounted) {
    await runAdminAction(context, ref, 'staff.invite', {'name': name.text.trim(), 'email': email.text.trim(), 'phone': phone.text.replaceAll(RegExp(r'[\s()-]'), ''), 'role': role, 'timeZone': zone}, sensitive: true, confirmText: tr.inviteAs(name.text.trim(), roleName(role)));
    ref.invalidate(viewProvider(vk('team')));
  }
}

/// Roles × permissions, read-only: the same table the server checks on every call. A change to one person's access
/// is made on their card under People (and needs a second admin).
class RolesMatrix extends StatelessWidget {
  const RolesMatrix({super.key, required this.roles, required this.secondAdmin});
  final Map<String, dynamic> roles;
  final List<String> secondAdmin;
  static const order = ['SUPER_ADMIN', 'SUPERVISOR', 'SUPPORT_AGENT', 'RISK_ANALYST', 'FINANCE_OPS'];
  @override
  Widget build(BuildContext context) {
    final shown = [for (final r in order) if (roles.containsKey(r)) r];
    final perms = [for (final p in permissionWords.keys) if (p != 'access.request' && shown.any((r) => (roles[r] as List).contains(p))) p];
    return ListView(padding: const EdgeInsets.only(bottom: 24), children: [
      KitTile(
        title: 'Roles & permissions',
        icon: Icons.key_outlined,
        help: 'What each role may do. Read-only: give or take away one permission for one person on their card under People.',
        child: KitTable(
          columns: ['Permission', for (final r in shown) roleName(r)],
          flex: [4, for (final _ in shown) 2],
          rows: [
            for (final p in perms)
              KitTableRow([
                Column(crossAxisAlignment: CrossAxisAlignment.start, children: [KitTable.cell(permissionName(p), strong: true, lines: 1), KitTable.cell(permissionHelp(p), muted: true, lines: 2)]),
                for (final r in shown)
                  (roles[r] as List).contains(p)
                      ? Icon(Icons.check_circle, size: 18, color: Theme.of(context).colorScheme.primary, semanticLabel: '${roleName(r)}: ${permissionName(p)}')
                      : const Text('—', style: TextStyle(color: kitMuted)),
              ]),
          ],
        ),
      ),
      const SizedBox(height: 12),
      KitTile(
        title: 'Always needs a second admin',
        icon: Icons.people_outline,
        help: 'Whoever asks, another admin must approve these before they happen. Nobody approves their own request.',
        child: Wrap(spacing: 6, runSpacing: 6, children: [for (final a in secondAdmin) Pill(actionName(a))]),
      ),
    ]);
  }
}
