import 'package:cleer_admin/ui/widgets/common.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:go_router/go_router.dart';

const _riskKinds = {'SUSPICIOUS_LINK', 'DUPLICATE_ACCOUNT', 'LIMIT_BREACH', 'ACCOUNT_TAKEOVER', 'NAME_MISMATCH'};

/// Risk & links: fraud-type exceptions (flagged chats, duplicate NINs, limit splitting, takeovers) + user lookup.
class RiskPage extends HookWidget {
  const RiskPage({super.key});
  @override
  Widget build(BuildContext context) {
    final c = useTextEditingController();
    return PageScaffold(
      title: 'Risk & links',
      actions: [
        SizedBox(width: 300, child: TextField(controller: c, onSubmitted: (v) { if (v.trim().isNotEmpty) context.go('/risk/user/${v.trim()}'); }, decoration: const InputDecoration(isDense: true, prefixIcon: Icon(Icons.person_search), hintText: 'User ID', border: OutlineInputBorder()))),
      ],
      child: ViewBuilder(view: 'exceptions', params: const {'status': 'OPEN'}, builder: (context, d, _) {
        final rows = List<Map>.from(d).where((e) => _riskKinds.contains(e['kind'])).toList();
        final byKind = <String, int>{};
        for (final r in rows) { byKind[r['kind']] = (byKind[r['kind']] ?? 0) + 1; }
        return ListView(children: [
          Wrap(spacing: 12, runSpacing: 12, children: [for (final k in _riskKinds) SizedBox(width: 200, child: Kpi(label: k.replaceAll('_', ' ').toLowerCase(), value: '${byKind[k] ?? 0}', alert: (byKind[k] ?? 0) > 0))]),
          const SizedBox(height: 16),
          Section(title: 'Open risk signals', child: rows.isEmpty ? const Text('No open signals.') : Column(children: [
            for (final e in rows) ListTile(
              contentPadding: EdgeInsets.zero,
              title: Text('${e['summary']}'), subtitle: Text('${e['kind']} · ${when(e['createdAt'])}'),
              trailing: Wrap(spacing: 6, children: [
                Pill('${e['severity']}', tone: toneFor(e['severity'])),
                if (e['userId'] != null) TextButton(onPressed: () => context.go('/risk/user/${e['userId']}'), child: const Text('User')),
                if (e['agreementId'] != null) TextButton(onPressed: () => context.go('/transactions/${e['agreementId']}'), child: const Text('Transaction')),
              ]),
            ),
          ])),
          const SizedBox(height: 12),
          const Section(title: 'Link protection (automatic)', child: Text('12-character codes · locked to the invited phone with a one-time code · single-use · 7-day expiry · revoke anytime. Brute-force attempts are rate-limited by WAF; look-alike domains reported by users appear above as SUSPICIOUS_LINK.')),
        ]);
      }),
    );
  }
}
