import 'dart:convert';
import 'package:cleer_admin/data/admin_api.dart';
import 'package:cleer_admin/l10n/tr.dart';
import 'package:cleer_admin/ui/widgets/common.dart';
import 'package:cleer_admin/ui/widgets/kit.dart';
import 'package:cleer_admin/ui/widgets/labels.dart';
import 'package:cleer_admin/ui/widgets/my_requests.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';

/// Your own access: what you can do, proving it is you before sensitive work, and borrowing a permission for a
/// short time. Super admins also set the security rules for all staff here.
class AccessSecurityPage extends StatelessWidget {
  const AccessSecurityPage({super.key});
  @override
  Widget build(BuildContext context) => PageScaffold(
        title: 'My access & security',
        subtitle: 'What your login can do, how to get extra access for a short time, and the security rules for staff.',
        child: AdminView(view: 'myAccess', builder: (context, data, refresh) => _AccessDetails(data: Map<String, dynamic>.from(data), refresh: refresh)),
      );
}

const _gap = SizedBox(height: 12);

class _AccessDetails extends HookConsumerWidget {
  const _AccessDetails({required this.data, required this.refresh});
  final Map<String, dynamic> data;
  final VoidCallback refresh;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final permission = useState<String?>(null), minutes = useState(30);
    final reason = useTextEditingController(), password = useTextEditingController(), code = useTextEditingController();
    final busy = useState(false), confirmedUntil = useState<String?>(null);
    final requestable = List<String>.from(data['requestable']);
    final grants = List<Map>.from(data['grants']), requests = List<Map>.from(data['requests']).reversed.take(10).toList();
    final me = ref.watch(sessionProvider).value;
    void say(String text) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
    Future<void> call(String action, Map<String, dynamic> payload, [String? why]) async {
      if (busy.value) return;
      busy.value = true;
      try {
        final result = await ref.read(adminApiProvider).action(action, payload, reason: why);
        if (!context.mounted) return;
        if (action == 'session.elevate' && result.ok) {
          confirmedUntil.value = (result.data as Map?)?['expiresAt'] as String?;
          password.clear();
          code.clear();
        }
        if (action == 'access.request' && result.ok) reason.clear();
        say(result.message);
        refresh();
        ref.invalidate(sessionProvider);
      } catch (e) {
        if (context.mounted) say('$e');
      } finally {
        if (context.mounted) busy.value = false;
      }
    }

    final granted = {for (final g in grants) '${g['permission']}'};
    final mine = [...?me?.permissions.where((p) => p != 'access.request' && !granted.contains(p))]..sort();
    final yourAccess = KitTile(
      icon: Icons.verified_user_outlined, tone: PillTone.info,
      title: 'What you can do',
      help: me == null ? null : 'You are signed in as ${me.name}, ${me.roleLabel}. Your role gives you the access below.',
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        for (final p in mine) _Permission(name: permissionName(p), help: permissionHelp(p)),
        for (final g in grants) _Permission(name: permissionName(g['permission']), help: 'Temporary. Ends ${when(g['expiresAt'])}.', temporary: true),
        if (mine.isEmpty && grants.isEmpty) const KitEmpty('Your role has no extra permissions.', icon: Icons.info_outline, good: false),
      ]),
    );

    final confirm = KitTile(
      icon: Icons.lock_person_outlined, tone: confirmedUntil.value != null ? PillTone.good : PillTone.warn,
      title: 'Confirm it’s you',
      help: 'Some actions, such as refunds and payouts, ask you to prove it is still you. Enter your password and the 6-digit code from your authenticator app. It lasts 15 minutes.',
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        KitBanner(confirmedUntil.value != null ? 'Confirmed until ${when(confirmedUntil.value)}.' : 'Not confirmed in this session.',
            tone: confirmedUntil.value != null ? PillTone.good : PillTone.neutral),
        _gap,
        TextField(controller: password, enabled: !busy.value, obscureText: true, autocorrect: false, enableSuggestions: false,
            decoration: InputDecoration(labelText: 'Your password', border: const OutlineInputBorder(), isDense: true)),
        _gap,
        TextField(controller: code, enabled: !busy.value, keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(6)],
            decoration: InputDecoration(labelText: '6-digit code from your authenticator app', border: const OutlineInputBorder(), isDense: true)),
        _gap,
        FilledButton(
          onPressed: busy.value ? null : () {
            if (password.text.isEmpty || code.text.length != 6) return say('Enter your password and the 6-digit code.');
            call('session.elevate', {'password': password.text, 'totp': code.text});
          },
          child: const Text('Confirm it’s me'),
        ),
      ]),
    );

    final temporary = KitTile(
      icon: Icons.timer_outlined,
      title: tr.temporaryAccess,
      help: 'Need to do something your role does not allow? Ask for that one permission for a short time. Another authorised staff member must approve it, and it ends by itself.',
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        const KitSub('Active now', first: true),
        KitTable(
          columns: const ['Access', 'Ends', ''], flex: const [5, 3, 2],
          empty: 'You have no temporary access right now.',
          rows: [
            for (final g in grants)
              KitTableRow([
                KitTable.cell(permissionName(g['permission']), strong: true),
                KitTable.cell(when(g['expiresAt'])),
                Align(alignment: Alignment.centerRight, child: TextButton(
                  onPressed: busy.value ? null : () async {
                    await runAdminAction(context, ref, 'access.revoke', {'id': g['id']}, sensitive: true);
                    refresh();
                    ref.invalidate(sessionProvider);
                  },
                  child: const Text('End now'),
                )),
              ]),
          ],
        ),
        if (requestable.isNotEmpty) ...[
          const KitSub('Ask for access'),
          KitRow(children: [
            DropdownButtonFormField<String>(
              isExpanded: true,
              decoration: const InputDecoration(labelText: 'What do you need to do?', border: OutlineInputBorder(), isDense: true),
              initialValue: requestable.contains(permission.value) ? permission.value : null,
              items: [for (final p in requestable) DropdownMenuItem(value: p, child: Text(permissionName(p), overflow: TextOverflow.ellipsis))],
              onChanged: busy.value ? null : (p) => permission.value = p,
            ),
            Align(alignment: Alignment.centerLeft, child: Row(mainAxisSize: MainAxisSize.min, children: [
              const Text('For ', style: TextStyle(color: kitMuted)),
              KitSwitch<int>(options: const {15: '15 minutes', 30: '30 minutes', 60: '1 hour'}, value: minutes.value, onChanged: (v) => minutes.value = v),
            ])),
          ]),
          if (permission.value != null) Padding(padding: const EdgeInsets.only(top: 6), child: Text(permissionHelp(permission.value), style: const TextStyle(fontSize: 12.5, color: kitMuted))),
          _gap,
          TextField(controller: reason, maxLength: 1000, minLines: 1, maxLines: 3,
              decoration: const InputDecoration(labelText: 'Why do you need it? (saved to the audit log)', border: OutlineInputBorder(), isDense: true)),
          FilledButton(
            onPressed: busy.value ? null : () {
              if (permission.value == null) return say('Choose what you need to do.');
              if (reason.text.trim().length < 5) return say('Say why you need it, in a few words.');
              call('access.request', {'permission': permission.value, 'minutes': minutes.value}, reason.text.trim());
            },
            child: const Text('Send request'),
          ),
        ],
        if (requests.isNotEmpty) ...[
          const KitSub('Your recent requests'),
          KitTable(
            columns: const ['Asked for', 'Why', 'Status', 'When'], flex: const [4, 5, 2, 3],
            rows: [
              for (final r in requests)
                KitTableRow([
                  KitTable.cell(_asked(r), strong: true),
                  KitTable.cell('${r['reason'] ?? '—'}'),
                  Pill(statusWords(r['status']), tone: toneFor('${r['status']}')),
                  KitTable.cell(when(r['createdAt']), muted: true),
                ]),
            ],
          ),
        ],
      ]),
    );

    return ListView(padding: const EdgeInsets.only(bottom: 24), children: [
      if (busy.value) const LinearProgressIndicator(minHeight: 2),
      // Every staff member can open this page, so an approved request can always be carried out by whoever asked.
      const MyRequests(),
      KitRow(children: [yourAccess, confirm]),
      _gap,
      temporary,
      if (me?.role == 'SUPER_ADMIN') ...[
        _gap,
        _PolicyEditor(policy: Map<String, dynamic>.from(data['policy']), currentIp: data['currentIp'] as String?, refresh: refresh),
      ],
    ]);
  }
}

/// "Refund issue for 30 minutes" from the request's stored details, when they can be read.
String _asked(Map r) {
  try {
    final raw = r['payload'];
    final p = raw is String ? jsonDecode(raw) : raw;
    if (p is Map && p['permission'] != null) return '${permissionName(p['permission'])}${p['minutes'] != null ? ' · ${p['minutes']} min' : ''}';
  } catch (_) {}
  return 'Temporary access';
}

class _Permission extends StatelessWidget {
  const _Permission({required this.name, required this.help, this.temporary = false});
  final String name, help;
  final bool temporary;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 6),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Padding(padding: const EdgeInsets.only(top: 1, right: 10), child: Icon(temporary ? Icons.timer_outlined : Icons.check_circle, size: 18, color: temporary ? AppColors.amberText : AppColors.success)),
          Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Text(name, style: const TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: kitInk)),
            if (help.isNotEmpty) Text(help, style: const TextStyle(fontSize: 12.5, color: kitMuted, height: 1.35)),
          ])),
        ]),
      );
}

class _PolicyEditor extends HookConsumerWidget {
  const _PolicyEditor({required this.policy, required this.currentIp, required this.refresh});
  final Map<String, dynamic> policy;
  final String? currentIp;
  final VoidCallback refresh;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final office = useState(policy['officeOnly'] == true), linked = useState(policy['blockLinkedAccounts'] != false), offShift = useState(policy['alertOffShift'] != false), fresh = useState(policy['requireMoneyReauth'] == true);
    final networks = useTextEditingController(text: (policy['allowedCidrs'] as List? ?? []).join('\n'));
    final employee = useTextEditingController(), customer = useTextEditingController();
    Widget rule(String title, String text, ValueNotifier<bool> v) =>
        KitAction(title: title, text: text, control: Switch(value: v.value, onChanged: (x) => v.value = x));
    return KitRow(children: [
      KitTile(
        icon: Icons.policy_outlined,
        title: 'Security rules for all staff',
        help: 'Only super admins see this. A change does not apply until a second super admin approves it.',
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          rule('Protect money actions', 'Ask staff to confirm their password and code again before a refund or payout.', fresh),
          rule('Keep staff off their own accounts', 'Staff cannot act on their own customer account, or one linked to them.', linked),
          rule('Flag work outside shift hours', 'Raise an alert when someone does a sensitive action outside their shift.', offShift),
          rule('Office networks only', 'Staff can only use the admin from the networks listed below. Leave off to allow working from anywhere.', office),
          if (office.value) ...[
            const SizedBox(height: 4),
            TextField(controller: networks, minLines: 2, maxLines: 5,
                decoration: const InputDecoration(labelText: 'Allowed networks, one per line (for example 102.89.0.0/16)', border: OutlineInputBorder(), isDense: true)),
            if (currentIp != null)
              Align(alignment: Alignment.centerLeft, child: TextButton.icon(
                icon: const Icon(Icons.add, size: 16),
                onPressed: () => networks.text = [...networks.text.split('\n').where((s) => s.trim().isNotEmpty), currentIp!].toSet().join('\n'),
                label: Text('Add the network you are on now ($currentIp)'),
              )),
          ],
          _gap,
          FilledButton(
            onPressed: () async {
              await runAdminAction(context, ref, 'security.configure', {
                'officeOnly': office.value,
                'allowedCidrs': networks.text.split(RegExp(r'[\n,]')).map((s) => s.trim()).where((s) => s.isNotEmpty).toList(),
                'blockLinkedAccounts': linked.value, 'alertOffShift': offShift.value, 'requireMoneyReauth': fresh.value,
              }, sensitive: true, confirmText: tr.requestSecurityPolicyChange);
              refresh();
            },
            child: const Text('Send for approval'),
          ),
        ]),
      ),
      KitTile(
        icon: Icons.link_outlined,
        title: 'Staff who are also customers',
        help: 'If a staff member has their own Cleer customer account, link the two here. They are then blocked from handling that account, and another staff member does it. Needs a second super admin to approve.',
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          TextField(controller: employee, decoration: const InputDecoration(labelText: 'Staff member’s ID (from the Team page)', border: OutlineInputBorder(), isDense: true)),
          _gap,
          TextField(controller: customer, decoration: const InputDecoration(labelText: 'Their customer account ID (from the customer’s page)', border: OutlineInputBorder(), isDense: true)),
          _gap,
          OutlinedButton(
            onPressed: () async {
              if (employee.text.trim().isEmpty || customer.text.trim().isEmpty) {
                ScaffoldMessenger.of(context).showSnackBar(const SnackBar(content: Text('Enter both IDs.')));
                return;
              }
              await runAdminAction(context, ref, 'staff.linkCustomer', {'staffId': employee.text.trim(), 'userId': customer.text.trim()}, sensitive: true);
              refresh();
            },
            child: const Text('Send link for approval'),
          ),
        ]),
      ),
    ]);
  }
}
