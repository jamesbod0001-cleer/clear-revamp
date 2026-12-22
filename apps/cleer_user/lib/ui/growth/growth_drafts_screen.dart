import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/growth/growth_api.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Growth · drafts to approve (prototype wg3). The assistant's drafted messages for this shop, from vendor-ai.
/// Approve records the seller's yes (sellerApprove); Cleer staff still check it before anything is queued.
/// Reject cancels the draft. Drafts the seller already approved show as waiting for Cleer.
class GrowthDraftsScreen extends HookConsumerWidget {
  const GrowthDraftsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(vendorStatusProvider);
    final busy = useState<String?>(null);
    Future<void> decide(String id, bool approve) async {
      busy.value = id;
      try {
        await ref.read(vendorAiApiProvider).call(approve ? 'sellerApprove' : 'cancel', {'id': id});
        if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(approve ? tr.wgxApprovedToast : tr.wgxRejectedToast)));
      } catch (_) {
        if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr.wgxLoadFailed)));
      } finally {
        busy.value = null;
        ref.invalidate(vendorStatusProvider);
      }
    }

    return Scaffold(
      backgroundColor: AppColors.surfaceMuted,
      appBar: AppBar(backgroundColor: AppColors.surfaceMuted, title: Text(tr.wgxDraftsTitle)),
      body: status.when(
        loading: () => const Center(child: CircularProgressIndicator(color: AppColors.brandDeep)),
        error: (_, _) => Center(child: Text(tr.wgxLoadFailed)),
        data: (s) {
          if (s == null) return Padding(padding: const EdgeInsets.all(24), child: KitBanner(text: tr.wgxAssistantOff, tone: KitTone.neutral));
          final drafts = campaignsOf(s).where((c) => c['status'] == 'DRAFT').toList();
          if (drafts.isEmpty) return Center(child: Text(tr.wgxDraftsNone));
          return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
            for (final c in drafts) ...[
              KitCard(
                key: ValueKey('wgx-draft-${c['id']}'),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Text('${c['preview'] ?? ''}'),
                  const Gap(8),
                  Text(tr.wgxSendsAt(wat(c['dueAt'])), style: const TextStyle(color: AppColors.grey600, fontSize: 12)),
                  const Gap(10),
                  if (c['sellerApprovedAt'] != null) ...[
                    KitBanner(text: tr.wgxApprovedByYou, tone: KitTone.good),
                    const Gap(8),
                    Align(alignment: Alignment.centerLeft, child: TextButton(
                      onPressed: () async {
                        await Clipboard.setData(ClipboardData(text: '${c['preview'] ?? ''}'));
                        if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr.wgxCopied)));
                      },
                      child: Text(tr.wgxCopyText),
                    )),
                  ] else ...[
                    KitBanner(title: tr.wgxDraftWaiting, text: tr.wgxDraftWaitingBody, tone: KitTone.warn),
                    const Gap(8),
                    Row(children: [
                      Expanded(child: FilledButton(
                        key: ValueKey('wgx-approve-${c['id']}'),
                        onPressed: busy.value != null ? null : () => decide('${c['id']}', true),
                        child: Text(tr.wgxApprove),
                      )),
                      const Gap(8),
                      Expanded(child: OutlinedButton(
                        key: ValueKey('wgx-reject-${c['id']}'),
                        style: OutlinedButton.styleFrom(foregroundColor: AppColors.error),
                        onPressed: busy.value != null ? null : () => decide('${c['id']}', false),
                        child: Text(tr.wgxReject),
                      )),
                    ]),
                  ],
                ]),
              ),
              const Gap(10),
            ],
          ]);
        },
      ),
    );
  }
}
