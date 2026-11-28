import 'dart:convert';
import 'package:cleer_admin/data/admin_api.dart';
import 'package:cleer_admin/l10n/tr.dart';
import 'package:cleer_admin/ui/widgets/common.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class RiskShadowPanel extends StatelessWidget {
  const RiskShadowPanel({super.key});
  @override
  Widget build(BuildContext context) => AdminView(
    view: 'riskAssessments',
    builder: (context, value, refresh) {
      final rows = List<Map>.from(value['assessments'] ?? []);
      return Section(
        title: tr.shadowRiskTitle,
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            Text(tr.shadowRiskExplanation),
            const SizedBox(height: 12),
            if (value['partial'] == true) Text(tr.shadowRiskPartial),
            if (rows.isEmpty) Text(tr.shadowRiskEmpty),
            for (final row in rows)
              ListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(
                  '${row['band']} · ${tr.reviewPriority} ${row['priority']}',
                ),
                subtitle: Text(
                  '${row['engineVersion']} · ${when(row['createdAt'])}',
                ),
                trailing: OutlinedButton(
                  onPressed: () => showDialog<void>(
                    context: context,
                    builder: (_) => Dialog(
                      child: SizedBox(
                        width: 650,
                        child: RiskOutcomeReview(assessmentId: row['id']),
                      ),
                    ),
                  ),
                  child: Text(tr.reviewOutcome),
                ),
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
                  Expanded(
                    child: Text(
                      tr.reviewOutcome,
                      style: Theme.of(context).textTheme.titleLarge,
                    ),
                  ),
                  IconButton(
                    onPressed: () => Navigator.pop(context),
                    icon: const Icon(Icons.close),
                  ),
                ],
              ),
              Text(tr.shadowRiskExplanation),
              const SizedBox(height: 12),
              Text('${tr.reviewPriority}: ${row['priority']} · ${row['band']}'),
              for (final reason in reasons as List? ?? [])
                Padding(
                  padding: const EdgeInsets.only(top: 6),
                  child: Text(
                    '${reason['code']}: ${reason['explanation']} (+${reason['points']})',
                  ),
                ),
              const SizedBox(height: 16),
              Text(tr.riskLabelInstructions),
              if (value['sourceCase'] is Map) ...[
                const SizedBox(height: 12),
                Text('${value['sourceCase']['kind']} · ${value['caseStatus']}'),
                Text('${value['sourceCase']['summary']}'),
                if (value['sourceCase']['resolution'] != null)
                  Text(
                    '${tr.recordedOutcome}: ${value['sourceCase']['resolution']}',
                  ),
                if (value['sourceCase']['agreementId'] != null)
                  TextButton(
                    onPressed: () => context.go(
                      '/transactions/${value['sourceCase']['agreementId']}',
                    ),
                    child: Text(tr.transaction),
                  ),
              ],
              if (label != null) ...[
                const SizedBox(height: 12),
                Text('${tr.recordedOutcome}: ${label['outcome']}'),
                Text('${tr.independentReviews}: ${reviews.length}'),
                SelectableText('${label['notes']}'),
                SelectableText(
                  (label['evidenceRefs'] as List? ?? []).join(', '),
                ),
                if (value['labelCurrent'] != true) Text(tr.riskOutcomeStale),
                for (final review in reviews)
                  Text('${review['decision']}: ${review['reason']}'),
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
                                ? tr.confirmOutcome
                                : tr.rejectOutcome,
                          ),
                        ),
                    ],
                  ),
              ],
              const SizedBox(height: 12),
              DropdownButtonFormField<String>(
                initialValue: outcome.value,
                decoration: InputDecoration(
                  labelText: tr.recordedOutcome,
                  border: const OutlineInputBorder(),
                ),
                items: [
                  DropdownMenuItem(
                    value: 'INCONCLUSIVE',
                    child: Text(tr.riskInconclusive),
                  ),
                  DropdownMenuItem(
                    value: 'LEGITIMATE',
                    child: Text(tr.riskLegitimate),
                  ),
                  DropdownMenuItem(
                    value: 'CONFIRMED_FRAUD',
                    child: Text(tr.riskConfirmedFraud),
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
                decoration: InputDecoration(
                  labelText: tr.riskEvidenceReferences,
                  border: const OutlineInputBorder(),
                ),
              ),
              const SizedBox(height: 12),
              TextField(
                controller: notes,
                enabled: !busy.value,
                maxLength: 2000,
                minLines: 3,
                maxLines: 5,
                decoration: InputDecoration(
                  labelText: tr.riskOutcomeReason,
                  border: const OutlineInputBorder(),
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
                child: Text(tr.saveRiskOutcome),
              ),
            ],
          );
        },
      ),
    );
  }
}
