import 'package:cleer_admin/data/admin_api.dart';
import 'package:cleer_admin/l10n/tr.dart';
import 'package:cleer_admin/ui/widgets/common.dart';
import 'package:cleer_admin/ui/widgets/kit.dart';
import 'package:cleer_admin/ui/widgets/labels.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

// Words for the outcome codes the assistant returns.
const _outcomes = {'HUMAN_REVIEW': 'A person needs to decide', 'NEEDS_REVIEW': 'A person needs to decide', 'REFUND_BUYER': 'Refund the buyer', 'RELEASE_TO_SELLER': 'Release the money to the seller', 'SPLIT': 'Split the money'};
const _head = TextStyle(fontSize: 13.5, fontWeight: FontWeight.w600, color: kitInk);
const _body = TextStyle(fontSize: 13.5, color: kitInk, height: 1.4);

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
    return KitTile(
      icon: Icons.auto_awesome,
      tone: PillTone.info,
      title: 'Ask Ava about this dispute',
      help: 'Ava, the AI assistant, reads the evidence and sums it up. She cannot change the dispute or move money. Check the evidence yourself before you decide.',
      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      TextField(controller: question, maxLength: 500, decoration: InputDecoration(labelText: tr.copilotQuestion, hintText: tr.copilotDefaultQuestion, border: const OutlineInputBorder(), isDense: true)),
      FilledButton.icon(onPressed: answer?.isLoading == true ? null : () {
        submitted.value = question.text.trim().isEmpty ? tr.copilotDefaultQuestion : question.text.trim();
        ref.invalidate(viewProvider(vk('disputeCopilot', {'id': disputeId, 'question': submitted.value})));
      }, icon: const Icon(Icons.auto_awesome), label: Text(tr.reviewEvidence)),
      if (answer != null) Padding(padding: const EdgeInsets.only(top: 12), child: answer.when(
        loading: () => const LinearProgressIndicator(), error: (e, _) => KitBanner('$e', tone: PillTone.bad),
        data: (value) {
          final data = Map<String, dynamic>.from(value);
          final missing = List<String>.from(data['missingEvidence'] ?? []);
          final questions = List<String>.from(data['questions'] ?? []);
          return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Pill(data['mode'] == 'AI' ? 'Written by AI · a person must check it' : 'Automatic summary · the AI was not available', tone: PillTone.info),
            const SizedBox(height: 8), Text('${data['summary']}', style: _body), const SizedBox(height: 10),
            Text('Ava’s suggestion: ${_outcomes['${data['suggestedDecision']}'] ?? codeWords(data['suggestedDecision'])}', style: _head),
            if (data['chainOk'] == false) const Padding(padding: EdgeInsets.only(top: 8), child: KitBanner('The delivery record may have been changed. Look into it before you decide.', tone: PillTone.bad)),
            if (missing.isNotEmpty) ...[
              const SizedBox(height: 10), const Text('Evidence that is missing', style: _head),
              for (final line in missing) Padding(padding: const EdgeInsets.only(top: 4), child: Text('• $line', style: _body)),
            ],
            if (onDraftRequest != null && missing.isNotEmpty)
              Padding(padding: const EdgeInsets.only(top: 8), child: OutlinedButton(
                onPressed: () => onDraftRequest!(missing.join('\n')),
                child: Text(tr.draftEvidenceRequest),
              )),
            if (questions.isNotEmpty) ...[
              const SizedBox(height: 10), const Text('Questions to check', style: _head),
              for (final line in questions) Padding(padding: const EdgeInsets.only(top: 4), child: Text('• $line', style: _body)),
            ],
            if ((data['sourceIds'] as List?)?.isNotEmpty == true) Padding(padding: const EdgeInsets.only(top: 10), child: Text('Records Ava used: ${(data['sourceIds'] as List).join(', ')}', style: const TextStyle(fontSize: 11.5, color: kitMuted))),
          ]);
        },
      )),
    ]));
  }
}
