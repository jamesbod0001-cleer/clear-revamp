import 'package:cleer_admin/data/admin_api.dart';
import 'package:cleer_admin/l10n/tr.dart';
import 'package:cleer_admin/ui/widgets/common.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class DisputeCopilot extends HookConsumerWidget {
  const DisputeCopilot({super.key, required this.disputeId, this.onDraftRequest});
  final String disputeId;
  final ValueChanged<String>? onDraftRequest;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final question = useTextEditingController();
    final submitted = useState<String?>(null);
    final key = vk('disputeCopilot', {'id': disputeId, 'question': submitted.value});
    final answer = submitted.value == null ? null : ref.watch(viewProvider(key));
    return Section(title: tr.disputeCopilot, child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(tr.copilotReadOnlyExplanation), const SizedBox(height: 12),
      TextField(controller: question, maxLength: 500, decoration: InputDecoration(labelText: tr.copilotQuestion, hintText: tr.copilotDefaultQuestion, border: const OutlineInputBorder())),
      FilledButton.icon(onPressed: answer?.isLoading == true ? null : () {
        submitted.value = question.text.trim().isEmpty ? tr.copilotDefaultQuestion : question.text.trim();
        ref.invalidate(viewProvider(vk('disputeCopilot', {'id': disputeId, 'question': submitted.value})));
      }, icon: const Icon(Icons.auto_awesome), label: Text(tr.reviewEvidence)),
      if (answer != null) Padding(padding: const EdgeInsets.only(top: 12), child: answer.when(
        loading: () => const LinearProgressIndicator(), error: (e, _) => Text('$e'),
        data: (value) {
          final data = Map<String, dynamic>.from(value);
          final missing = List<String>.from(data['missingEvidence'] ?? []);
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Pill(data['mode'] == 'AI' ? tr.aiDraft : tr.rulesFallback, tone: PillTone.info),
            const SizedBox(height: 8), Text('${data['summary']}'), const SizedBox(height: 10),
            Text('${tr.suggestedOutcome}: ${data['suggestedDecision']}', style: Theme.of(context).textTheme.titleSmall),
            if (data['chainOk'] == false) Text(tr.proofChainNeedsReview, style: TextStyle(color: Theme.of(context).colorScheme.error)),
            const SizedBox(height: 8), Text(tr.missingEvidence, style: Theme.of(context).textTheme.titleSmall),
            for (final line in missing) Padding(padding: const EdgeInsets.only(top: 4), child: Text('• $line')),
            if (onDraftRequest != null && missing.isNotEmpty)
              OutlinedButton(
                onPressed: () => onDraftRequest!(missing.join('\n')),
                child: Text(tr.draftEvidenceRequest),
              ),
            const SizedBox(height: 8), Text(tr.questionsForParties, style: Theme.of(context).textTheme.titleSmall),
            for (final line in List<String>.from(data['questions'] ?? [])) Padding(padding: const EdgeInsets.only(top: 4), child: Text('• $line')),
            if ((data['sourceIds'] as List?)?.isNotEmpty == true) Padding(padding: const EdgeInsets.only(top: 8), child: Text('${tr.evidenceReferences}: ${(data['sourceIds'] as List).join(', ')}')),
          ]);
        },
      )),
    ]));
  }
}
