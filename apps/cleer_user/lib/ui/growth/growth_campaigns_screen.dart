import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/growth/growth_api.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

String _status(Object? s) => switch ('$s') {
      'DRAFT' => tr.wgxStatusDraft,
      'APPROVED' => tr.wgxStatusScheduled,
      'CANCELLED' => tr.wgxStatusCancelled,
      _ => '$s',
    };

/// Growth · offers to opted-in buyers (prototype wg4), on vendor-ai campaigns. Only buyers who asked for offers on the
/// shop's WhatsApp line (and have not sent STOP) are sent one; the server checks consent again at sending time, keeps
/// to one offer per buyer per week and 08:00–20:00 Lagos time. A new offer is a draft: the seller approves it under
/// Drafts, and Cleer staff approve it before it is queued.
class GrowthCampaignsScreen extends HookConsumerWidget {
  const GrowthCampaignsScreen({super.key, required this.listings, this.now});
  final List<Map<String, dynamic>> listings;
  final DateTime Function()? now;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(vendorStatusProvider);
    final optedIn = ref.watch(optedInProvider).value;
    final item = useState<String?>(listings.isEmpty ? null : '${listings.first['id']}');
    final busy = useState(false);
    final metrics = useState<Map<String, Map<String, dynamic>>>({});
    void say(String text) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(text)));
    Future<void> run(Future<void> Function() f) async {
      busy.value = true;
      try {
        await f();
      } catch (_) {
        if (context.mounted) say(tr.wgxLoadFailed);
      } finally {
        busy.value = false;
      }
    }

    return Scaffold(
      backgroundColor: AppColors.surfaceMuted,
      appBar: AppBar(backgroundColor: AppColors.surfaceMuted, title: Text(tr.wgxCampaignsTitle)),
      body: status.when(
        loading: () => const Center(child: CircularProgressIndicator(color: AppColors.brandDeep)),
        error: (_, _) => Center(child: Text(tr.wgxLoadFailed)),
        data: (s) {
          if (s == null) return Padding(padding: const EdgeInsets.all(24), child: KitBanner(text: tr.wgxAssistantOff, tone: KitTone.neutral));
          final offers = campaignsOf(s).where((c) => c['kind'] == 'OFFER').toList();
          return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
            Text(tr.wgxCampaignIntro, style: const TextStyle(color: AppColors.grey600)),
            const Gap(12),
            if (optedIn != null) ...[KitFacts(facts: [KitFact(tr.wgxOptedIn, '$optedIn', highlight: true)]), const Gap(8)],
            KitRule(tr.wgxOfferLimit),
            const Gap(4),
            Text(tr.wgxCheckedAtSend, style: const TextStyle(color: AppColors.grey600, fontSize: 12)),
            const Gap(16),
            if (listings.isNotEmpty) ...[
              KitLabel(tr.wgxNewOffer),
              DropdownButtonFormField<String>(
                key: const Key('wgx-offer-item'),
                initialValue: item.value,
                isExpanded: true,
                decoration: InputDecoration(labelText: tr.wgxPickItem),
                items: [for (final l in listings) DropdownMenuItem(value: '${l['id']}', child: Text('${l['title']}', overflow: TextOverflow.ellipsis))],
                onChanged: (v) => item.value = v,
              ),
              const Gap(6),
              Text(tr.wgxOfferWhen, style: const TextStyle(color: AppColors.grey600, fontSize: 12)),
              const Gap(8),
              KitPrimaryButton(
                key: const Key('wgx-offer-draft'),
                label: tr.wgxNewOffer,
                busy: busy.value,
                onPressed: item.value == null ? null : () => run(() async {
                  await ref.read(vendorAiApiProvider).call('draft', {
                    'kind': 'OFFER', 'listingId': item.value, 'dueAt': nextOfferTime((now ?? DateTime.now)()).toIso8601String(),
                  });
                  ref.invalidate(vendorStatusProvider);
                  if (context.mounted) say(tr.wgxOfferDrafted);
                }),
              ),
              const Gap(16),
            ],
            if (offers.isEmpty) Text(tr.wgxNoCampaigns),
            for (final c in offers) ...[
              KitCard(
                key: ValueKey('wgx-offer-${c['id']}'),
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Row(children: [
                    Expanded(child: Text(tr.wgxSendsAt(wat(c['dueAt'])), style: const TextStyle(fontWeight: FontWeight.w600))),
                    KitPill(_status(c['status']), tone: c['status'] == 'APPROVED' ? KitTone.good : c['status'] == 'DRAFT' ? KitTone.warn : KitTone.neutral),
                  ]),
                  const Gap(6),
                  Text('${c['preview'] ?? ''}'),
                  if (c['recipientCount'] is num) ...[const Gap(6), Text(tr.wgxRecipients((c['recipientCount'] as num).toInt()))],
                  for (final e in (metrics.value['${c['id']}'] ?? const {}).entries) Text(tr.wgxCountLine(e.key, (e.value as num).toInt())),
                  const Gap(6),
                  Wrap(spacing: 8, children: [
                    TextButton(
                      onPressed: busy.value ? null : () => run(() async {
                        final m = await ref.read(vendorAiApiProvider).call('campaignMetrics', {'id': c['id']});
                        metrics.value = {...metrics.value, '${c['id']}': Map<String, dynamic>.from(m['counts'] as Map? ?? const {})};
                      }),
                      child: Text(tr.wgxSeeResults),
                    ),
                    if (['DRAFT', 'APPROVED'].contains(c['status']))
                      TextButton(
                        style: TextButton.styleFrom(foregroundColor: AppColors.error),
                        onPressed: busy.value ? null : () => run(() async {
                          await ref.read(vendorAiApiProvider).call('cancel', {'id': c['id']});
                          ref.invalidate(vendorStatusProvider);
                        }),
                        child: Text(tr.wgxCancelOffer),
                      ),
                  ]),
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
