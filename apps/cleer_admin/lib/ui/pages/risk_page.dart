import 'package:cleer_admin/ui/widgets/risk_shadow_panel.dart';
import 'package:cleer_admin/data/admin_api.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:cleer_admin/ui/widgets/ava_staff_panel.dart';
import 'package:cleer_admin/l10n/tr.dart';
import 'package:cleer_admin/ui/widgets/common.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:go_router/go_router.dart';

const _riskKinds = {'SUSPICIOUS_LINK', 'DUPLICATE_ACCOUNT', 'LIMIT_BREACH', 'ACCOUNT_TAKEOVER', 'IDENTITY_LIVENESS_FAILED', 'NAME_MISMATCH', 'CHARGEBACK'};

/// Risk & links: fraud-type exceptions (flagged chats, duplicate NINs, limit splitting, takeovers) + user lookup.
class RiskPage extends HookConsumerWidget {
  const RiskPage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = useTextEditingController();
    return PageScaffold(
      title: tr.riskLinks,
      actions: [
        SizedBox(width: 300, child: TextField(controller: c, onSubmitted: (v) { if (v.trim().isNotEmpty) context.go('/risk/user/${v.trim()}'); }, decoration: InputDecoration(isDense: true, prefixIcon: Icon(Icons.person_search), hintText: tr.userId, border: OutlineInputBorder()))),
      ],
      child: AdminView(view: 'exceptions', params: const {'status': 'OPEN'}, builder: (context, d, _) {
        final rows = List<Map>.from(d).where((e) => _riskKinds.contains(e['kind'])).toList();
        final byKind = <String, int>{};
        for (final r in rows) { byKind[r['kind']] = (byKind[r['kind']] ?? 0) + 1; }
        return ListView(children: [
          const RiskShadowPanel(), const SizedBox(height:16),
          const AvaStaffPanel(risk: true), const SizedBox(height: 16),
          Wrap(spacing: 12, runSpacing: 12, children: [for (final k in _riskKinds) SizedBox(width: 200, child: Kpi(label: k.replaceAll('_', ' ').toLowerCase(), value: '${byKind[k] ?? 0}', alert: (byKind[k] ?? 0) > 0))]),
          const SizedBox(height: 16),
          Section(title: tr.openRiskSignals, child: rows.isEmpty ? Text(tr.noOpenSignals) : Column(children: [
            for (final e in rows) ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text('${e['summary']}'), subtitle: Text('${e['kind']} · ${when(e['createdAt'])}'),
              trailing: Wrap(spacing: 6, children: [
                if(ref.watch(sessionProvider).value?.can('risk.manage')==true) TextButton(onPressed:() async { if(await runAdminAction(context,ref,'risk.assess',{'exceptionId':e['id']},sensitive:true)) ref.invalidate(viewProvider(vk('riskAssessments'))); },child:Text(tr.assessInShadow)),
                Pill('${e['severity']}', tone: toneFor(e['severity'])),
                if (e['userId'] != null) TextButton(onPressed: () => context.go('/risk/user/${e['userId']}'), child: Text(tr.user)),
                if (e['agreementId'] != null) TextButton(onPressed: () => context.go('/transactions/${e['agreementId']}'), child: Text(tr.transaction)),
              ]),
            ),
          ])),
          const SizedBox(height: 12),
          Section(title: tr.linkProtectionAutomatic, child: Text(tr.t12CharacterCodesLockedToThe)),
        ]);
      }),
    );
  }
}
