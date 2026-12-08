import 'dart:convert';

import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/ui/ava/widgets/ava_draft_sheet.dart';
import 'package:cleer/ui/business/tools/open_store_first.dart';
import 'package:cleer/ui/business/tools/proto_kit.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/core/widgets/share_text.dart';
import 'package:cleer/ui/storefront/widgets/storefront_shared.dart';
import 'package:cleer_core/models/v5/v5_models.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer_ui/widgets/on_mint.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// One post: a label, a headline, a line under it, and what Ava is told when the seller asks for their own words.
typedef PromoPost = ({String label, String headline, String body, Map<String, Object?> facts});

/// Posts made only from the seller's own Cleer record: finished sales, best sellers, products and buyer reviews.
/// A post with nothing real behind it is left out.
List<PromoPost> promoPosts(Storefront s, SellerProfile p, DateTime now) {
  final onSale = s.listings.where((l) => l.active && !l.isBundle && (l.stock == null || l.stock! > 0)).toList();
  final best = ([...onSale.where((l) => l.soldCount > 0)]..sort((a, b) => b.soldCount.compareTo(a.soldCount))).firstOrNull;
  final fresh = onSale.where((l) => l.id != best?.id).firstOrNull ?? (best == null ? onSale.firstOrNull : null);
  final review = p.reviews.where((r) => r.comment.trim().isNotEmpty && r.stars >= 4).firstOrNull;
  return [
    if (p.completed > 0)
      (
        label: 'Just delivered',
        headline: p.completed == 1 ? '1 finished sale on Cleer' : '${p.completed} finished sales on Cleer',
        body: 'Every payment is held safely until the buyer gets their order. Shop with ${s.name} safely.',
        facts: {'shop': s.name, 'finished_sales': p.completed, 'shop_link': s.url},
      ),
    if (best != null)
      (
        label: 'Best seller',
        headline: best.title,
        body: '${best.soldCount} sold on Cleer. ${naira(best.priceAt(now))}. Pay safely: you get it or your money back.',
        facts: {'title': best.title, 'sold': best.soldCount, 'price_naira': best.priceAt(now), 'shop_link': '${s.url}?listing=${best.id}'},
      ),
    if (fresh != null)
      (
        label: 'New in',
        headline: fresh.title,
        body: '${naira(fresh.priceAt(now))}. Pay safely on Cleer: you get it or your money back.',
        facts: {'title': fresh.title, 'description': fresh.description, 'price_naira': fresh.priceAt(now), 'shop_link': '${s.url}?listing=${fresh.id}'},
      ),
    if (review != null)
      (
        label: 'Reviews',
        headline: '“${review.comment.trim()}”',
        body: '${review.name}, Cleer buyer · ${review.stars} stars',
        facts: {'review': review.comment.trim(), 'stars': review.stars, 'buyer_first_name': review.name, 'shop_link': s.url},
      ),
  ];
}

/// Business tools → Promote, for a signed-in seller. Every post comes from their real shop and sales.
class RealPromoteScreen extends HookConsumerWidget {
  const RealPromoteScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final storeA = ref.watch(myStorefrontProvider);
    final tab = useState(0);
    final store = storeA.value;
    final profileA = store == null ? null : ref.watch(sellerProfileProvider(store.handle));
    final profile = profileA?.value ?? const SellerProfile();
    final posts = store == null ? const <PromoPost>[] : promoPosts(store, profile, DateTime.now());
    final post = posts.isEmpty ? null : posts[tab.value.clamp(0, posts.length - 1)];
    final link = store?.url ?? '';
    String text(PromoPost p) => '${p.headline}\n${p.body}\n$link';

    return PScreen(
      title: 'Promote',
      children: [
        Text('Posts made from your real Cleer sales. Share one, or ask Ava to write it your way.', style: pt(14, c: PC.slate, h: 1.5)),
        if (storeA.isLoading && !storeA.hasValue)
          const Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator(color: AppColors.brandDeep)))
        else if (storeA.hasError && !storeA.hasValue)
          Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            PNote(tone: PTone.red, title: tr.toolLoadFailed, body: failureText(storeA.error!)),
            const SizedBox(height: 8),
            PBtn(tr.tryAgain, expand: false, height: 40, size: 13, kind: PBtnKind.outline, onTap: () => ref.invalidate(myStorefrontProvider)),
          ])
        else if (store == null)
          const OpenStoreFirstNote()
        else if (profileA?.isLoading == true && profileA?.hasValue != true)
          const Center(child: Padding(padding: EdgeInsets.all(24), child: CircularProgressIndicator(color: AppColors.brandDeep)))
        else if (post == null)
          const PNote(tone: PTone.grey, title: 'Nothing to post yet', body: 'Posts appear here after your first sale or when you add a product to your storefront.')
        else ...[
          if (posts.length > 1) PPills(labels: [for (final p in posts) p.label], index: tab.value.clamp(0, posts.length - 1), onPick: (i) => tab.value = i),
          Container(
            constraints: const BoxConstraints(minHeight: 280),
            padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 22),
            decoration: HeroCard.decoration(radius: 22),
            child: OnMint(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                PAvatar(storeInitials(store.name), bg: PC.heroTile, fg: AppColors.onHero, size: 34),
                const SizedBox(width: 8),
                Expanded(child: Text(store.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: pt(14, w: w6, c: AppColors.onHero))),
                if (profile.verified)
                  Container(
                    padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                    decoration: BoxDecoration(color: AppColors.white, borderRadius: BorderRadius.circular(20)),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      const PhosphorIcon(PhosphorIconsFill.sealCheck, size: 12, color: PC.greenInk),
                      const SizedBox(width: 4),
                      Text('Cleer verified', style: pt(11, w: w7, c: PC.greenInk)),
                    ]),
                  ),
              ]),
              const SizedBox(height: 14),
              Text(post.label.toUpperCase(), style: pt(13, w: w6, c: AppColors.onHero, ls: .06)),
              const SizedBox(height: 14),
              Text(post.headline, style: pt(26, w: w6, c: AppColors.onHero, ls: -.02, h: 1.15)),
              const SizedBox(height: 14),
              Text(post.body, style: pt(14, c: PC.navyText, h: 1.5)),
              const SizedBox(height: 36),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 8),
                decoration: BoxDecoration(color: PC.heroTile, borderRadius: BorderRadius.circular(10)),
                child: Text(link.replaceFirst(RegExp(r'^https?://'), ''), style: pt(13, c: AppColors.onHero)),
              ),
            ])),
          ),
          TextButton.icon(
            icon: const Icon(Icons.auto_awesome_rounded, size: 18),
            label: Text(tr.draftWithAva),
            onPressed: () => showModalBottomSheet<void>(
              context: context,
              isScrollControlled: true,
              useSafeArea: true,
              builder: (_) => AvaDraftSheet(agent: 'SELLER', initialPrompt: tr.businessPromotionPrompt, facts: jsonEncode(post.facts)),
            ),
          ),
        ],
      ],
      footer: post == null
          ? null
          : [PBtn('Post now', icon: PhosphorIconsBold.shareNetwork, onTap: () => shareText(context, text(post)))],
    );
  }
}
