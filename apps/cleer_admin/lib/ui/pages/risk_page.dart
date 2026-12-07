import 'package:cleer_admin/ui/widgets/risk_shadow_panel.dart';
import 'package:cleer_admin/data/admin_api.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:cleer_admin/ui/widgets/ava_staff_panel.dart';
import 'package:cleer_admin/l10n/tr.dart';
import 'package:cleer_admin/ui/widgets/common.dart';
import 'package:cleer_admin/ui/widgets/kit.dart';
import 'package:cleer_admin/ui/widgets/labels.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:go_router/go_router.dart';

const _riskKinds = {'SUSPICIOUS_LINK', 'DUPLICATE_ACCOUNT', 'LIMIT_BREACH', 'ACCOUNT_TAKEOVER', 'IDENTITY_LIVENESS_FAILED', 'NAME_MISMATCH', 'CHARGEBACK'};

const _gap = SizedBox(height: 12);

/// The kinds of fraud warning, in plain words: (short name, what it means).
const _kindWords = <String, (String, String)>{
  'SUSPICIOUS_LINK': ('Suspicious link', 'Someone shared a link or website that looks like a scam.'),
  'DUPLICATE_ACCOUNT': ('Duplicate account', 'The same person seems to have more than one account.'),
  'LIMIT_BREACH': ('Over the limit', 'Someone tried to move more money than their account allows.'),
  'ACCOUNT_TAKEOVER': ('Account takeover', 'Someone else may have got into a customer’s account.'),
  'IDENTITY_LIVENESS_FAILED': ('Failed selfie check', 'The selfie did not look like a real, live person.'),
  'NAME_MISMATCH': ('Name mismatch', 'The name on the ID or bank account does not match the account.'),
  'CHARGEBACK': ('Card payment reversed', 'A bank took a card payment back from Cleer.'),
};
String _kind(Object? code) => _kindWords['$code']?.$1 ?? codeWords(code);

const _urgencyWords = {'HIGH': 'Urgent', 'MEDIUM': 'Soon', 'LOW': 'Can wait'};
String _urgency(Object? code) => _urgencyWords['$code'] ?? codeWords(code);
int _sev(Object? s) => switch (s) { 'HIGH' => 3, 'MEDIUM' => 2, _ => 1 };

/// Fraud warnings (scam links, duplicate accounts, takeovers and the like) and a way to open any customer's account controls.
class RiskPage extends HookConsumerWidget {
  const RiskPage({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final c = useTextEditingController();
    final kind = useState('ALL');
    final canManage = ref.watch(sessionProvider).value?.can('risk.manage') == true;
    void open(String v) { if (v.trim().isNotEmpty) context.go('/risk/user/${v.trim()}'); }
    return PageScaffold(
      title: tr.riskLinks,
      subtitle: 'Warnings that an account or a deal may be fraud. Check each one, then open the customer or the deal to act on it.',
      actions: [
        SizedBox(width: 300, child: TextField(
          controller: c, onSubmitted: open,
          decoration: InputDecoration(
            isDense: true, filled: true, fillColor: Colors.white, border: const OutlineInputBorder(),
            prefixIcon: const Icon(Icons.person_search),
            hintText: 'Customer ID',
            suffixIcon: IconButton(tooltip: 'Open account controls', icon: const Icon(Icons.arrow_forward), onPressed: () => open(c.text)),
          ),
        )),
      ],
      child: AdminView(view: 'exceptions', params: const {'status': 'OPEN'}, builder: (context, d, _) {
        final all = List<Map>.from(d).where((e) => _riskKinds.contains(e['kind'])).toList()
          ..sort((a, b) => _sev(b['severity']) != _sev(a['severity']) ? _sev(b['severity']) - _sev(a['severity']) : '${a['createdAt'] ?? ''}'.compareTo('${b['createdAt'] ?? ''}'));
        final byKind = <String, int>{};
        for (final r in all) { byKind[r['kind']] = (byKind[r['kind']] ?? 0) + 1; }
        final rows = all.where((e) => kind.value == 'ALL' || e['kind'] == kind.value).toList();
        final urgent = all.where((e) => e['severity'] == 'HIGH').length;
        final people = {for (final e in all) if (e['userId'] != null) e['userId']}.length;
        return ListView(padding: const EdgeInsets.only(bottom: 24), children: [
          KitRow(perRow: 3, children: [
            KitStat(label: 'Open warnings', value: '${all.length}', hint: 'Waiting for someone to check', icon: Icons.shield_outlined, tone: all.isEmpty ? PillTone.good : PillTone.warn),
            KitStat(label: 'Urgent', value: '$urgent', hint: 'Check these first', icon: Icons.priority_high, tone: urgent > 0 ? PillTone.bad : PillTone.neutral),
            KitStat(label: 'Customers involved', value: '$people', hint: 'Accounts named in a warning', icon: Icons.people_outline),
          ]),
          _gap,
          Align(alignment: Alignment.centerLeft, child: KitSwitch<String>(
            options: {'ALL': 'All types', for (final k in _riskKinds) k: _kind(k)},
            counts: byKind,
            value: kind.value, onChanged: (v) => kind.value = v,
          )),
          _gap,
          KitTile(
            icon: Icons.report_gmailerrorred, tone: all.isEmpty ? PillTone.good : PillTone.warn,
            title: 'Open warnings (${rows.length})',
            help: kind.value != 'ALL' && _kindWords[kind.value] != null
                ? '${_kindWords[kind.value]!.$2} Urgent ones are listed first.'
                : 'Things Cleer noticed that could be fraud. Urgent ones are listed first. To close a warning, go to Problems to fix.',
            child: KitTable(
              columns: const ['What was noticed', 'Type', 'How urgent', 'When', ''],
              flex: const [7, 3, 2, 2, 6],
              empty: all.isEmpty ? 'No open fraud warnings. Nothing to check.' : 'No open warnings of this type.',
              rows: [
                for (final e in rows)
                  KitTableRow([
                    KitTable.cell('${e['summary']}', strong: true, lines: 4),
                    KitTable.cell(_kind(e['kind'])),
                    Pill(_urgency(e['severity']), tone: toneFor('${e['severity']}')),
                    KitTable.cell(when(e['createdAt']), muted: true),
                    Wrap(spacing: 6, runSpacing: 4, alignment: MediaQuery.sizeOf(context).width < 760 ? WrapAlignment.start : WrapAlignment.end, children: [
                      if (e['userId'] != null) OutlinedButton(onPressed: () => context.go('/risk/user/${e['userId']}'), child: const Text('Account controls')),
                      if (e['agreementId'] != null) OutlinedButton(onPressed: () => context.go('/transactions/${e['agreementId']}'), child: const Text('Open deal')),
                      if (canManage) Tooltip(
                        message: 'Give this warning points so the team knows how soon to look at it. It does not block anyone.',
                        child: TextButton(onPressed: () async { if (await runAdminAction(context, ref, 'risk.assess', {'exceptionId': e['id']}, sensitive: true)) ref.invalidate(viewProvider(vk('riskAssessments'))); }, child: const Text('Score it')),
                      ),
                    ]),
                  ]),
              ],
            ),
          ),
          _gap,
          const RiskShadowPanel(),
          _gap,
          const AvaStaffPanel(risk: true),
          _gap,
          KitTile(
            icon: Icons.link, tone: PillTone.good,
            title: 'How invite links are protected',
            help: 'This happens by itself. There is nothing to do here.',
            child: Column(children: [
              for (final line in const [
                'Each invite code is 12 characters long and works only once.',
                'It only opens on the phone that was invited, after a one-time code is sent to that phone.',
                'It stops working after 7 days, and the sender can cancel it at any time.',
                'Repeated guessing is blocked. If a customer reports a fake website that copies Cleer, it appears above as “Suspicious link”.',
              ])
                Padding(padding: const EdgeInsets.only(bottom: 6), child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Padding(padding: const EdgeInsets.only(top: 1, right: 8), child: Icon(Icons.check_circle, size: 16, color: kitTone(PillTone.good).$2)),
                  Expanded(child: Text(line, style: const TextStyle(fontSize: 13.5, color: kitInk, height: 1.35))),
                ])),
            ]),
          ),
        ]);
      }),
    );
  }
}
