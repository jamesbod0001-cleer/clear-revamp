import 'dart:convert';
import 'package:amplify_flutter/amplify_flutter.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/preview/guest_gate.dart';
import 'package:cleer/ui/core/localization/user_error.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

final avaDraftServiceProvider =
    Provider<Future<Map<String, dynamic>> Function(String, String)>(
      (ref) => (agent, prompt) async {
        final response = await Amplify.API
            .mutate(
              request: GraphQLRequest<String>(
                document:
                    r'mutation Ava($agent: String!, $prompt: String!) { askAvaAgent(agent: $agent, prompt: $prompt) }',
                variables: {'agent': agent, 'prompt': prompt},
                authorizationMode: APIAuthorizationType.userPools,
              ),
            )
            .response;
        if (response.errors.isNotEmpty || response.data == null)
          throw StateError('Ava request failed');
        dynamic value = (jsonDecode(response.data!) as Map)['askAvaAgent'];
        for (var i = 0; value is String && i < 3; i++) {
          value = jsonDecode(value);
        }
        if (value is! Map || value['requiresReview'] != true)
          throw const FormatException('Invalid Ava response');
        return Map<String, dynamic>.from(value);
      },
    );

class AvaDraftButton extends ConsumerWidget {
  const AvaDraftButton({
    super.key,
    required this.agent,
    this.initialPrompt = '',
    this.promptBuilder,
    this.factsBuilder,
    this.onUse,
  });
  final String agent, initialPrompt;
  final String Function()? promptBuilder;

  /// Details the customer already entered (amount, category, date). Sent with the request so Ava doesn't ask
  /// for them again, but not shown in the editable box.
  final String Function()? factsBuilder;
  final ValueChanged<String>? onUse;
  @override
  Widget build(BuildContext context, WidgetRef ref) => Align(
    alignment: Alignment.centerLeft,
    child: TextButton.icon(
      icon: const Icon(Icons.auto_awesome_rounded, size: 18),
      label: Text(tr.draftWithAva),
      onPressed: () => guestGuard(
        context,
        ref,
        () => showModalBottomSheet<void>(
          context: context,
          isScrollControlled: true,
          useSafeArea: true,
          builder: (_) => AvaDraftSheet(
            agent: agent,
            initialPrompt: promptBuilder?.call() ?? initialPrompt,
            facts: factsBuilder?.call() ?? '',
            onUse: onUse,
          ),
        ),
      ),
    ),
  );
}

class AvaDraftSheet extends HookConsumerWidget {
  const AvaDraftSheet({
    super.key,
    required this.agent,
    this.initialPrompt = '',
    this.facts = '',
    this.onUse,
  });
  final String agent, initialPrompt, facts;
  final ValueChanged<String>? onUse;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final prompt = useTextEditingController(text: initialPrompt);
    useListenable(prompt);
    final busy = useState(false), accepted = useState(false);
    final response = useState<Map<String, dynamic>?>(null);
    final error = useState<String?>(null);
    final selected = useState(0);
    // Agreement descriptions come back as options (short, detailed, checklist); the customer picks one.
    final options = [
      for (final o in (response.value?['options'] as List? ?? const []))
        if (o is Map && o['text'] is String && (o['text'] as String).isNotEmpty)
          (label: '${o['label'] ?? ''}', text: o['text'] as String),
    ];
    final draft = options.isNotEmpty
        ? options[selected.value.clamp(0, options.length - 1)].text
        : response.value?['draft'] as String? ?? '';
    return SingleChildScrollView(
      padding: EdgeInsets.fromLTRB(
        24,
        24,
        24,
        MediaQuery.viewInsetsOf(context).bottom + 24,
      ),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        mainAxisSize: MainAxisSize.min,
        children: [
          Row(
            children: [
              const Icon(Icons.auto_awesome_rounded, color: AppColors.success),
              const SizedBox(width: 10),
              Expanded(
                child: Text(
                  tr.draftWithAva,
                  style: Theme.of(context).textTheme.titleLarge,
                ),
              ),
              IconButton(
                onPressed: () => Navigator.pop(context),
                icon: const Icon(Icons.close),
              ),
            ],
          ),
          const SizedBox(height: 8),
          Text(tr.avaDraftReviewNotice),
          const SizedBox(height: 16),
          TextField(
            controller: prompt,
            enabled: !busy.value,
            onChanged: (_) {
              response.value = null;
              accepted.value = false;
              error.value = null;
            },
            maxLength: 2000,
            minLines: 3,
            maxLines: 6,
            decoration: InputDecoration(
              labelText: agent == 'AGREEMENT'
                  ? tr.avaYourDescription
                  : tr.avaDescribeTask,
              helperText: agent == 'AGREEMENT' && prompt.text.trim().isEmpty
                  ? tr.avaWriteFirst
                  : null,
              helperMaxLines: 3,
              border: const OutlineInputBorder(),
            ),
          ),
          const SizedBox(height: 12),
          FilledButton.icon(
            icon: const Icon(Icons.auto_awesome_rounded),
            label: Text(
              busy.value
                  ? tr.avaPreparingDraft
                  : agent == 'AGREEMENT'
                  ? tr.avaImproveDescription
                  : tr.avaGenerateDraft,
            ),
            onPressed: busy.value || prompt.text.trim().isEmpty
                ? null
                : () async {
                    if (busy.value) return;
                    busy.value = true;
                    error.value = null;
                    response.value = null;
                    accepted.value = false;
                    selected.value = 0;
                    try {
                      final answer = await ref.read(avaDraftServiceProvider)(
                        agent,
                        [
                          prompt.text.trim(),
                          if (facts.isNotEmpty)
                            'Details already set in the app: $facts',
                        ].where((s) => s.isNotEmpty).join('\n'),
                      );
                      if (context.mounted) response.value = answer;
                    } catch (e) {
                      if (context.mounted) error.value = userErrorText(e);
                    } finally {
                      if (context.mounted) busy.value = false;
                    }
                  },
          ),
          if (busy.value)
            const Padding(
              padding: EdgeInsets.only(top: 16),
              child: LinearProgressIndicator(),
            ),
          if (error.value != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(
                error.value!,
                style: const TextStyle(color: AppColors.error),
              ),
            ),
          if (response.value != null) ...[
            const SizedBox(height: 16),
            Text(
              response.value!['mode'] == 'AI'
                  ? tr.avaAiDraft
                  : tr.avaUnavailable,
              style: const TextStyle(fontWeight: FontWeight.w600),
            ),
            const SizedBox(height: 8),
            Text('${response.value!['summary']}'),
            if (options.length > 1) ...[
              const SizedBox(height: 12),
              Text(
                tr.avaChooseOption,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
              for (final (i, option) in options.indexed)
                Padding(
                  padding: const EdgeInsets.only(top: 8),
                  child: InkWell(
                    borderRadius: BorderRadius.circular(12),
                    onTap: () {
                      selected.value = i;
                      accepted.value = false;
                    },
                    child: Container(
                      padding: const EdgeInsets.all(12),
                      decoration: BoxDecoration(
                        borderRadius: BorderRadius.circular(12),
                        border: Border.all(
                          color: selected.value == i
                              ? AppColors.success
                              : AppColors.outline,
                          width: selected.value == i ? 2 : 1,
                        ),
                      ),
                      child: Row(
                        crossAxisAlignment: CrossAxisAlignment.start,
                        children: [
                          Icon(
                            selected.value == i
                                ? Icons.radio_button_checked
                                : Icons.radio_button_off,
                            color: selected.value == i
                                ? AppColors.success
                                : AppColors.outline,
                            semanticLabel: option.label,
                          ),
                          const SizedBox(width: 10),
                          Expanded(
                            child: Column(
                              crossAxisAlignment: CrossAxisAlignment.start,
                              children: [
                                Text(
                                  option.label,
                                  style: const TextStyle(
                                    fontWeight: FontWeight.w600,
                                  ),
                                ),
                                const SizedBox(height: 4),
                                Text(option.text),
                              ],
                            ),
                          ),
                        ],
                      ),
                    ),
                  ),
                ),
            ] else if (draft.isNotEmpty) ...[
              const SizedBox(height: 12),
              SelectableText(draft),
            ],
            if ((response.value!['checks'] as List? ?? []).isNotEmpty &&
                options.length > 1) ...[
              const SizedBox(height: 12),
              Text(
                tr.avaThingsToConfirm,
                style: const TextStyle(fontWeight: FontWeight.w600),
              ),
            ],
            for (final check in response.value!['checks'] as List? ?? [])
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text('• $check'),
              ),
            if (response.value!['mode'] == 'AI' && draft.isNotEmpty) ...[
              CheckboxListTile(
                contentPadding: EdgeInsets.zero,
                title: Text(tr.avaReviewedDraft),
                value: accepted.value,
                onChanged: (v) => accepted.value = v ?? false,
              ),
              FilledButton(
                onPressed: !accepted.value
                    ? null
                    : () async {
                        if (onUse != null) {
                          onUse!(draft);
                          Navigator.pop(context);
                        } else {
                          await Clipboard.setData(ClipboardData(text: draft));
                          if (context.mounted)
                            ScaffoldMessenger.of(context).showSnackBar(
                              SnackBar(content: Text(tr.avaDraftCopied)),
                            );
                        }
                      },
                child: Text(
                  onUse == null
                      ? tr.avaCopyDraft
                      : agent == 'AGREEMENT'
                      ? tr.avaUseDescription
                      : tr.avaUseDraft,
                ),
              ),
            ],
          ],
        ],
      ),
    );
  }
}
