import 'package:cleer/ui/storefront/widgets/wanted_near_you_screen.dart';
import 'package:cleer/routing/routes.dart' show GrowthHubRoute;
import 'dart:ui' as ui;

import 'package:cleer/domain/providers/v5/v5_providers.dart' show failureText;
import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/statements/statement_screens.dart' show naira;
import 'package:cleer/ui/storefront/widgets/my_storefront_screen.dart' show StoreAct, ListingEditorSheet;
import 'package:cleer/ui/storefront/widgets/edit_shop_screen.dart';
import 'package:cleer/ui/storefront/import/import_products_screen.dart';
import 'package:cleer/ui/storefront/share/share_contacts_screen.dart';
import 'package:cleer/ui/common/page_note.dart';
import 'package:cleer/domain/providers/page_notes_store.dart';
import 'package:cleer/ui/storefront/widgets/listing_questions.dart' show SellerQuestionsList, sellerQuestionsProvider;
import 'package:cleer/ui/storefront/widgets/storefront_bundles.dart' show BundleEditorSheet;
import 'package:cleer/ui/business/tools/real_tools.dart' show WarmLeadsCard, warmLeadsProvider;
import 'package:cleer/domain/providers/v5/v5_providers.dart' show myStorefrontProvider;
import 'package:cleer/ui/storefront/widgets/storefront_shared.dart';
import 'package:cleer_api/cleer_api.dart';
import 'package:cleer_core/models/v5/v5_models.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer_ui/widgets/bottom_sheets/custom_bottom_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter/rendering.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:share_plus/share_plus.dart';

enum _Grow { insights, leads, share, offers, stock, listings, boost }

/// Storefront → Grow. Everything here works on real shop data: the 30-day funnel, quick wins found
/// in the seller's own listings, share cards, price drops, bundles, stock, warm leads, buyer questions, boosts
/// and product videos. Only tools that are not built yet are listed under "Coming soon".
class StoreGrowTab extends HookConsumerWidget {
  const StoreGrowTab({super.key, required this.store, required this.profile, required this.funnel, required this.act});
  final Storefront store;
  final SellerProfile profile;
  final Map<String, dynamic>? funnel;
  final StoreAct act;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final sec = useState(_Grow.insights);
    final soldOut = store.listings.where((l) => l.stock == 0 && l.preOrderDeliveryDate == null && l.category == 'physical_goods').length;
    // Counts on the chips: people who can still be reminded, and buyer questions waiting for an answer.
    final leadCount = ref.watch(warmLeadsProvider).value?.length ?? 0;
    final openQuestions = ref.watch(sellerQuestionsProvider(null)).value?.where((q) => q.answer == null).length ?? 0;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      PageNote(id: 'grow', text: tr.noteGrow, icon: PhosphorIconsFill.rocketLaunch),
      // Growth hub: drafts to approve, offers to opted-in buyers, brand profile and tagged share links.
      KitOptionTile(
        key: const Key('grow-growth-hub'),
        icon: PhosphorIconsBold.chartLineUp,
        title: tr.wgxOpenHub,
        subtitle: tr.wgxOpenHubSub,
        selected: false,
        onTap: () => const GrowthHubRoute().push(context),
      ),
      const Gap(12),
      // All seven sections show at once, on two rows on a phone, so nothing is hidden off the edge.
      Wrap(spacing: 8, runSpacing: 8, children: [
        for (final e in [
          (_Grow.insights, tr.growInsights, PhosphorIconsBold.chartLineUp, ''),
          (_Grow.leads, tr.growWarmLeads, PhosphorIconsBold.userFocus, leadCount == 0 ? '' : '$leadCount'),
          (_Grow.share, tr.share, PhosphorIconsBold.shareNetwork, ''),
          (_Grow.offers, tr.growOffers, PhosphorIconsBold.tag, ''),
          (_Grow.stock, tr.growStock, PhosphorIconsBold.package, soldOut == 0 ? '' : '$soldOut'),
          (_Grow.listings, tr.listings, PhosphorIconsBold.listChecks, openQuestions == 0 ? '' : '$openQuestions'),
          (_Grow.boost, tr.growBoostChip, PhosphorIconsBold.rocketLaunch, ''),
        ])
          KitChip(key: ValueKey('grow-chip-${e.$1.name}'), label: e.$2, icon: e.$3, badge: e.$4, selected: sec.value == e.$1, onTap: () => sec.value = e.$1),
      ]),
      const Gap(14),
      switch (sec.value) {
        _Grow.insights => _Insights(store: store, funnel: funnel, act: act, openQuestions: openQuestions, leadCount: leadCount, goTo: (s) => sec.value = s),
        _Grow.leads => const _Leads(),
        _Grow.share => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            // The people the seller already knows are the first buyers: one tap opens each one's WhatsApp chat.
            KitOptionTile(
              key: const Key('grow-share-contacts'),
              icon: PhosphorIconsBold.addressBook,
              title: tr.shareContactsTitle,
              subtitle: tr.shareContactsTileSub,
              selected: false,
              onTap: () => openShareContacts(context, shopName: store.name, shopUrl: store.url, onShared: () => ref.read(shopSharedProvider.notifier).mark()),
            ),
            const Gap(16),
            _ShareKit(store: store, act: act),
          ]),
        _Grow.offers => _Offers(store: store, profile: profile, act: act),
        _Grow.stock => _Stock(store: store, act: act),
        _Grow.listings => _Listings(store: store, act: act),
        _Grow.boost => _Boost(store: store, act: act),
      },
    ]);
  }
}

// ---------------------------------------------------------------- Insights

class _Insights extends ConsumerWidget {
  const _Insights({required this.store, required this.funnel, required this.act, required this.goTo, this.openQuestions = 0, this.leadCount = 0});
  final int openQuestions, leadCount;
  final Storefront store;
  final Map<String, dynamic>? funnel;
  final StoreAct act;
  final ValueChanged<_Grow> goTo;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final views = store.views;
    final checkouts = (funnel?['checkouts'] as num?)?.toInt() ?? 0;
    final funded = (funnel?['funded'] as num?)?.toInt() ?? 0;
    final waiting = (funnel?['awaitingPayment'] as num?)?.toInt() ?? 0;
    final top = [views, checkouts, 1].reduce((a, b) => a > b ? a : b);
    final steps = [
      (tr.growFunnelViews, views, AppColors.brandDeep, tr.growFunnelViewsNote),
      (tr.growFunnelCheckouts, checkouts, AppColors.brandDeep, tr.growFunnelCheckoutsNote),
      (tr.growFunnelPaid, funded, AppColors.primary, checkouts > 0 ? tr.growFunnelPaidNote(((1 - funded / checkouts) * 100).round().clamp(0, 100)) : ''),
    ];
    final noVideo = store.listings.where((l) => l.active && !l.isBundle && l.category == 'physical_goods' && l.videoKey == null && l.photoKeys.length >= 2).take(1);
    final wins = <(String, String, String, VoidCallback)>[
      if (openQuestions > 0) (tr.growWinQuestions(openQuestions), tr.growWinQuestionsWhy, tr.growWinAnswer, () => goTo(_Grow.listings)),
      for (final l in store.listings.where((l) => l.photoKeys.length < 2).take(2))
        (tr.growWinPhotos(l.title), tr.growWinPhotosWhy, tr.growWinAddPhoto, () => CustomBottomSheet.show(context: context, child: ListingEditorSheet(listing: l, shelves: storeShelves(store.listings), onSave: (p) => act('upsertListing', p, tr.saved)))),
      for (final l in store.listings.where((l) => (l.description ?? '').trim().length < 20).take(1))
        (tr.growWinDescription(l.title), tr.growWinDescriptionWhy, tr.edit, () => CustomBottomSheet.show(context: context, child: ListingEditorSheet(listing: l, shelves: storeShelves(store.listings), onSave: (p) => act('upsertListing', p, tr.saved)))),
      if (store.listings.any((l) => l.stock == 0 && l.preOrderDeliveryDate == null)) (tr.growWinRestock, tr.growWinRestockWhy, tr.growStock, () => goTo(_Grow.stock)),
      for (final l in noVideo)
        (tr.growWinVideo(l.title), tr.growWinVideoWhy, tr.growVideoAdd, () => CustomBottomSheet.show(context: context, child: ListingEditorSheet(listing: l, shelves: storeShelves(store.listings), onSave: (p) => act('upsertListing', p, tr.saved)))),
      if ((store.whatsapp ?? '').isEmpty) (tr.growWinWhatsapp, tr.growWinWhatsappWhy, tr.growTurnOn, () => goTo(_Grow.share)),
      if ((store.deliveryInfo ?? '').isEmpty || (store.returnsInfo ?? '').isEmpty) (tr.growWinAbout, tr.growWinAboutWhy, tr.storeTabAbout, () => openEditShop(context, store, act)),
    ];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      KitCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Expanded(child: Text(tr.growFunnelTitle, style: context.typo.titleSmall.copyWith(color: AppColors.grey1000))),
            Text(tr.growLast30Days, style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
          ]),
          const Gap(10),
          for (final (label, value, color, note) in steps) ...[
            Row(children: [
              Expanded(child: Text(label, style: context.typo.bodySmall.copyWith(color: AppColors.grey800))),
              Text('$value', style: context.typo.labelMedium.copyWith(color: AppColors.grey1000, fontWeight: FontWeight.w700)),
            ]),
            const Gap(4),
            ClipRRect(
              borderRadius: BorderRadius.circular(5),
              child: LinearProgressIndicator(value: (value / top).clamp(0.02, 1.0), minHeight: 8, backgroundColor: AppColors.surfaceSoft, valueColor: AlwaysStoppedAnimation(color)),
            ),
            if (note.isNotEmpty) Padding(padding: const EdgeInsets.only(top: 3), child: Text(note, style: context.typo.bodySmall.copyWith(color: AppColors.grey600, fontSize: 11))),
            const Gap(10),
          ],
          if (funnel == null)
            Text(tr.growFunnelUnavailable, style: context.typo.bodySmall.copyWith(color: AppColors.grey600))
          else if (waiting > 0)
            KitBanner(tone: KitTone.warn, text: tr.growAwaitingPayment(waiting), action: leadCount > 0 ? tr.growSeeLeads : null, onAction: leadCount > 0 ? () => goTo(_Grow.leads) : null)
          else if (checkouts == 0)
            KitBanner(tone: KitTone.info, text: tr.growNoCheckoutsYet),
        ]),
      ),
      const Gap(12),
      _CustomersCard(),
      const Gap(12),
      KitLabel(tr.growQuickWins),
      if (wins.isEmpty)
        KitBanner(tone: KitTone.good, text: tr.growNoQuickWins)
      else
        for (final (t, d, btn, go) in wins)
          Padding(
            padding: const EdgeInsets.only(bottom: 8),
            child: KitCard(
              padding: const EdgeInsets.all(12),
              child: Row(children: [
                const KitIconBox(PhosphorIconsFill.lightbulb, bg: AppColors.amberTint, fg: AppColors.amberStrong, size: 36),
                const Gap(10),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(t, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.typo.labelMedium.copyWith(color: AppColors.grey1000, fontWeight: FontWeight.w600)),
                    Text(d, style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
                  ]),
                ),
                const Gap(8),
                FilledButton(
                  style: FilledButton.styleFrom(backgroundColor: AppColors.primary, foregroundColor: AppColors.secondary, minimumSize: const Size(0, 36), padding: const EdgeInsets.symmetric(horizontal: 12)),
                  onPressed: go,
                  child: Text(btn),
                ),
              ]),
            ),
          ),
    ]);
  }
}

final _customersProvider = FutureProvider.autoDispose<Map<String, dynamic>?>((ref) async {
  final r = await ref.watch(storefrontRepositoryProvider).action('storefrontCustomers');
  return r.fold((m) => m, (_) => null);
});

class _CustomersCard extends ConsumerWidget {
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final loaded = ref.watch(_customersProvider);
    final c = loaded.value;
    String n(String k) => c == null ? '—' : '${c[k] ?? 0}';
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      KitLabel(tr.storefrontCustomers, trailing: Text(tr.growLast12Months, style: context.typo.bodySmall.copyWith(color: AppColors.grey600))),
      // A failed load says so, with another try, instead of dashes that look like no buyers.
      if (!loaded.isLoading && (loaded.hasError || c == null))
        KitBanner(tone: KitTone.bad, text: tr.growCustomersFailed, action: tr.businessRetry, onAction: () => ref.invalidate(_customersProvider))
      else
        KitStats(items: [(n('buyers'), tr.growBuyers), (n('repeatBuyers'), tr.growRepeatBuyers), (n('quietBuyers'), tr.growQuietBuyers)]),
    ]);
  }
}

// ---------------------------------------------------------------- Share kit

String productLink(Storefront s, StoreListing l) => '${s.url}?listing=${l.id}';

class _ShareKit extends HookWidget {
  const _ShareKit({required this.store, required this.act});
  final Storefront store;
  final StoreAct act;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final items = store.listings.where((l) => l.active && (l.stock == null || l.stock! > 0)).toList();
    final picked = useState(0);
    final square = useState(false);
    final cardKey = useMemoized(GlobalKey.new);
    final sharing = useState(false);
    final whatsapp = useTextEditingController(text: store.whatsapp);
    final saving = useState(false);
    if (items.isEmpty) return KitBanner(tone: KitTone.info, text: tr.growShareNoProducts);
    final l = items[picked.value.clamp(0, items.length - 1)];
    final link = productLink(store, l);
    final price = l.priceAt(now);

    Future<void> shareCard() async {
      sharing.value = true;
      try {
        final boundary = cardKey.currentContext?.findRenderObject() as RenderRepaintBoundary?;
        if (boundary == null) return;
        final image = await boundary.toImage(pixelRatio: 4);
        try {
          final data = await image.toByteData(format: ui.ImageByteFormat.png);
          if (data == null) return;
          await SharePlus.instance.share(ShareParams(
            files: [XFile.fromData(data.buffer.asUint8List(), mimeType: 'image/png')],
            fileNameOverrides: [square.value ? 'cleer_post.png' : 'cleer_status.png'],
            text: tr.businessShareListing(l.title, naira(price), store.name, link),
          ));
        } finally {
          image.dispose();
        }
      } catch (_) {
        // No share sheet (for example an older browser): the link is still useful on its own.
        await Clipboard.setData(ClipboardData(text: link));
        if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr.growShareCopiedInstead)));
      } finally {
        if (context.mounted) sharing.value = false;
      }
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      KitLabel(tr.growShareKit),
      Text(tr.growShareKitHelp, style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
      const Gap(10),
      SingleChildScrollView(
        scrollDirection: Axis.horizontal,
        child: Row(children: [
          for (final (i, it) in items.indexed) ...[
            if (i > 0) const Gap(8),
            KitChip(label: it.title.split(' ').take(2).join(' '), selected: picked.value == i, onTap: () => picked.value = i),
          ],
        ]),
      ),
      const Gap(12),
      Center(
        child: RepaintBoundary(
          key: cardKey,
          child: Container(
            width: square.value ? 240 : 200,
            height: square.value ? 240 : 356,
            padding: const EdgeInsets.all(16),
            decoration: HeroCard.decoration(radius: 20),
            child: OnMint(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(store.name, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.typo.labelMedium.copyWith(color: AppColors.onHeroSoft, fontWeight: FontWeight.w600)),
              const Spacer(),
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(color: AppColors.onHeroTile, borderRadius: BorderRadius.circular(14)),
                child: Center(child: PhosphorIcon(l.category == 'physical_goods' ? PhosphorIconsFill.package : PhosphorIconsFill.briefcase, size: 26, color: AppColors.onHero)),
              ),
              const Gap(10),
              Text(l.title, maxLines: square.value ? 2 : 3, overflow: TextOverflow.ellipsis, style: context.typo.titleMedium.copyWith(color: AppColors.onHero)),
              const Gap(4),
              Row(children: [
                Text(naira(price), style: context.typo.titleLarge.copyWith(color: AppColors.onHero)),
                if (price < l.price) ...[
                  const Gap(6),
                  Text(naira(l.price), style: context.typo.bodySmall.copyWith(color: AppColors.onHeroSoft, decoration: TextDecoration.lineThrough, decorationColor: AppColors.onHeroSoft)),
                ],
              ]),
              const Spacer(),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 5),
                decoration: BoxDecoration(color: AppColors.onHeroTile, borderRadius: BorderRadius.circular(20)),
                child: Row(mainAxisSize: MainAxisSize.min, children: [
                  PhosphorIcon(PhosphorIconsFill.shieldCheck, size: 13, color: AppColors.onHero),
                  const Gap(5),
                  Text(tr.growProtectedByCleer, style: context.typo.labelSmall.copyWith(color: AppColors.onHero, fontWeight: FontWeight.w700, fontSize: 11)),
                ]),
              ),
              const Gap(8),
              Text(store.url.replaceFirst('https://', ''), maxLines: 1, overflow: TextOverflow.ellipsis, style: context.typo.bodySmall.copyWith(color: AppColors.onHeroSoft, fontSize: 11)),
            ])),
          ),
        ),
      ),
      const Gap(12),
      KitSegments<bool>(items: [(false, tr.growFormatStory, PhosphorIconsBold.deviceMobile), (true, tr.growFormatSquare, PhosphorIconsBold.square)], value: square.value, onChanged: (v) => square.value = v),
      const Gap(8),
      Text(tr.growShareHint, style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
      const Gap(12),
      KitPrimaryButton(label: tr.growShareCard, icon: PhosphorIconsBold.shareNetwork, busy: sharing.value, onPressed: shareCard),
      const Gap(8),
      OutlinedButton.icon(
        onPressed: () async {
          await Clipboard.setData(ClipboardData(text: link));
          if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr.linkCopied)));
        },
        icon: PhosphorIcon(PhosphorIconsBold.copy, size: 16),
        label: Text(tr.growCopyProductLink),
      ),
      const Gap(18),
      KitLabel(tr.growOrderOnWhatsapp),
      KitCard(
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            const KitIconBox(PhosphorIconsFill.whatsappLogo, bg: AppColors.successLight, fg: AppColors.success, size: 36),
            const Gap(10),
            Expanded(child: Text(tr.growOrderOnWhatsappHelp, style: context.typo.bodySmall.copyWith(color: AppColors.grey800))),
            const Gap(6),
            KitPill((store.whatsapp ?? '').isEmpty ? tr.offLabel : tr.growOn, tone: (store.whatsapp ?? '').isEmpty ? KitTone.neutral : KitTone.good),
          ]),
          const Gap(10),
          TextField(controller: whatsapp, keyboardType: TextInputType.phone, decoration: InputDecoration(labelText: tr.storeWhatsappNumber, helperText: tr.storeWhatsappHelp)),
          const Gap(10),
          KitPrimaryButton(
            label: tr.save,
            navy: true,
            busy: saving.value,
            onPressed: () async {
              saving.value = true;
              await act('update', {'whatsapp': whatsapp.text.trim()}, tr.saved);
              if (context.mounted) saving.value = false;
            },
          ),
          const Gap(12),
          KitBanner(tone: KitTone.neutral, icon: PhosphorIconsFill.chatText, title: tr.growWhatBuyerSends, text: tr.growBuyerMessage(l.title, naira(price), link)),
          KitRule(tr.growWaRuleLinks, tone: KitTone.warn),
          KitRule(tr.growWaRulePay, tone: KitTone.good),
        ]),
      ),
    ]);
  }
}

// ---------------------------------------------------------------- Offers

class _Offers extends HookWidget {
  const _Offers({required this.store, required this.profile, required this.act});
  final Storefront store;
  final SellerProfile profile;
  final StoreAct act;

  @override
  Widget build(BuildContext context) {
    final now = DateTime.now();
    final items = store.listings.where((l) => l.active && l.category == 'physical_goods' && (l.stock ?? 0) > 0).toList();
    final picked = useState(0);
    final pct = useState(10);
    final hours = useState(24);
    final busy = useState(false);
    Widget soon(IconData icon, String t, String d) => Padding(
          padding: const EdgeInsets.only(top: 8),
          child: KitCard(
            padding: const EdgeInsets.all(12),
            child: Row(children: [
              KitIconBox(icon, bg: AppColors.grayComponent, fg: AppColors.grey600, size: 36),
              const Gap(10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(t, style: context.typo.labelMedium.copyWith(color: AppColors.grey1000, fontWeight: FontWeight.w600)),
                  Text(d, style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
                ]),
              ),
              const Gap(8),
              KitPill(tr.comingSoon, tone: KitTone.warn),
            ]),
          ),
        );
    final l = items.isEmpty ? null : items[picked.value.clamp(0, items.length - 1)];
    final live = l != null && l.priceAt(now) < l.price;
    final offer = l == null ? 0.0 : (l.price * (100 - pct.value)).round() / 100;
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      KitLabel(tr.growPriceDrop),
      Text(tr.growPriceDropHelp, style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
      const Gap(10),
      if (!store.isLive)
        KitBanner(tone: KitTone.warn, text: tr.growPriceDropNeedsLive)
      else if (l == null)
        KitBanner(tone: KitTone.info, text: tr.growPriceDropNoProducts)
      else
        KitCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            KitLabel(tr.product),
            SingleChildScrollView(
              scrollDirection: Axis.horizontal,
              child: Row(children: [
                for (final (i, it) in items.indexed) ...[
                  if (i > 0) const Gap(8),
                  KitChip(label: it.title.split(' ').take(2).join(' '), selected: picked.value == i, onTap: busy.value ? null : () => picked.value = i),
                ],
              ]),
            ),
            if (!live) ...[
              const Gap(12),
              KitLabel(tr.businessDiscount),
              KitChips(children: [for (final v in [5, 10, 15, 20]) KitChip(label: '$v%', selected: pct.value == v, onTap: busy.value ? null : () => pct.value = v)]),
              const Gap(12),
              KitLabel(tr.growRunsFor),
              KitChips(children: [for (final v in [24, 48, 72]) KitChip(label: tr.growHours(v), selected: hours.value == v, onTap: busy.value ? null : () => hours.value = v)]),
            ],
            const Gap(12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: AppColors.surfaceMuted, borderRadius: BorderRadius.circular(12)),
              child: Row(children: [
                Text(naira(l.price), style: context.typo.bodyMedium.copyWith(color: AppColors.grey500, decoration: TextDecoration.lineThrough)),
                const Gap(8),
                Text(naira(live ? l.priceAt(now) : offer), style: context.typo.titleMedium.copyWith(color: AppColors.error)),
                const Spacer(),
                KitPill(live ? (listingTag(l, now)?.text ?? tr.live) : tr.growHours(hours.value), tone: live ? KitTone.bad : KitTone.neutral, icon: PhosphorIconsBold.timer),
              ]),
            ),
            const Gap(12),
            KitPrimaryButton(
              label: live ? tr.growEndPriceDropNow : tr.growStartPriceDrop(pct.value, hours.value),
              navy: live,
              busy: busy.value,
              onPressed: live || offer >= 100
                  ? () async {
                      busy.value = true;
                      await (live ? act('endPriceDrop', {'id': l.id}, tr.businessPriceDropEnded) : act('startPriceDrop', {'id': l.id, 'percent': pct.value, 'hours': hours.value}, tr.businessPriceDropLive));
                      if (context.mounted) busy.value = false;
                    }
                  : null,
            ),
            KitRule(tr.growDropRuleReal, tone: KitTone.good),
            KitRule(tr.growDropRule14Days, tone: KitTone.info),
            KitRule(tr.growDropRuleRaise, tone: KitTone.warn),
          ]),
        ),
      const Gap(16),
      KitLabel(tr.growPromoCode),
      Text(tr.growPromoCodeHelp, style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
      const Gap(10),
      if (!store.isLive) KitBanner(tone: KitTone.warn, text: tr.growPriceDropNeedsLive) else const _PromoCodeCard(),
      const Gap(16),
      KitLabel(tr.growMoreOffers),
      _BundlesCard(store: store),
      soon(PhosphorIconsFill.coins, tr.growPaySmallSmall, tr.growPaySmallSmallHelp),
    ]);
  }
}

// ---------------------------------------------------------------- Stock

class _Stock extends HookConsumerWidget {
  const _Stock({required this.store, required this.act});
  final Storefront store;
  final StoreAct act;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final busy = useState<String?>(null);
    final items = store.listings.where((l) => l.category == 'physical_goods' && l.preOrderDeliveryDate == null && l.stock != null).toList();
    Future<void> setStock(StoreListing l, int next) async {
      busy.value = l.id;
      await act('upsertListing', {
        'id': l.id, 'title': l.title, 'price': l.price, 'expectedPrice': l.price, 'description': l.description, 'category': l.category,
        'deliveryMethods': l.deliveryMethods, 'photos': [for (final k in l.photoKeys) {'key': k}],
        'stock': next, 'expectedStock': l.stock,
      });
      if (context.mounted) busy.value = null;
    }

    Future<void> demand(StoreListing l) async {
      final r = await ref.read(storefrontRepositoryProvider).action('restockDemand', {'listingId': l.id});
      if (!context.mounted) return;
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(r.fold((m) => tr.businessRestockDemand((m['count'] as num?)?.toInt() ?? 0), failureText))));
    }

    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      KitLabel(tr.growStockTitle),
      Text(tr.growStockHelp, style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
      const Gap(10),
      if (items.isEmpty) KitBanner(tone: KitTone.info, text: tr.growStockNone),
      for (final l in items)
        Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: KitCard(
            padding: const EdgeInsets.all(12),
            child: Row(children: [
              KitIconBox(PhosphorIconsFill.package, bg: l.stock == 0 ? AppColors.errorLight : AppColors.infoLight, fg: l.stock == 0 ? AppColors.error : AppColors.secondary, size: 36),
              const Gap(10),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(l.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.typo.labelMedium.copyWith(color: AppColors.grey1000, fontWeight: FontWeight.w600)),
                  Text(
                    l.stock == 0 ? tr.growStockSoldOut : l.stock! <= 3 ? tr.growStockLow(l.stock!) : tr.storeInStock(l.stock!),
                    style: context.typo.bodySmall.copyWith(color: l.stock == 0 ? AppColors.error : l.stock! <= 3 ? AppColors.amberStrong : AppColors.grey600),
                  ),
                  if (l.stock == 0)
                    InkWell(onTap: () => demand(l), child: Padding(padding: const EdgeInsets.only(top: 2), child: Text(tr.businessRestockDemandTitle, style: context.typo.bodySmall.copyWith(color: AppColors.brandDeep, fontWeight: FontWeight.w600)))),
                ]),
              ),
              if (busy.value == l.id)
                const SizedBox(width: 22, height: 22, child: CircularProgressIndicator(color: AppColors.brandDeep, strokeWidth: 2))
              else ...[
                _Step(icon: PhosphorIconsBold.minus, tooltip: tr.businessRemoveOne, onTap: l.stock! > 0 && busy.value == null ? () => setStock(l, l.stock! - 1) : null),
                SizedBox(width: 34, child: Text('${l.stock}', textAlign: TextAlign.center, style: context.typo.titleSmall.copyWith(color: AppColors.grey1000))),
                _Step(icon: PhosphorIconsBold.plus, tooltip: tr.businessAddOne, onTap: busy.value == null ? () => setStock(l, l.stock! + 1) : null),
              ],
            ]),
          ),
        ),
      KitRule(tr.growStockRuleHide, tone: KitTone.good),
      KitRule(tr.growStockRuleAlert, tone: KitTone.info),
    ]);
  }
}

class _Step extends StatelessWidget {
  const _Step({required this.icon, required this.tooltip, required this.onTap});
  final IconData icon;
  final String tooltip;
  final VoidCallback? onTap;
  @override
  Widget build(BuildContext context) => Tooltip(
        message: tooltip,
        child: Material(
          color: onTap == null ? AppColors.grayComponent : AppColors.infoLight,
          shape: const CircleBorder(),
          child: InkWell(
            customBorder: const CircleBorder(),
            onTap: onTap,
            child: SizedBox(width: 36, height: 36, child: Center(child: PhosphorIcon(icon, size: 16, color: onTap == null ? AppColors.grey400 : AppColors.secondary))),
          ),
        ),
      );
}

// ---------------------------------------------------------------- Bundles

/// Offers → Bundles: make a set of 2 to 5 products sold together for less.
class _BundlesCard extends ConsumerWidget {
  const _BundlesCard({required this.store});
  final Storefront store;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final eligible = store.listings.where((l) => l.active && l.category == 'physical_goods' && !l.isBundle && l.bookingStartsAt == null && l.preOrderDeliveryDate == null).length;
    final bundles = store.listings.where((l) => l.isBundle && l.active).length;
    return Padding(
      padding: const EdgeInsets.only(top: 8),
      child: KitCard(
        padding: const EdgeInsets.all(12),
        child: Row(children: [
          const KitIconBox(PhosphorIconsFill.stack, bg: AppColors.successLight, fg: AppColors.success, size: 36),
          const Gap(10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(tr.growBundles, style: context.typo.labelMedium.copyWith(color: AppColors.grey1000, fontWeight: FontWeight.w600)),
              Text(eligible < 2 ? tr.bundleNoItems : bundles > 0 ? tr.growBundlesLive(bundles) : tr.growBundlesHelp, style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
            ]),
          ),
          const Gap(8),
          if (eligible >= 2)
            FilledButton(
              key: const ValueKey('grow-make-bundle'),
              style: FilledButton.styleFrom(backgroundColor: AppColors.primary, foregroundColor: AppColors.secondary, minimumSize: const Size(0, 36), padding: const EdgeInsets.symmetric(horizontal: 12)),
              onPressed: () => CustomBottomSheet.show(context: context, child: BundleEditorSheet(listings: store.listings, onSaved: () => ref.invalidate(myStorefrontProvider))),
              child: Text(tr.bundleMake),
            ),
        ]),
      ),
    );
  }
}

// ---------------------------------------------------------------- Boost

/// Whether a product can be boosted now: on sale, in stock, not a bundle, and the shop is live.
bool canBoost(Storefront s, StoreListing l, DateTime now) =>
    s.isLive && l.active && !l.isBundle && (l.stock == null || l.stock! > 0) && !(l.boostedUntil?.isAfter(now) ?? false);

/// Pay for a boost from the rewards balance, after showing the price and the balance.
Future<void> boostListingFlow(BuildContext context, WidgetRef ref, StoreListing l, StoreAct act) async {
  final r = await ref.read(storefrontRepositoryProvider).action('boostInfo');
  if (!context.mounted) return;
  final info = r.fold<Map<String, dynamic>?>((m) => m, (e) {
    ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(e))));
    return null;
  });
  if (info == null) return;
  final price = (info['price'] as num?)?.toDouble() ?? 0, balance = (info['balance'] as num?)?.toDouble() ?? 0;
  final days = (info['days'] as num?)?.toInt() ?? 7;
  final enough = price > 0 && balance >= price;
  final go = await showDialog<bool>(
    context: context,
    builder: (c) => AlertDialog(
      title: Text(tr.boostTitle(l.title)),
      content: Text(enough ? tr.boostBody(days, naira(price), naira(balance)) : tr.boostNotEnough(naira(price), naira(balance))),
      actions: [
        TextButton(onPressed: () => Navigator.pop(c, false), child: Text(enough ? tr.notNow : tr.close)),
        if (enough) FilledButton(style: FilledButton.styleFrom(minimumSize: const Size(0, 40)), onPressed: () => Navigator.pop(c, true), child: Text(tr.boostPay(naira(price)))),
      ],
    ),
  );
  if (go == true && context.mounted) await act('boostListing', {'listingId': l.id}, tr.boostDone(days));
}

// ---------------------------------------------------------------- More

/// Grow → More: warm leads, buyer questions, boosts and product videos, all on real shop data,
/// then the one tool that is still being built.
/// Warm leads: people who started buying, asked or wanted an item back, each with one Cleer reminder a week.
class _Leads extends StatelessWidget {
  const _Leads();
  @override
  Widget build(BuildContext context) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        const WarmLeadsCard(),
        const Gap(10),
        KitRule(tr.growLeadRuleCleer),
        KitRule(tr.growLeadRuleLimit),
        KitRule(tr.growLeadRuleOff),
        const Gap(14),
        const WantedNearYouCard(),
      ]);
}

Widget _growRow(BuildContext context, String title, String line, Widget trailing) => Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: KitCard(
        padding: const EdgeInsets.all(12),
        child: Row(children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.typo.labelMedium.copyWith(color: AppColors.grey1000, fontWeight: FontWeight.w600)),
              Text(line, style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
            ]),
          ),
          const Gap(8),
          trailing,
        ]),
      ),
    );

/// Listings: buyer questions to answer, a video for each product, and bringing products in from other apps.
class _Listings extends StatelessWidget {
  const _Listings({required this.store, required this.act});
  final Storefront store;
  final StoreAct act;
  @override
  Widget build(BuildContext context) {
    final products = store.listings.where((l) => l.active && !l.isBundle).toList();
    TextStyle sub() => context.typo.bodySmall.copyWith(color: AppColors.grey600);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      KitLabel(tr.growQuestions),
      Text(tr.growQuestionsHelp, style: sub()),
      const Gap(8),
      const KitCard(padding: EdgeInsets.all(12), child: SellerQuestionsList()),
      const Gap(16),
      KitLabel(tr.growVideos),
      Text(tr.growVideosHelp, style: sub()),
      const Gap(8),
      if (products.isEmpty) KitBanner(tone: KitTone.info, text: tr.addYourFirstProductOrService),
      for (final l in products)
        _growRow(
          context,
          l.title,
          l.videoKey == null ? tr.growVideoNone : tr.growVideoOn,
          OutlinedButton(
            style: OutlinedButton.styleFrom(minimumSize: const Size(0, 36), padding: const EdgeInsets.symmetric(horizontal: 12)),
            onPressed: () => CustomBottomSheet.show(context: context, child: ListingEditorSheet(listing: l, shelves: storeShelves(store.listings), onSave: (p) => act('upsertListing', p, tr.saved))),
            child: Text(l.videoKey == null ? tr.growVideoAdd : tr.edit),
          ),
        ),
      const Gap(16),
      // Bring products from WhatsApp, Instagram, Facebook, X or TikTok: screenshots or photos, checked before they go live.
      KitOptionTile(
        key: const Key('grow-import'),
        icon: PhosphorIconsBold.downloadSimple,
        title: tr.importTitle,
        subtitle: tr.importTileSub,
        selected: false,
        onTap: () => openImportProducts(context),
      ),
    ]);
  }
}

/// Boost: put a product first in Find a product for a few days, paid from the rewards balance.
class _Boost extends HookConsumerWidget {
  const _Boost({required this.store, required this.act});
  final Storefront store;
  final StoreAct act;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final now = DateTime.now();
    final boostable = store.listings.where((l) => l.active && !l.isBundle && (l.stock == null || l.stock! > 0)).toList();
    final busy = useState<String?>(null);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      KitLabel(tr.growBoost),
      Text(tr.growBoostHelp, style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
      const Gap(8),
      if (!store.isLive)
        KitBanner(tone: KitTone.warn, text: tr.growBoostNeedsLive)
      else if (boostable.isEmpty)
        KitBanner(tone: KitTone.info, text: tr.growShareNoProducts)
      else
        for (final l in boostable)
          _growRow(
            context,
            l.title,
            l.boostedUntil != null && l.boostedUntil!.isAfter(now) ? tr.boostedUntil(DateFormat('d MMM').format(l.boostedUntil!.toLocal())) : naira(l.priceAt(now)),
            canBoost(store, l, now)
                ? FilledButton(
                    style: FilledButton.styleFrom(backgroundColor: AppColors.primary, foregroundColor: AppColors.secondary, minimumSize: const Size(0, 36), padding: const EdgeInsets.symmetric(horizontal: 12)),
                    onPressed: busy.value != null
                        ? null
                        : () async {
                            busy.value = l.id;
                            await boostListingFlow(context, ref, l, act);
                            if (context.mounted) busy.value = null;
                          },
                    child: Text(tr.boostAction),
                  )
                : KitPill(tr.boostedPill, tone: KitTone.good),
          ),
    ]);
  }
}

// ---------------------------------------------------------------- Promo code

final _storePromoProvider = FutureProvider.autoDispose<Map<String, dynamic>?>((ref) async {
  final r = (await ref.watch(storefrontRepositoryProvider).action('promoGet', const {})).getOrThrow();
  final promo = r['promo'];
  return promo is Map ? Map<String, dynamic>.from(promo) : null;
});

/// One shop-wide code the seller shares. The discount comes off the seller's price, so nothing else changes at checkout.
class _PromoCodeCard extends HookConsumerWidget {
  const _PromoCodeCard();
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final promo = ref.watch(_storePromoProvider);
    final code = useTextEditingController();
    final pct = useState(10);
    final days = useState(7);
    final busy = useState(false);
    useListenable(code);
    final clean = code.text.toUpperCase().replaceAll(RegExp(r'[^A-Z0-9]'), '');

    Future<void> run(String action, Map<String, dynamic> payload, String ok) async {
      busy.value = true;
      final r = await ref.read(storefrontRepositoryProvider).action(action, payload);
      if (!context.mounted) return;
      busy.value = false;
      r.fold((_) {
        ref.invalidate(_storePromoProvider);
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ok)));
      }, (e) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(e)))));
    }

    return promo.when(
      loading: () => const KitCard(child: LinearProgressIndicator()),
      error: (_, _) => KitBanner(tone: KitTone.bad, text: tr.growPromoUnavailable, action: tr.businessRetry, onAction: () => ref.invalidate(_storePromoProvider)),
      data: (p) {
        final live = p != null && p['live'] == true;
        if (live) {
          final ends = DateTime.tryParse('${p['endsAt'] ?? ''}')?.toLocal();
          return KitCard(
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Row(children: [
                const KitIconBox(PhosphorIconsFill.ticket, bg: AppColors.successLight, fg: AppColors.success),
                const Gap(12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text('${p['code']}', style: context.typo.titleMedium.copyWith(color: AppColors.grey1000, letterSpacing: 1.2)),
                    Text(tr.growPromoLiveLine('${p['percent']}', ends == null ? '' : DateFormat('d MMM').format(ends)), style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
                  ]),
                ),
                KitPill(tr.growPromoUses((p['uses'] as num?)?.toInt() ?? 0), tone: KitTone.good),
              ]),
              const Gap(12),
              Row(children: [
                Expanded(
                  child: OutlinedButton.icon(
                    onPressed: () async {
                      await Clipboard.setData(ClipboardData(text: '${p['code']}'));
                      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr.growPromoCopied)));
                    },
                    icon: const PhosphorIcon(PhosphorIconsBold.copy, size: 16),
                    label: Text(tr.growPromoCopy),
                  ),
                ),
                const Gap(8),
                Expanded(child: OutlinedButton(onPressed: busy.value ? null : () => run('promoEnd', const {}, tr.growPromoEnded), child: Text(tr.growPromoEnd))),
              ]),
              KitRule(tr.growPromoRuleStack, tone: KitTone.info),
            ]),
          );
        }
        return KitCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            TextField(
              controller: code,
              textCapitalization: TextCapitalization.characters,
              inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[A-Za-z0-9]')), LengthLimitingTextInputFormatter(12)],
              decoration: InputDecoration(labelText: tr.growPromoCodeLabel, hintText: 'ADA10'),
            ),
            const Gap(12),
            KitLabel(tr.businessDiscount),
            KitChips(children: [for (final v in [5, 10, 15, 20]) KitChip(label: '$v%', selected: pct.value == v, onTap: () => pct.value = v)]),
            const Gap(12),
            KitLabel(tr.growRunsFor),
            KitChips(children: [for (final v in [3, 7, 14, 30]) KitChip(label: tr.growPromoDays(v), selected: days.value == v, onTap: () => days.value = v)]),
            const Gap(12),
            KitPrimaryButton(
              label: tr.growPromoStart,
              busy: busy.value,
              onPressed: clean.length >= 4 ? () => run('promoSet', {'code': clean, 'percent': pct.value, 'days': days.value}, tr.growPromoStarted) : null,
            ),
            KitRule(tr.growPromoRuleYours, tone: KitTone.good),
            KitRule(tr.growPromoRuleStack, tone: KitTone.info),
          ]),
        );
      },
    );
  }
}
