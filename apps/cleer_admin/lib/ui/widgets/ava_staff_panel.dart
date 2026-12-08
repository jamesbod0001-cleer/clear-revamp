import 'package:cleer_admin/data/admin_api.dart';
import 'package:cleer_admin/l10n/tr.dart';
import 'package:cleer_admin/ui/widgets/common.dart';
import 'package:cleer_admin/ui/widgets/kit.dart';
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
    return KitTile(
      icon: Icons.auto_awesome_rounded,
      tone: PillTone.info,
      title: risk ? 'Ask Ava about the open warnings' : 'Ask Ava what needs attention',
      help: 'Ava is Cleer’s AI helper. It reads a recent sample of the records and suggests what to check. It only gives advice: it cannot move money, approve an ID or block an account. Check the facts yourself before you act.',
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          TextField(
            controller: question,
            enabled: !busy.value,
            maxLength: 500,
            decoration: const InputDecoration(
              labelText: 'Your question (optional)',
              hintText: 'For example: which of these should I look at first?',
              border: OutlineInputBorder(),
              isDense: true,
            ),
          ),
          Align(
            alignment: Alignment.centerLeft,
            child: FilledButton.icon(
            icon: const Icon(Icons.auto_awesome_rounded, size: 18),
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
          )),
          if (busy.value)
            const Padding(
              padding: EdgeInsets.only(top: 12),
              child: LinearProgressIndicator(minHeight: 2),
            ),
          if (error.value != null)
            Padding(
              padding: const EdgeInsets.only(top: 12),
              child: KitBanner(error.value!, tone: PillTone.bad),
            ),
          if (result.value != null) ...[
            const SizedBox(height: 12),
            KitBanner(
              result.value!['mode'] == 'AI' ? 'Written by AI. A person must check it before acting.' : 'Ava is not available right now. This is a basic summary without AI.',
              tone: result.value!['mode'] == 'AI' ? PillTone.info : PillTone.warn,
            ),
            const SizedBox(height: 10),
            SelectableText('${result.value!['summary']}', style: const TextStyle(fontSize: 13.5, color: kitInk, height: 1.4)),
            if ((result.value!['checks'] as List? ?? []).isNotEmpty) const KitSub('What to check'),
            for (final line in result.value!['checks'] as List? ?? [])
              Padding(
                padding: const EdgeInsets.only(bottom: 6),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Padding(padding: EdgeInsets.only(top: 2, right: 8), child: Icon(Icons.check_box_outline_blank, size: 16, color: kitMuted)),
                  Expanded(child: Text('$line', style: const TextStyle(fontSize: 13.5, color: kitInk, height: 1.35))),
                ]),
              ),
            const SizedBox(height: 8),
            Text(
              tr.basedOnRecordsReadAt('${result.value!['recordCount']}', '${when(result.value!['sampledAt'])}'),
              style: const TextStyle(fontSize: 12.5, color: kitMuted),
            ),
            if (result.value!['truncated'] == true)
              Padding(padding: const EdgeInsets.only(top: 8), child: KitBanner(tr.avaSnapshotPartial, tone: PillTone.warn)),
            if ((result.value!['sourceIds'] as List? ?? []).isNotEmpty)
              Padding(
                padding: const EdgeInsets.only(top: 6),
                child: SelectableText(
                  'Records used: ${(result.value!['sourceIds'] as List).join(', ')}',
                  style: const TextStyle(fontSize: 12, color: kitMuted),
                ),
              ),
          ],
        ],
      ),
    );
  }
}
