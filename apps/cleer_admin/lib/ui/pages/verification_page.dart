import 'package:cleer_admin/l10n/tr.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer_admin/data/admin_api.dart';
import 'package:cleer_admin/ui/widgets/common.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:flutter_hooks/flutter_hooks.dart';

/// NIN manual reviews (borderline name/face matches) + CAC business submissions.
class VerificationPage extends HookConsumerWidget {
  const VerificationPage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final revealReason = useState<String?>(null);
    return PageScaffold(
        title: tr.idCacVerification,
        actions: [TextButton(onPressed: () async { if (revealReason.value != null) { revealReason.value = null; return; } final reason = await requestDataRevealReason(context); if (reason != null) revealReason.value = reason; }, child: Text(revealReason.value == null ? tr.revealDetailsAudited : tr.hideDetails))],
        child: AdminView(view: 'kycQueue', params: {'reveal': revealReason.value != null, if (revealReason.value != null) 'reason': revealReason.value}, builder: (context, d, refresh) {
          final ids = List<Map>.from(d['identity']);
          final biz = List<Map>.from(d['business']);
          return ListView(children: [
            Section(title: tr.ninReviews('${ids.length}'), child: ids.isEmpty ? Text(tr.queueIsClear) : Column(children: [
              for (final v in ids)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  leading: v['selfieKey'] != null ? FileChip(k: v['selfieKey'], label: tr.selfie) : null,
                  title: Text(tr.nin('${v['ninLast4']}', '${v['failureReason'] ?? ''}')),
                  subtitle: Text(tr.nameMatchLiveness('${(v['nameMatchScore'] as num?)?.toStringAsFixed(2) ?? '—'}', '${(v['livenessScore'] as num?)?.toStringAsFixed(2) ?? '—'}', '${v['provider']}', '${when(v['createdAt'])}')),
                  trailing: Wrap(spacing: 6, children: [
                    TextButton(onPressed: () => context.go('/risk/user/${v['userId']}'), child: Text(tr.user)),
                    OutlinedButton(onPressed: () async { if (await runAdminAction(context, ref, 'kyc.reject', {'id': v['id']}, sensitive: true, confirmText: tr.rejectThisNinCheck)) refresh(); }, child: Text(tr.reject)),
                    FilledButton(onPressed: v['adultVerified'] == true && revealReason.value != null ? () async { if (await runAdminAction(context, ref, 'kyc.approve', {'id': v['id']}, sensitive: true, confirmText: tr.approveNinFor('${v['legalFirstName'] ?? ''}', '${v['legalLastName'] ?? ''}'))) refresh(); } : null, child: Text(tr.approve)),
                  ]),
                ),
            ])),
            const SizedBox(height: 12),
            Section(title: tr.businessCacSubmissions('${biz.length}'), child: biz.isEmpty ? Text(tr.queueIsClear) : Column(children: [
              for (final b in biz)
                ListTile(
                  contentPadding: EdgeInsets.zero,
                  title: Text('${b['registeredName'] ?? '—'} · ${b['type']} ${b['number']}'),
                  subtitle: Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                    Pill('${b['status']}', tone: b['status'] == 'UNDER_REVIEW' ? PillTone.good : PillTone.warn),
                    Text(b['status'] == 'UNDER_REVIEW' ? tr.nameFoundOnCacRecord : tr.nameNotFoundOnCacRecord),
                    Text(tr.roleRegistry('${b['role']}', '${b['registryStatus'] ?? '—'}')),
                    for (final k in List<String>.from(b['documentKeys'] ?? [])) FileChip(k: k),
                  ]),
                  trailing: Wrap(spacing: 6, children: [
                    OutlinedButton(onPressed: () async { if (await runAdminAction(context, ref, 'kyb.reject', {'id': b['id']}, sensitive: true, confirmText: tr.rejectThisBusiness)) refresh(); }, child: Text(tr.reject)),
                    FilledButton(onPressed: () async { if (await runAdminAction(context, ref, 'kyb.approve', {'id': b['id']}, sensitive: true, confirmText: tr.approveLimit20m('${b['registeredName']}'))) refresh(); }, child: Text(tr.approve)),
                  ]),
                ),
            ])),
          ]);
        }),
      );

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
      title: tr.user,
      actions: [IconButton(onPressed: () => context.canPop() ? context.pop() : context.go('/risk'), icon: const Icon(Icons.close))],
      child: AdminView(view: 'user', params: {'id': id}, builder: (context, d, refresh) {
        final u = Map<String, dynamic>.from(d['user']);
        return ListView(children: [
          Section(title: '${u['name']}', trailing: Pill('${u['status']}', tone: toneFor(u['status'])), child: Wrap(spacing: 16, runSpacing: 8, children: [
            Text('${u['phone']}'), Pill('${u['tier']}', tone: PillTone.info), Text(tr.trust('${u['trust'] ?? '—'}')), Text(tr.lifetimeVolume('${naira(u['lifetimeVolume'])}')),
          ])),
          const SizedBox(height: 12),
          if (s?.can('account.actions') == true) Section(title: tr.accountActions, child: Wrap(spacing: 8, runSpacing: 8, children: [
            if (u['status'] != 'FROZEN') FilledButton(style: FilledButton.styleFrom(backgroundColor: AppColors.error), onPressed: () async { if (await runAdminAction(context, ref, 'user.freeze', {'userId': id}, sensitive: true, confirmText: tr.freezeAccountAndSignOutEverywhere)) refresh(); }, child: Text(tr.freezeAccount)),
            if (u['status'] == 'FROZEN') OutlinedButton(onPressed: () async { if (await runAdminAction(context, ref, 'user.unfreeze', {'userId': id}, sensitive: true, confirmText: tr.unfreezeNeedsASecondAdmin)) refresh(); }, child: Text(tr.unfreeze)),
            OutlinedButton(onPressed: () => runAdminAction(context, ref, 'user.signOutAll', {'userId': id}, sensitive: true, confirmText: tr.endAllSessions), child: Text(tr.signOutEverywhere)),
          ])),
          const SizedBox(height: 12),
          Builder(builder: (context) {
            final st = d['storefront'] == null ? null : Map<String, dynamic>.from(d['storefront']);
            return Section(title: tr.storefrontSection, trailing: st == null ? null : Pill('${st['status']}', tone: toneFor(st['status'])), child: st == null ? Text(tr.noStorefront) : Wrap(spacing: 8, runSpacing: 8, crossAxisAlignment: WrapCrossAlignment.center, children: [
              Text('${st['name']} · ${tr.storefrontHandle('${st['handle']}')}'),
              if (s?.can('account.actions') == true && st['status'] != 'SUSPENDED') FilledButton(style: FilledButton.styleFrom(backgroundColor: AppColors.error), onPressed: () async { if (await runAdminAction(context, ref, 'store.suspend', {'userId': id}, sensitive: true, confirmText: tr.suspendStorefrontConfirm)) refresh(); }, child: Text(tr.suspendStorefront)),
              if (s?.can('account.actions') == true && st['status'] == 'SUSPENDED') OutlinedButton(onPressed: () async { if (await runAdminAction(context, ref, 'store.restore', {'userId': id}, sensitive: true, confirmText: tr.restoreStorefrontConfirm)) refresh(); }, child: Text(tr.restoreStorefront)),
            ]));
          }),
          const SizedBox(height: 12),
          Section(title: tr.identityChecks, child: Column(children: [
            for (final v in List<Map>.from(d['verifications']))
              ListTile(dense: true, contentPadding: EdgeInsets.zero, title: Text(tr.nin('${v['ninLast4']}', '${v['status']}')), subtitle: Text('${v['failureReason'] ?? ''} · ${when(v['createdAt'])}'), trailing: Pill('${v['status']}', tone: toneFor(v['status']))),
            if ((d['verifications'] as List).isEmpty) Text(tr.noNinAttempts),
          ])),
        ]);
      }),
    );
  }
}
