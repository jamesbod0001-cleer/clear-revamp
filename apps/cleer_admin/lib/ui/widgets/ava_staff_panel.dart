import 'package:cleer_admin/data/admin_api.dart';
import 'package:cleer_admin/l10n/tr.dart';
import 'package:cleer_admin/ui/widgets/common.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class AvaStaffPanel extends HookConsumerWidget {
  const AvaStaffPanel({super.key, required this.risk});
  final bool risk;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final session = ref.watch(sessionProvider).value;
    final permitted = risk
        ? session?.can('risk.manage') == true
        : session?.can('refund.issue') == true ||
              session?.can('payout.retry') == true;
    final question = useTextEditingController();
    final busy = useState(false);
    final result = useState<Map<String, dynamic>?>(null);
    final error = useState<String?>(null);
    if (!permitted) return const SizedBox.shrink();
    return Section(
      title: risk ? tr.avaRiskAssistant : tr.avaOperationsAssistant,
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(tr.avaStaffReviewNotice),
          const SizedBox(height: 12),
          TextField(
            controller: question,
            enabled: !busy.value,
            maxLength: 500,
            decoration: InputDecoration(
              labelText: tr.avaReviewQuestion,
              border: const OutlineInputBorder(),
            ),
          ),
          FilledButton.icon(
            icon: const Icon(Icons.auto_awesome_rounded),
            label: Text(tr.avaReviewSnapshot),
            onPressed: busy.value
                ? null
                : () async {
                    if (busy.value) return;
                    busy.value = true;
                    result.value = null;
                    error.value = null;
                    try {
                      final response = await ref
                          .read(adminApiProvider)
                          .query(risk ? 'avaRisk' : 'avaOperations', {
                            if (question.text.trim().isNotEmpty)
                              'question': question.text.trim(),
                          });
                      if (context.mounted)
                        result.value = Map<String, dynamic>.from(response);
                    } catch (e) {
                      if (context.mounted)
                        error.value = e is AdminError
                            ? e.message
                            : tr.avaUnavailable;
                    } finally {
                      if (context.mounted) busy.value = false;
                    }
                  },
          ),
          if (busy.value)
            const Padding(
              padding: EdgeInsets.only(top: 12),
              child: LinearProgressIndicator(),
            ),
          if (error.value != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: Text(error.value!),
            ),
          if (result.value != null) ...[
            const SizedBox(height: 12),
            Text(
              result.value!['mode'] == 'AI' ? tr.aiDraft : tr.avaUnavailable,
              style: Theme.of(context).textTheme.titleSmall,
            ),
            const SizedBox(height: 8),
            SelectableText('${result.value!['summary']}'),
            for (final line in result.value!['checks'] as List? ?? [])
              Padding(
                padding: const EdgeInsets.only(top: 8),
                child: Text('• $line'),
              ),
            const SizedBox(height: 8),
            Text(
              '${tr.avaSnapshotAt}: ${when(result.value!['sampledAt'])} · ${result.value!['recordCount']}',
            ),
            if (result.value!['truncated'] == true) Text(tr.avaSnapshotPartial),
            if ((result.value!['sourceIds'] as List? ?? []).isNotEmpty)
              Text(
                '${tr.evidenceReferences}: ${(result.value!['sourceIds'] as List).join(', ')}',
              ),
          ],
        ],
      ),
    );
  }
}
