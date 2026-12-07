import 'dart:convert';
import 'package:cleer_admin/data/admin_api.dart';
import 'package:cleer_admin/ui/widgets/common.dart';
import 'package:cleer_admin/ui/widgets/kit.dart';
import 'package:cleer_admin/ui/widgets/labels.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Plain words for the codes on this panel.
const _bandWords = {'HIGH': 'Look first', 'MEDIUM': 'Look soon', 'LOW': 'Can wait'};
String riskBandWords(Object? band) => _bandWords['$band'] ?? codeWords(band);
const _outcomeWords = {'INCONCLUSIVE': 'Could not tell', 'LEGITIMATE': 'Not fraud', 'CONFIRMED_FRAUD': 'Confirmed fraud'};
const _caseStatusWords = {'OPEN': 'Still open', 'IN_PROGRESS': 'Being worked on', 'RESOLVED': 'Closed', 'UNKNOWN': 'Not found'};
const _decisionWords = {'APPROVED': 'Agreed', 'REJECTED': 'Disagreed'};

/// The warnings staff have scored, most recent first, so the team knows which to look at first.
class RiskShadowPanel extends StatelessWidget {
  const RiskShadowPanel({super.key});
  @override
  Widget build(BuildContext context) => AdminView(
    view: 'riskAssessments',
    builder: (context, value, refresh) {
      final rows = List<Map>.from(value['assessments'] ?? []);
      return KitTile(
        icon: Icons.sort,
        title: 'Which warning to look at first',
        help: 'When you score a warning, simple rules give it points: more points means look sooner. This is on trial. It is not proof of fraud, and it never blocks an account or moves money.',
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (value['partial'] == true)
              const Padding(padding: EdgeInsets.only(bottom: 10), child: KitBanner('Only the most recent scores are shown.', tone: PillTone.neutral)),
            KitTable(
              columns: const ['Priority', 'Points', 'Scored', ''],
              flex: const [3, 2, 3, 4],
              empty: 'Nothing scored yet. Press “Score it” on an open warning to add it here.',
              rows: [
                for (final row in rows)
                  KitTableRow([
                    Pill(riskBandWords(row['band']), tone: toneFor('${row['band']}')),
                    KitTable.cell('${row['priority']} of 100', strong: true),
                    KitTable.cell(when(row['createdAt']), muted: true),
                    Align(
                      alignment: Alignment.centerRight,
                      child: OutlinedButton(
                        onPressed: () => showDialog<void>(
                          context: context,
                          builder: (_) => Dialog(
                            child: SizedBox(
                              width: 650,
                              child: RiskOutcomeReview(assessmentId: row['id']),
                            ),
                          ),
                        ),
                        child: const Text('Record what happened'),
                      ),
                    ),
                  ]),
              ],
            ),
          ],
        ),
      );
    },
  );
}

class RiskOutcomeReview extends HookConsumerWidget {
  const RiskOutcomeReview({super.key, required this.assessmentId});
  final String assessmentId;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final outcome = useState('INCONCLUSIVE');
    final notes = useTextEditingController(),
        evidence = useTextEditingController();
    useListenable(notes);
    useListenable(evidence);
    final session = ref.watch(sessionProvider).value;
    final busy = useState(false);
    return SingleChildScrollView(
      padding: const EdgeInsets.all(24),
      child: AdminView(
        view: 'riskAssessment',
        params: {'id': assessmentId},
        builder: (context, value, refresh) {
          final row = Map<String, dynamic>.from(value['assessment']);
          dynamic reasons = row['reasons'];
          if (reasons is String) reasons = jsonDecode(reasons);
          final labels = List<Map>.from(value['labels'] ?? [])
            ..sort(
              (a, b) => '${b['createdAt']}'.compareTo('${a['createdAt']}') != 0
                  ? '${b['createdAt']}'.compareTo('${a['createdAt']}')
                  : '${b['id']}'.compareTo('${a['id']}'),
            );
          final reviews = List<Map>.from(value['reviews'] ?? []);
          final label = labels.isEmpty ? null : labels.first;
          return Column(
            crossAxisAlignment: CrossAxisAlignment.stretch,
            mainAxisSize: MainAxisSize.min,
            children: [
              Row(
                children: [
                  const Expanded(
                    child: Text(
                      'Record what happened',
                      style: TextStyle(fontSize: 20, fontWeight: FontWeight.w700, color: kitInk),
                    ),
                  ),
                  IconButton(
                    tooltip: 'Close',
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              const Text(
                'After a warning is closed, say whether it turned out to be fraud. A second reviewer then checks your answer. This is used later to improve the rules. It never blocks an account or moves money.',
                style: TextStyle(fontSize: 13, color: kitMuted, height: 1.35),
              ),
              const SizedBox(height: 12),
              if (value['caseStatus'] != 'RESOLVED')
                const Padding(
                  padding: EdgeInsets.only(bottom: 12),
                  child: KitBanner('This warning is not closed yet. Close it on the Problems to fix page first, then come back to record what happened.', tone: PillTone.warn),
                ),
              const KitSub('Why it got this score', first: true),
              KitFacts([
                ('Priority', Align(alignment: Alignment.centerLeft, child: Pill('${riskBandWords(row['band'])} · ${row['priority']} of 100', tone: toneFor('${row['band']}')))),
                for (final reason in reasons as List? ?? [])
                  ('+${reason['points']} points', KitFacts.text('${reason['explanation']}')),
                if (row['engineVersion'] != null) ('Rule set', Text('${row['engineVersion']}', style: const TextStyle(fontSize: 12.5, color: kitMuted))),
              ]),
              if (value['sourceCase'] is Map) ...[
                const KitSub('The warning'),
                KitFacts([
                  ('Type', KitFacts.text(codeWords(value['sourceCase']['kind']))),
                  ('Status', KitFacts.text(_caseStatusWords['${value['caseStatus']}'] ?? codeWords(value['caseStatus']))),
                  ('What was noticed', KitFacts.text('${value['sourceCase']['summary']}')),
                  if (value['sourceCase']['resolution'] != null)
                    ('How it was closed', KitFacts.text('${value['sourceCase']['resolution']}')),
                ]),
                if (value['sourceCase']['agreementId'] != null)
                  Align(
                    alignment: Alignment.centerLeft,
                    child: TextButton(
                      onPressed: () => context.go(
                        '/transactions/${value['sourceCase']['agreementId']}',
                      ),
                      child: const Text('Open the deal'),
                    ),
                  ),
              ],
              if (label != null) ...[
                const KitSub('Latest answer recorded'),
                KitFacts([
                  ('Answer', KitFacts.text(_outcomeWords['${label['outcome']}'] ?? codeWords(label['outcome']))),
                  ('Explanation', SelectableText('${label['notes']}', style: const TextStyle(fontSize: 13.5, color: kitInk))),
                  ('Evidence', SelectableText((label['evidenceRefs'] as List? ?? []).join(', '), style: const TextStyle(fontSize: 13.5, color: kitInk))),
                  ('Second checks', KitFacts.text(reviews.isEmpty ? 'None yet' : '${reviews.length}')),
                  for (final review in reviews)
                    (_decisionWords['${review['decision']}'] ?? codeWords(review['decision']), KitFacts.text('${review['reason']}')),
                ]),
                if (value['labelCurrent'] != true)
                  const Padding(
                    padding: EdgeInsets.only(top: 8),
                    child: KitBanner('The warning changed after this answer was recorded. Record a new answer below before anyone checks it.', tone: PillTone.warn),
                  ),
                const SizedBox(height: 8),
                if (session?.can('risk.manage') == true &&
                    label['reviewedById'] != session?.id)
                  Wrap(
                    spacing: 8,
                    children: [
                      for (final decision in ['APPROVED', 'REJECTED'])
                        OutlinedButton(
                          onPressed:
                              busy.value ||
                                  notes.text.trim().length < 20 ||
                                  value['caseStatus'] != 'RESOLVED' ||
                                  value['labelCurrent'] != true
                              ? null
                              : () async {
                                  busy.value = true;
                                  try {
                                    if (await runAdminAction(
                                      context,
                                      ref,
                                      'risk.reviewLabel',
                                      {
                                        'labelId': label['id'],
                                        'decision': decision,
                                        'reason': notes.text.trim(),
                                      },
                                      sensitive: true,
                                    ))
                                      refresh();
                                  } finally {
                                    if (context.mounted) busy.value = false;
                                  }
                                },
                          child: Text(
                            decision == 'APPROVED'
                                ? 'I agree with this answer'
                                : 'I disagree',
                          ),
                        ),
                    ],
                  ),
              ],
              const KitSub('Record an answer'),
              if (label != null && session?.can('risk.manage') == true && label['reviewedById'] != session?.id)
                const Padding(
                  padding: EdgeInsets.only(bottom: 10),
                  child: Text('To agree or disagree with the answer above, write your reason in the explanation box, then press the button above. To replace it, fill in everything and press “Save answer”.', style: TextStyle(fontSize: 12.5, color: kitMuted, height: 1.35)),
                ),
              DropdownButtonFormField<String>(
                initialValue: outcome.value,
                isExpanded: true,
                decoration: const InputDecoration(
                  labelText: 'What did it turn out to be?',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
                items: [
                  DropdownMenuItem(
                    value: 'INCONCLUSIVE',
                    child: Text('Could not tell'),
                  ),
                  DropdownMenuItem(
                    value: 'LEGITIMATE',
                    child: Text('Not fraud'),
                  ),
                  DropdownMenuItem(
                    value: 'CONFIRMED_FRAUD',
                    child: Text('Confirmed fraud'),
                  ),
                ],
                onChanged: busy.value
                    ? null
                    : (v) => outcome.value = v ?? 'INCONCLUSIVE',
              ),
              const SizedBox(height: 12),
              TextField(
                controller: evidence,
                enabled: !busy.value,
                maxLength: 1000,
                decoration: const InputDecoration(
                  labelText: 'Where is the proof? (deal codes, case numbers, separated by commas)',
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: notes,
                enabled: !busy.value,
                maxLength: 2000,
                minLines: 3,
                maxLines: 5,
                decoration: const InputDecoration(
                  labelText: 'Explain your answer (at least 20 characters)',
                  alignLabelWithHint: true,
                  border: OutlineInputBorder(),
                  isDense: true,
                ),
              ),
              const SizedBox(height: 12),
              FilledButton(
                onPressed:
                    busy.value ||
                        value['caseStatus'] != 'RESOLVED' ||
                        notes.text.trim().length < 20 ||
                        evidence.text.trim().isEmpty ||
                        session?.can('risk.manage') != true
                    ? null
                    : () async {
                        busy.value = true;
                        try {
                          if (await runAdminAction(context, ref, 'risk.label', {
                            'assessmentId': assessmentId,
                            'outcome': outcome.value,
                            'notes': notes.text.trim(),
                            'evidenceRefs': evidence.text
                                .split(',')
                                .map((e) => e.trim())
                                .where((e) => e.isNotEmpty)
                                .toList(),
                          }, sensitive: true))
                            refresh();
                        } finally {
                          if (context.mounted) busy.value = false;
                        }
                      },
                child: const Text('Save answer'),
              ),
            ],
          );
        },
      ),
    );
  }
}
