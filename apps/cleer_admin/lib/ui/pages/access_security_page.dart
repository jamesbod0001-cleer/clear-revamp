import 'package:cleer_admin/data/admin_api.dart';
import 'package:cleer_admin/l10n/tr.dart';
import 'package:cleer_admin/ui/widgets/common.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class AccessSecurityPage extends StatelessWidget {
  const AccessSecurityPage({super.key});
  @override
  Widget build(BuildContext context) => PageScaffold(title: tr.accessSecurity,
    child: AdminView(view: 'myAccess', builder: (context, data, refresh) => _AccessDetails(data: Map<String, dynamic>.from(data), refresh: refresh)));
}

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
    final grants = List<Map>.from(data['grants']), requests = List<Map>.from(data['requests']);
    final me = ref.watch(sessionProvider).value;
    Future<void> call(String action, Map<String, dynamic> payload, [String? why]) async {
      if (busy.value) return;
      busy.value = true;
      try {
        final result = await ref.read(adminApiProvider).action(action, payload, reason: why);
        if (!context.mounted) return;
        if (action == 'session.elevate' && result.ok) {
          confirmedUntil.value = (result.data as Map?)?['expiresAt'] as String?;
          password.clear(); code.clear();
        }
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(result.message)));
        refresh(); ref.invalidate(sessionProvider);
      } catch (e) { if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text('$e'))); }
      finally { if (context.mounted) busy.value = false; }
    }
    return ListView(children: [
      Section(title: tr.temporaryAccess, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(tr.temporaryAccessExplanation), const SizedBox(height: 12),
        for (final grant in grants) ListTile(contentPadding: EdgeInsets.zero, title: Text('${grant['permission']}'), subtitle: Text('${tr.expiresLabel}: ${when(grant['expiresAt'])}'),
          trailing: TextButton(onPressed: busy.value ? null : () async { await runAdminAction(context, ref, 'access.revoke', {'id': grant['id']}, sensitive: true); refresh(); ref.invalidate(sessionProvider); }, child: Text(tr.revokeAccess))),
        if (grants.isEmpty) Text(tr.noTemporaryAccess),
        const SizedBox(height: 16),
        if (requestable.isNotEmpty) ...[
          DropdownButtonFormField<String>(hint: Text(tr.permission), value: requestable.contains(permission.value) ? permission.value : null,
            items: [for (final p in requestable) DropdownMenuItem(value: p, child: Text(p))], onChanged: busy.value ? null : (p) => permission.value = p),
          const SizedBox(height: 12),
          SegmentedButton<int>(segments: [ButtonSegment(value: 15, label: Text(tr.minutes15)), ButtonSegment(value: 30, label: Text(tr.minutes30)), ButtonSegment(value: 60, label: Text(tr.hour1))], selected: {minutes.value}, onSelectionChanged: busy.value ? null : (s) => minutes.value = s.first),
          const SizedBox(height: 12), TextField(controller: reason, maxLength: 1000, decoration: InputDecoration(labelText: tr.reasonSavedToTheAuditLog)),
          FilledButton(onPressed: busy.value ? null : () { if (permission.value != null && reason.text.trim().length >= 5) call('access.request', {'permission': permission.value, 'minutes': minutes.value}, reason.text.trim()); }, child: Text(tr.requestTemporaryAccess)),
        ],
        const SizedBox(height: 12),
        for (final request in requests) ListTile(contentPadding: EdgeInsets.zero, title: Text('${request['reason'] ?? ''}'), subtitle: Text('${request['status']} · ${when(request['createdAt'])}')),
      ])),
      const SizedBox(height: 12),
      Section(title: tr.confirmStaffSession, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(tr.staffSessionExplanation),
        if (confirmedUntil.value != null) Padding(padding: const EdgeInsets.only(top: 8), child: Text('${tr.confirmedUntil}: ${when(confirmedUntil.value)}')),
        const SizedBox(height: 12),
        TextField(controller: password, enabled: !busy.value, obscureText: true, autocorrect: false, enableSuggestions: false, decoration: InputDecoration(labelText: tr.passwordLabel)),
        const SizedBox(height: 12),
        TextField(controller: code, enabled: !busy.value, keyboardType: TextInputType.number, inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(6)], decoration: InputDecoration(labelText: tr.authenticatorCode)),
        const SizedBox(height: 12),
        FilledButton(onPressed: busy.value ? null : () { if (password.text.isNotEmpty && code.text.length == 6) call('session.elevate', {'password': password.text, 'totp': code.text}); }, child: Text(tr.confirmIdentity)),
      ])),
      const SizedBox(height: 12),
      if (me?.role == 'SUPER_ADMIN') _PolicyEditor(policy: Map<String, dynamic>.from(data['policy']), currentIp: data['currentIp'] as String?, refresh: refresh),
      if (busy.value) const LinearProgressIndicator(),
    ]);
  }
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
    return Column(children: [
      Section(title: tr.securityPolicy, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(tr.securityPolicyExplanation),
        SwitchListTile(contentPadding: EdgeInsets.zero, title: Text(tr.officeNetworkOnly), value: office.value, onChanged: (v) => office.value = v),
        TextField(controller: networks, minLines: 2, maxLines: 5, decoration: InputDecoration(labelText: tr.allowedNetworkRanges)),
        if (currentIp != null) TextButton(onPressed: () => networks.text = [...networks.text.split('\n').where((s) => s.trim().isNotEmpty), currentIp!].toSet().join('\n'), child: Text('${tr.addCurrentAddress}: $currentIp')),
        SwitchListTile(contentPadding: EdgeInsets.zero, title: Text(tr.blockLinkedCustomerActions), value: linked.value, onChanged: (v) => linked.value = v),
        SwitchListTile(contentPadding: EdgeInsets.zero, title: Text(tr.alertOffShiftActions), value: offShift.value, onChanged: (v) => offShift.value = v),
        SwitchListTile(contentPadding: EdgeInsets.zero, title: Text(tr.reauthenticateMoneyActions), value: fresh.value, onChanged: (v) => fresh.value = v),
        FilledButton(onPressed: () async {
          await runAdminAction(context, ref, 'security.configure', {'officeOnly': office.value, 'allowedCidrs': networks.text.split(RegExp(r'[\n,]')).map((s) => s.trim()).where((s) => s.isNotEmpty).toList(),
            'blockLinkedAccounts': linked.value, 'alertOffShift': offShift.value, 'requireMoneyReauth': fresh.value}, sensitive: true, confirmText: tr.requestSecurityPolicyChange);
          refresh();
        }, child: Text(tr.requestSecurityPolicyChange)),
      ])),
      const SizedBox(height: 12),
      Section(title: tr.employeeCustomerLink, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Text(tr.employeeCustomerLinkExplanation), const SizedBox(height: 12),
        TextField(controller: employee, decoration: InputDecoration(labelText: tr.employeeAccountId)), const SizedBox(height: 12),
        TextField(controller: customer, decoration: InputDecoration(labelText: tr.customerAccountId)), const SizedBox(height: 12),
        OutlinedButton(onPressed: () async {
          if (employee.text.trim().isEmpty || customer.text.trim().isEmpty) return;
          await runAdminAction(context, ref, 'staff.linkCustomer', {'staffId': employee.text.trim(), 'userId': customer.text.trim()}, sensitive: true);
          refresh();
        }, child: Text(tr.requestEmployeeCustomerLink)),
      ])),
    ]);
  }
}
