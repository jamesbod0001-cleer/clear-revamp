import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/growth/brand_profile_screen.dart';
import 'package:cleer/ui/growth/growth_api.dart';
import 'package:cleer/ui/growth/growth_campaigns_screen.dart';
import 'package:cleer/ui/growth/growth_drafts_screen.dart';
import 'package:cleer/ui/growth/tagged_links_screen.dart';
import 'package:cleer/ui/statements/statement_screens.dart' show naira;
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Route: GrowthHubRoute (/growth). Seller's growth hub (prototype wg1): the last 7 days from real orders and tagged
/// links, and what is waiting: brand profile, drafts to approve, offers to opted-in buyers, tagged links.
/// Ava drafts; the seller approves; Cleer staff check every offer before it is sent. Paid ads and referral rewards
/// are not in the pilot and are listed under "Later".
class GrowthHubScreen extends ConsumerWidget {
  const GrowthHubScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final hub = ref.watch(growthHubProvider);
    final vendor = ref.watch(vendorStatusProvider);
    final optedIn = ref.watch(optedInProvider).value;
    Future<void> open(Widget screen) async {
      await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => screen));
      ref.invalidate(growthHubProvider);
      ref.invalidate(vendorStatusProvider);
      ref.invalidate(optedInProvider);
    }

    return Scaffold(
      backgroundColor: AppColors.surfaceMuted,
      appBar: AppBar(backgroundColor: AppColors.surfaceMuted, title: Text(tr.wgxTitle)),
      body: hub.when(
        loading: () => const Center(child: CircularProgressIndicator(color: AppColors.brandDeep)),
        error: (_, _) => Center(child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(tr.wgxLoadFailed, textAlign: TextAlign.center),
            const Gap(12),
            OutlinedButton(onPressed: () => ref.invalidate(growthHubProvider), child: Text(tr.wgxRetry)),
          ]),
        )),
        data: (d) {
          final results = Map<String, dynamic>.from(d['results'] as Map? ?? const {});
          final tags = [for (final t in d['tags'] as List? ?? const []) Map<String, dynamic>.from(t as Map)];
          final brand = d['brand'] as Map?;
          final vendorOn = vendor.value != null;
          final drafts = waitingDrafts(vendor.value).length;
          int n(Object? v) => v is num ? v.toInt() : 0;
          final linkViews = tags.fold<int>(0, (s, t) => s + n(t['views']));
          final linkOrders = tags.fold<int>(0, (s, t) => s + n(t['orders']));
          return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
            Text(tr.wgxIntro, style: const TextStyle(color: AppColors.grey600)),
            const Gap(16),
            KitLabel(tr.wgxResults),
            KitFacts(facts: [
              KitFact(tr.wgxLinkViews, '$linkViews'),
              KitFact(tr.wgxPaidOrders, '${n(results['paidOrders'])}', highlight: true),
              KitFact(tr.wgxCompletedOrders, '${n(results['completedOrders'])}'),
              KitFact(tr.wgxSalesValue, naira(results['salesValue'] as num?)),
              KitFact(tr.wgxRefunded, '${n(results['refunded'])}'),
              if (optedIn != null) KitFact(tr.wgxOptedIn, '$optedIn'),
              KitFact(tr.wgxLinksTitle, tr.wgxTagStats(linkViews, linkOrders)),
            ]),
            const Gap(6),
            Text(tr.wgxAssistedNote, style: const TextStyle(color: AppColors.grey600, fontSize: 12)),
            const Gap(16),
            KitLabel(tr.wgxTodo),
            _Item(
              key: const Key('wgx-brand'),
              icon: PhosphorIconsBold.palette, title: tr.wgxBrandTitle,
              subtitle: brand == null ? tr.wgxBrandStart : tr.wgxBrandSavedSub,
              pill: brand == null ? tr.wgxPillStart : tr.wgxPillSaved, tone: brand == null ? KitTone.warn : KitTone.good,
              onTap: () => open(BrandProfileScreen(hub: d)),
            ),
            _Item(
              key: const Key('wgx-drafts'),
              icon: PhosphorIconsBold.pencilLine, title: tr.wgxDraftsTitle,
              subtitle: !vendorOn ? tr.wgxAssistantOff : drafts == 0 ? tr.wgxDraftsNone : tr.wgxDraftsWaiting(drafts),
              pill: drafts == 0 ? null : tr.wgxPillReview, tone: KitTone.warn,
              onTap: vendorOn ? () => open(const GrowthDraftsScreen()) : null,
            ),
            _Item(
              key: const Key('wgx-campaigns'),
              icon: PhosphorIconsBold.megaphone, title: tr.wgxCampaignsTitle,
              subtitle: !vendorOn ? tr.wgxAssistantOff : optedIn == null ? tr.wgxCampaignsSub : tr.wgxOptedInCount(optedIn),
              onTap: vendorOn ? () => open(GrowthCampaignsScreen(listings: [for (final l in d['listings'] as List? ?? const []) Map<String, dynamic>.from(l as Map)])) : null,
            ),
            _Item(
              key: const Key('wgx-links'),
              icon: PhosphorIconsBold.link, title: tr.wgxLinksTitle, subtitle: tr.wgxLinksSub,
              onTap: () => open(TaggedLinksScreen(handle: '${(d['store'] as Map?)?['handle'] ?? ''}', tags: tags)),
            ),
            const Gap(16),
            KitLabel(tr.wgxLater),
            for (final (title, sub, icon) in [
              (tr.wgxAdsTitle, tr.wgxAdsSub, PhosphorIconsBold.currencyNgn),
              (tr.wgxRefTitle, tr.wgxRefSub, PhosphorIconsBold.gift),
            ])
              _Item(icon: icon, title: title, subtitle: sub, pill: tr.wgxLater, tone: KitTone.neutral,
                  onTap: () => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr.wgxNotInPilot)))),
          ]);
        },
      ),
    );
  }
}

class _Item extends StatelessWidget {
  const _Item({super.key, required this.icon, required this.title, required this.subtitle, this.pill, this.tone = KitTone.info, this.onTap});
  final IconData icon;
  final String title, subtitle;
  final String? pill;
  final KitTone tone;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.only(bottom: 8),
        child: KitOptionTile(icon: icon, title: title, subtitle: subtitle, selected: false, onTap: onTap,
            trailing: pill == null ? null : KitPill(pill!, tone: tone)),
      );
}
