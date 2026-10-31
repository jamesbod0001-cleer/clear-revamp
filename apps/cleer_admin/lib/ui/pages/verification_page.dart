import 'package:cleer_admin/data/admin_api.dart';
import 'package:cleer_admin/ui/widgets/common.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// NIN manual reviews (borderline name/face matches) + CAC business submissions.
class VerificationPage extends ConsumerWidget {
  const VerificationPage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) => PageScaffold(
        title: 'ID & CAC verification',
        child: ViewBuilder(view: 'kycQueue', builder: (context, d, refresh) {
          final ids = List<Map>.from(d['identity']);
          final biz = List<Map>.from(d['business']);
          return ListView(children: [
            Section(title: 'NIN reviews (${ids.length})', child: ids.isEmpty ? const Text('Queue is clear.') : Column(children: [
              for (final v in ids)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: v['selfieKey'] != null ? FileChip(k: v['selfieKey'], label: 'Selfie') : null,
                  title: Text('NIN •••${v['ninLast4']} · ${v['failureReason'] ?? ''}'),
                  subtitle: Text('Name match ${(v['nameMatchScore'] as num?)?.toStringAsFixed(2) ?? '—'} · liveness ${(v['livenessScore'] as num?)?.toStringAsFixed(2) ?? '—'} · ${v['provider']} · ${when(v['createdAt'])}'),
                  trailing: Wrap(spacing: 6, children: [
                    TextButton(onPressed: () => context.go('/risk/user/${v['userId']}'), child: const Text('User')),
                    OutlinedButton(onPressed: () async { if (await runAdminAction(context, ref, 'kyc.reject', {'id': v['id']}, sensitive: true, confirmText: 'Reject this NIN check?')) refresh(); }, child: const Text('Reject')),
                    FilledButton(onPressed: () async { final names = await _legalName(context); if (names != null && context.mounted && await runAdminAction(context, ref, 'kyc.approve', {'id': v['id'], 'legalFirstName': names.$1, 'legalLastName': names.$2}, sensitive: true, confirmText: 'Approve NIN for ${names.$1} ${names.$2}?')) refresh(); }, child: const Text('Approve')),
                  ]),
                ),
            ])),
            const SizedBox(height: 12),
            Section(title: 'Business (CAC) submissions (${biz.length})', child: biz.isEmpty ? const Text('Queue is clear.') : Column(children: [
              for (final b in biz)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text('${b['registeredName'] ?? '—'} · ${b['type']} ${b['number']}'),
                  subtitle: Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                    Pill('${b['status']}', tone: b['status'] == 'UNDER_REVIEW' ? PillTone.good : PillTone.warn),
                    Text(b['status'] == 'UNDER_REVIEW' ? 'Name found on CAC record' : 'Name NOT found on CAC record — check documents'),
                    Text('Role: ${b['role']} · registry ${b['registryStatus'] ?? '—'}'),
                    for (final k in List<String>.from(b['documentKeys'] ?? [])) FileChip(k: k),
                  ]),
                  trailing: Wrap(spacing: 6, children: [
                    OutlinedButton(onPressed: () async { if (await runAdminAction(context, ref, 'kyb.reject', {'id': b['id']}, sensitive: true, confirmText: 'Reject this business?')) refresh(); }, child: const Text('Reject')),
                    FilledButton(onPressed: () async { if (await runAdminAction(context, ref, 'kyb.approve', {'id': b['id']}, sensitive: true, confirmText: 'Approve ${b['registeredName']}? Limit → ₦20m')) refresh(); }, child: const Text('Approve')),
                  ]),
                ),
            ])),
          ]);
        }),
      );

  Future<(String, String)?> _legalName(BuildContext context) async {
    final f = TextEditingController(), l = TextEditingController();
    final ok = await showDialog<bool>(context: context, builder: (d) => AlertDialog(
          title: const Text('Legal name as on NIMC record'),
          content: SizedBox(width: 400, child: Column(mainAxisSize: MainAxisSize.min, children: [
            TextField(controller: f, decoration: const InputDecoration(labelText: 'First name')),
            TextField(controller: l, decoration: const InputDecoration(labelText: 'Last name')),
          ])),
          actions: [TextButton(onPressed: () => Navigator.pop(d, false), child: const Text('Cancel')), FilledButton(onPressed: () => Navigator.pop(d, true), child: const Text('Continue'))],
        ));
    return ok == true && f.text.trim().isNotEmpty && l.text.trim().isNotEmpty ? (f.text.trim(), l.text.trim()) : null;
  }
}

/// User lookup + account actions (freeze, sign out everywhere). Reached from transactions, KYC, risk.
class UserDetailPage extends ConsumerWidget {
  const UserDetailPage({super.key, required this.id});
  final String id;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = ref.watch(sessionProvider).value;
    return PageScaffold(
      title: 'User',
      actions: [IconButton(onPressed: () => context.canPop() ? context.pop() : context.go('/risk'), icon: const Icon(Icons.close))],
      child: ViewBuilder(view: 'user', params: {'id': id}, builder: (context, d, refresh) {
        final u = Map<String, dynamic>.from(d['user']);
        return ListView(children: [
          Section(title: '${u['name']}', trailing: Pill('${u['status']}', tone: toneFor(u['status'])), child: Wrap(spacing: 16, runSpacing: 8, children: [
            Text('${u['phone']}'), Pill('${u['tier']}', tone: PillTone.info), Text('Trust ${u['trust'] ?? '—'}'), Text('Lifetime volume ${naira(u['lifetimeVolume'])}'),
          ])),
          const SizedBox(height: 12),
          if (s?.can('account.actions') == true) Section(title: 'Account actions', child: Wrap(spacing: 8, runSpacing: 8, children: [
            if (u['status'] != 'FROZEN') FilledButton(style: FilledButton.styleFrom(backgroundColor: const Color(0xFF9F1B1D)), onPressed: () async { if (await runAdminAction(context, ref, 'user.freeze', {'userId': id}, sensitive: true, confirmText: 'Freeze account and sign out everywhere?')) refresh(); }, child: const Text('Freeze account')),
            if (u['status'] == 'FROZEN') OutlinedButton(onPressed: () async { if (await runAdminAction(context, ref, 'user.unfreeze', {'userId': id}, sensitive: true, confirmText: 'Unfreeze (needs a second admin)?')) refresh(); }, child: const Text('Unfreeze')),
            OutlinedButton(onPressed: () => runAdminAction(context, ref, 'user.signOutAll', {'userId': id}, sensitive: true, confirmText: 'End all sessions?'), child: const Text('Sign out everywhere')),
          ])),
          const SizedBox(height: 12),
          Section(title: 'Identity checks', child: Column(children: [
            for (final v in List<Map>.from(d['verifications']))
              ListTile(dense: true, contentPadding: EdgeInsets.zero, title: Text('NIN •••${v['ninLast4']} · ${v['status']}'), subtitle: Text('${v['failureReason'] ?? ''} · ${when(v['createdAt'])}'), trailing: Pill('${v['status']}', tone: toneFor(v['status']))),
            if ((d['verifications'] as List).isEmpty) const Text('No NIN attempts.'),
          ])),
        ]);
      }),
    );
  }
}
