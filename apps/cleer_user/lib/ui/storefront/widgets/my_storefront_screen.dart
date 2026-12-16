import 'package:cleer/ui/storefront/widgets/vendor_ai_screen.dart';
import 'package:cleer/ui/delivery/widgets/delivery_address_form.dart';
import 'dart:convert';

import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/providers/payout_destination/payout_destination_provider.dart';
import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/storefront/widgets/listing_photo_strip.dart';
import 'package:cleer/ui/storefront/widgets/storefront_grow_tab.dart';
import 'package:cleer/ui/storefront/widgets/storefront_shared.dart';

import 'package:cleer/ui/ava/widgets/ava_draft_sheet.dart';
import 'package:cleer/ui/ava/widgets/ava_listing_coach_sheet.dart';
import 'package:cleer/ui/preview/guest_gate.dart';
import 'package:cleer_core/config/app_config.dart';
import 'package:cleer_core/config/cleer_rules.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/delivery/widgets/delivery_sheets.dart';
import 'package:cleer/ui/statements/statement_screens.dart' show naira;
import 'package:cleer_api/cleer_api.dart';
import 'package:cleer_core/models/v5/v5_models.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/widgets/bottom_sheets/custom_bottom_sheet.dart';
import 'package:flutter/material.dart';
import 'package:image_picker/image_picker.dart';
import 'package:cleer/ui/storefront/widgets/voice_listing.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer/ui/core/widgets/share_text.dart';
import 'package:cleer/ui/storefront/widgets/seller_card_screen.dart';
import 'package:cleer/ui/storefront/widgets/store_location_screen.dart';
import 'package:cleer/ui/storefront/widgets/edit_shop_screen.dart';
import 'package:cleer/ui/storefront/widgets/area_field.dart';
import 'package:cleer/ui/storefront/import/import_products_screen.dart';
import 'package:cleer/ui/storefront/share/share_contacts_screen.dart';
import 'package:cleer/ui/storefront/widgets/setup_checklist.dart';
import 'package:cleer/ui/common/page_note.dart';
import 'package:cleer/domain/providers/page_notes_store.dart';
import 'package:cleer/ui/storefront/widgets/findability_card.dart';
import 'package:cleer/ui/bring/bring_screens.dart' show BringTellScreen;
import 'package:cleer/ui/storefront/widgets/storefront_bundles.dart' show BundleEditorSheet;
import 'package:cleer/ui/storefront/widgets/listing_questions.dart' show SellerQuestionsList, sellerQuestionsProvider;

enum _StoreTab { shop, reviews, about, grow }

typedef StoreAct = Future<bool> Function(String action, Map<String, dynamic> payload, [String? ok]);

/// Route: StorefrontRoute (/profile/storefront). Gated: NIN + 5 completed + trust ≥ 60 + no lost disputes.
/// Laid out like the prototype: shop header, stats, then Shop · Reviews · About · Grow.
class MyStorefrontScreen extends HookConsumerWidget {
  const MyStorefrontScreen({super.key, this.startAdd});

  /// Set when a Business tools tile opened this page ('voice', 'pre' or 'booking'): the new-listing form opens by
  /// itself, already set up for that tool, so the seller is not left to find it.
  final String? startAdd;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final elig = ref.watch(storefrontEligibilityProvider);
    final store = ref.watch(myStorefrontProvider);
    final tab = useState(_StoreTab.shop);
    final query = useState('');
    final shelf = useState<String?>(null);
    final opened = useRef(false);
    Future<bool> act(String a, Map<String, dynamic> p, [String? ok]) async {
      final r = await ref.read(storefrontRepositoryProvider).action(a, p);
      return r.fold((_) {
        if (context.mounted) {
          ref.invalidate(myStorefrontProvider);
          ref.invalidate(shopFindabilityProvider);
          if (ok != null) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(ok)));
        }
        return true;
      }, (f) {
        if (context.mounted) {
          ref.invalidate(myStorefrontProvider);
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(f))));
        }
        return false;
      });
    }

    final shop = store.value;
    useEffect(() {
      if (shop == null || opened.value || !const {'voice', 'pre', 'booking'}.contains(startAdd)) return null;
      opened.value = true;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (!context.mounted) return;
        CustomBottomSheet.show(context: context, child: ListingEditorSheet(start: startAdd, shelves: storeShelves(shop.listings), onSave: (p) => act('upsertListing', p, tr.listingAdded)));
      });
      return null;
    }, [shop == null]);

    return Scaffold(
      backgroundColor: AppColors.surfaceMuted,
      appBar: AppBar(title: Text(tr.myStorefront), backgroundColor: AppColors.surfaceMuted, actions: [
        if (store.value != null)
          // Store-Location: area, how far items show in Find, showing in Find, and pickup at the shop.
          IconButton(
            key: const Key('store-location'),
            icon: PhosphorIcon(PhosphorIconsRegular.mapPin),
            tooltip: tr.nearbyLocationSettings,
            onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const StoreLocationScreen())),
          ),
        // Card and Badge sit together at the top of the owner's shop, as in the prototype.
        if (store.value != null) IconButton(tooltip: tr.sellerCardTooltip, icon: PhosphorIcon(PhosphorIconsRegular.identificationCard), onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const SellerCardScreen()))),
        if (store.value != null) IconButton(tooltip: tr.badge, icon: PhosphorIcon(PhosphorIconsRegular.sealCheck), onPressed: () => SellerBadgeRoute().push(context)),
        if (store.value != null) IconButton(key: const Key('shop-share'), tooltip: tr.shareContactsTitle, icon: PhosphorIcon(PhosphorIconsRegular.shareNetwork), onPressed: () => openShareContacts(context, shopName: store.value!.name, shopUrl: store.value!.url, onShared: () => ref.read(shopSharedProvider.notifier).mark())),
        if (store.value != null) const PageNoteHelpButton(id: 'shop'),
      ]),
      body: store.when(
        loading: () => const Center(child: CircularProgressIndicator(color: AppColors.brandDeep)),
        error: (e, _) => Center(child: Text(failureText(e))),
        data: (s) {
          if (s == null) {
            return elig.when(
              loading: () => const Center(child: CircularProgressIndicator(color: AppColors.brandDeep)),
              error: (e, _) => Center(child: Text(failureText(e))),
              data: (e) {
                final hasBank = ref.watch(userPayoutDestinationsProvider).value?.isNotEmpty ?? true;
                return e.eligible && hasBank ? _CreateStore(onCreate: (p) => act('create', p, tr.yourStorefrontIsLive)) : _Locked(e: e, hasBank: hasBank);
              },
            );
          }
          final profile = ref.watch(sellerProfileProvider(s.handle)).value ?? const SellerProfile();
          final funnel = ref.watch(_funnelProvider).value;
          final now = DateTime.now();
          final q = query.value.trim().toLowerCase();
          final shown = s.listings.where((l) => inShelf(l, shelf.value) && (q.isEmpty || l.title.toLowerCase().contains(q))).toList();
          final lowStock = s.listings.where((l) =>
            l.active && l.category == 'physical_goods' && l.preOrderDeliveryDate == null &&
            l.stock != null && l.stock! <= 2).toList();
          void addListing() => CustomBottomSheet.show(context: context, child: ListingEditorSheet(shelves: storeShelves(s.listings), onSave: (p) => act('upsertListing', p, tr.listingAdded)));
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 100), children: [
                PageNote(id: 'shop', text: tr.noteShop, icon: PhosphorIconsFill.storefront),
                StoreHeader(
                  store: s,
                  profile: profile,
                  onEditPicture: () => openEditShop(context, s, act),
                  trailing: KitPill(s.isLive ? tr.live : s.status == 'SUSPENDED' ? tr.suspended : tr.paused, tone: s.isLive ? KitTone.good : KitTone.warn),
                ),
                const Gap(10),
                Row(children: [
                  Expanded(
                    child: _HeaderAction(icon: PhosphorIconsBold.copy, label: tr.copyLink, onTap: () async {
                      await Clipboard.setData(ClipboardData(text: s.url));
                      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr.linkCopied)));
                    }),
                  ),
                  const Gap(8),
                  if (s.status != 'SUSPENDED') ...[
                    Expanded(child: _HeaderAction(icon: s.isLive ? PhosphorIconsBold.pause : PhosphorIconsBold.play, label: s.isLive ? tr.pause : tr.goLive, onTap: () => act('setStatus', {'status': s.isLive ? 'PAUSED' : 'LIVE'}, s.isLive ? tr.paused : tr.liveAgain))),
                    const Gap(8),
                  ],
                  Expanded(child: _HeaderAction(icon: PhosphorIconsBold.eye, label: tr.preview, onTap: () => PublicStorefrontRoute(handle: s.handle).push(context))),
                ]),
                if (const bool.fromEnvironment('CLEER_VENDOR_AI', defaultValue: false))
                  ListTile(leading: const Icon(Icons.auto_awesome), title: const Text('WhatsApp business assistant'),
                    subtitle: const Text('Connect your line, plan campaigns and view sales insights'),
                    onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => VendorAiScreen(store: s)))),
                // What a new shop still has to do; gone once the picture, area, first product and first share are done.
                if (setupStepsLeft(store: s, listingCount: s.listings.length, shared: ref.watch(shopSharedProvider)).isNotEmpty) ...[
                  const Gap(10),
                  SetupChecklist(
                    store: s,
                    listingCount: s.listings.length,
                    shared: ref.watch(shopSharedProvider),
                    onStep: (step) => switch (step) {
                      SetupStep.picture || SetupStep.area => openEditShop(context, s, act),
                      SetupStep.product => addListing(),
                      SetupStep.share => openShareContacts(context, shopName: s.name, shopUrl: s.url, onShared: () => ref.read(shopSharedProvider.notifier).mark()),
                    },
                  ),
                ],
                // Can buyers find you? Says so, or names what hides the shop with a button for each.
                if (ref.watch(shopFindabilityProvider).value case final issues?) ...[
                  const Gap(10),
                  FindabilityCard(
                    issues: issues,
                    onFix: (issue) async {
                      switch (issue) {
                        case FindIssue.paused:
                          await act('setStatus', {'status': 'LIVE'}, tr.liveAgain);
                        case FindIssue.noArea:
                          await openEditShop(context, s, act);
                        case FindIssue.noProduct:
                          addListing();
                        case FindIssue.noBank:
                          await PayoutDestinationRoute().push<void>(context);
                        case FindIssue.notVerified:
                          await VerifyIdentityRoute().push<void>(context);
                        case FindIssue.searchOff:
                          // "Show my shop in Find a product" is switched on the shop's location page.
                          await Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const StoreLocationScreen()));
                        case FindIssue.lostDispute:
                          break;
                      }
                      ref.invalidate(shopFindabilityProvider);
                    },
                  ),
                ],
                if (!s.isLive) ...[
                  const Gap(10),
                  KitBanner(tone: KitTone.warn, text: s.status == 'SUSPENDED' ? tr.storeSuspendedWhy : tr.storePausedWhy),
                ],
                const Gap(12),
                StoreStatsStrip(store: s, profile: profile),
                const Gap(8),
                KitStats(items: [
                  ('${s.views}', tr.storeViews),
                  (funnel == null ? '—' : '${funnel['checkouts'] ?? 0}', tr.storeOrders30),
                  (funnel == null ? '—' : '${funnel['funded'] ?? 0}', tr.storePaid30),
                ]),
                const Gap(10),
                const OwnerQuestionsRow(),
                const Gap(14),
                KitSegments<_StoreTab>(
                  items: [
                    (_StoreTab.shop, tr.storeTabShop, null),
                    (_StoreTab.reviews, tr.storeTabReviews, null),
                    (_StoreTab.about, tr.storeTabAbout, null),
                    (_StoreTab.grow, tr.storeTabGrow, null),
                  ],
                  value: tab.value,
                  onChanged: (v) => tab.value = v,
                ),
                const Gap(14),
                ...switch (tab.value) {
                  _StoreTab.shop => [
                      if (lowStock.isNotEmpty) ...[_LowStockCard(listings: lowStock), const Gap(12)],
                      if (s.listings.where((l) => l.active && l.category == 'physical_goods' && !l.isBundle && l.bookingStartsAt == null && l.preOrderDeliveryDate == null).length >= 2) ...[
                        Align(
                          alignment: Alignment.centerLeft,
                          child: OutlinedButton.icon(
                            key: const ValueKey('shop-make-bundle'),
                            onPressed: () => CustomBottomSheet.show(context: context, child: BundleEditorSheet(listings: s.listings, onSaved: () => ref.invalidate(myStorefrontProvider))),
                            icon: PhosphorIcon(PhosphorIconsBold.stack, size: 16),
                            label: Text(tr.bundleMake),
                          ),
                        ),
                        const Gap(8),
                      ],
                      if (s.listings.isNotEmpty) ...[
                        Align(
                          alignment: Alignment.centerLeft,
                          child: TextButton.icon(key: const Key('shop-import'), onPressed: () => openImportProducts(context), icon: PhosphorIcon(PhosphorIconsBold.downloadSimple, size: 16), label: Text(tr.importTitle)),
                        ),
                        const Gap(4),
                      ],
                      if (s.listings.length > 3) ...[
                        StoreShopFilters(listings: s.listings, query: query.value, shelf: shelf.value, onQuery: (v) => query.value = v, onShelf: (v) => shelf.value = v),
                        const Gap(12),
                      ],
                      if (s.listings.isEmpty)
                        KitCard(
                          padding: const EdgeInsets.all(20),
                          child: Column(children: [
                            const KitIconBox(PhosphorIconsFill.package, size: 48),
                            const Gap(10),
                            Text(tr.addYourFirstProductOrService, textAlign: TextAlign.center, style: context.typo.bodyMedium.copyWith(color: AppColors.grey800)),
                            const Gap(12),
                            KitPrimaryButton(label: tr.addListing, icon: PhosphorIconsBold.plus, navy: true, onPressed: addListing),
                            const Gap(8),
                            // Already selling on WhatsApp, Instagram or elsewhere: bring those products in from pictures.
                            OutlinedButton.icon(key: const Key('shop-import-first'), onPressed: () => openImportProducts(context), icon: PhosphorIcon(PhosphorIconsBold.downloadSimple, size: 16), label: Text(tr.importTitle)),
                          ]),
                        )
                      else if (shown.isEmpty)
                        Padding(padding: const EdgeInsets.all(20), child: Text(tr.storeNoProductsMatch(query.value.trim()), textAlign: TextAlign.center, style: context.typo.bodySmall.copyWith(color: AppColors.grey600))),
                      for (final l in shown) Padding(padding: const EdgeInsets.only(bottom: 8), child: _OwnerListingCard(store: s, l: l, now: now, act: act)),
                    ],
                  _StoreTab.reviews => [
                      StoreReviewsTab(profile: profile),
                      const Gap(10),
                      Text(tr.storeReviewsOnlyFinished, key: const Key('store-reviews-finished-only'), style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
                    ],
                  _StoreTab.about => [
                      StoreAboutTab(
                        store: s,
                        profile: profile,
                        onEdit: () => openEditShop(context, s, act),
                        // Storefront board: the seller's tools, each with what it is for.
                        footer: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                          for (final (key, icon, title, sub, open) in <(String, IconData, String, String, VoidCallback)>[
                            ('store-tool-where', PhosphorIconsBold.mapPin, tr.sellLocTitle, tr.storeToolWhereSub,
                                () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const StoreLocationScreen()))),
                            ('store-tool-questions', PhosphorIconsBold.chatsCircle, tr.growQuestions, tr.storeToolQuestionsSub, () => showSellerQuestionsInbox(context)),
                            ('store-tool-tell', PhosphorIconsBold.whatsappLogo, tr.sellBringTellTitle, tr.storeToolTellSub,
                                () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const BringTellScreen()))),
                            ('store-tool-paybtn', PhosphorIconsBold.cursorClick, tr.storeToolPayBtn, tr.storeToolPayBtnSub, () => PaymentLinksRoute().push(context)),
                            ('store-tool-badge', PhosphorIconsBold.sealCheck, tr.sellerBadge, tr.storeToolBadgeSub, () => SellerBadgeRoute().push(context)),
                            ('store-tool-wanted', PhosphorIconsBold.megaphone, tr.buy2RemWantedSub, tr.storeToolWantedSub, () => const WantedNearYouRoute().push(context)),
                            ('store-tool-business', PhosphorIconsBold.briefcase, tr.businessToolsTitle, tr.storeBusinessToolsSub, () => const BusinessToolsRoute().go(context)),
                          ]) ...[
                            KitOptionTile(
                              key: Key(key),
                              icon: icon,
                              title: title,
                              subtitle: sub,
                              selected: false,
                              trailing: PhosphorIcon(PhosphorIconsBold.caretRight, size: 14, color: AppColors.grey500),
                              onTap: open,
                            ),
                            const Gap(8),
                          ],
                        ]),
                      ),
                    ],
                  _StoreTab.grow => [StoreGrowTab(store: s, profile: profile, funnel: funnel, act: act)],
                },
              ]),
            ),
          );
        },
      ),
      floatingActionButton: store.value == null || tab.value != _StoreTab.shop ? null : FloatingActionButton.extended(
        backgroundColor: AppColors.primary,
        foregroundColor: AppColors.secondary,
        onPressed: () => CustomBottomSheet.show(context: context, child: ListingEditorSheet(shelves: storeShelves(store.value!.listings), onSave: (p) => act('upsertListing', p, tr.listingAdded))),
        icon: PhosphorIcon(PhosphorIconsBold.plus, size: 18, color: AppColors.secondary), label: Text(tr.addListing, style: context.typo.labelMedium.copyWith(color: AppColors.secondary, fontWeight: FontWeight.w600)),
      ),
    );
  }
}

/// Checkouts in the last 30 days: {checkouts, funded, awaitingPayment}.
final _funnelProvider = FutureProvider.autoDispose<Map<String, dynamic>?>((ref) async {
  if (ref.watch(guestModeProvider)) return {'checkouts': 58, 'funded': 14, 'awaitingPayment': 6};
  final r = await ref.watch(storefrontRepositoryProvider).action('storefrontSalesFunnel');
  return r.fold((m) => m, (_) => null);
});

class _HeaderAction extends StatelessWidget {
  const _HeaderAction({required this.icon, required this.label, required this.onTap});
  final IconData icon;
  final String label;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Material(
        color: Colors.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(12), side: const BorderSide(color: AppColors.outline)),
        child: InkWell(
          borderRadius: BorderRadius.circular(12),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(vertical: 10, horizontal: 6),
            child: Row(mainAxisAlignment: MainAxisAlignment.center, children: [
              PhosphorIcon(icon, size: 16, color: AppColors.secondary),
              const Gap(6),
              Flexible(child: Text(label, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.typo.labelMedium.copyWith(color: AppColors.secondary, fontWeight: FontWeight.w600))),
            ]),
          ),
        ),
      );
}

/// One product on the owner's shelf: photo, label, price, what buyers see, and the edit menu.
class _OwnerListingCard extends ConsumerWidget {
  const _OwnerListingCard({required this.store, required this.l, required this.now, required this.act});
  final Storefront store;
  final StoreListing l;
  final DateTime now;
  final StoreAct act;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final s = store;
    final price = l.priceAt(now);
    final tag = listingTag(l, now);
    void edit() => CustomBottomSheet.show(context: context, child: ListingEditorSheet(listing: l, shelves: storeShelves(s.listings), onSave: (p) => act('upsertListing', p, tr.saved)));
    return KitCard(
      padding: const EdgeInsets.all(12),
      onTap: edit,
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        ClipRRect(
          borderRadius: BorderRadius.circular(12),
          child: SizedBox(
            width: 64,
            height: 64,
            child: l.photoKeys.isEmpty
                ? ColoredBox(color: AppColors.infoLight, child: Center(child: PhosphorIcon(l.category == 'physical_goods' ? PhosphorIconsDuotone.package : PhosphorIconsDuotone.briefcase, size: 28, color: AppColors.secondary)))
                : ProofThumbs(keys: [l.photoKeys.first], opens: false),
          ),
        ),
        const Gap(12),
        Expanded(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (tag != null) ...[KitPill(tag.text, tone: tag.tone), const Gap(4)],
            Text(l.title, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.typo.labelMedium.copyWith(color: AppColors.grey1000, fontWeight: FontWeight.w600)),
            const Gap(2),
            Row(children: [
              Text(naira(price), style: context.typo.titleSmall.copyWith(color: AppColors.grey1000)),
              if (price < l.price) ...[
                const Gap(6),
                Text(naira(l.price), style: context.typo.bodySmall.copyWith(color: AppColors.grey500, decoration: TextDecoration.lineThrough)),
              ],
            ]),
            const Gap(2),
            Text(
              [deliveryLine(l), tr.storeSoldCount(l.soldCount), if (l.stock != null) tr.storeInStock(l.stock!), if (l.boostedUntil?.isAfter(now) ?? false) tr.boostedPill].join(' · '),
              maxLines: 1,
              overflow: TextOverflow.ellipsis,
              style: context.typo.bodySmall.copyWith(color: AppColors.grey600),
            ),
          ]),
        ),
        PopupMenuButton<String>(
          icon: PhosphorIcon(PhosphorIconsBold.dotsThreeVertical, size: 20, color: AppColors.grey800),
          onSelected: (value) async {
            switch (value) {
              case 'edit':
                edit();
              case 'restockDemand':
                final result = ref.read(storefrontRepositoryProvider).action('restockDemand', {'listingId': l.id}).then((r) => r.getOrThrow());
                await showDialog<void>(context: context, builder: (dialog) => AlertDialog(
                  title: Text(l.title),
                  content: FutureBuilder<Map<String, dynamic>>(
                    future: result,
                    builder: (_, snapshot) {
                      if (snapshot.hasError) return Text(failureText(snapshot.error!));
                      if (!snapshot.hasData) return const LinearProgressIndicator();
                      return Text(tr.businessRestockDemand(snapshot.data!['count'] as int));
                    },
                  ),
                  actions: [TextButton(onPressed: () => Navigator.pop(dialog), child: Text(tr.close))],
                ));
              case 'draftPromotion':
                await showModalBottomSheet<void>(
                  context: context,
                  isScrollControlled: true,
                  useSafeArea: true,
                  builder: (_) => AvaDraftSheet(
                    agent: 'SELLER',
                    initialPrompt: tr.businessPromotionPrompt,
                    facts: jsonEncode({
                      'title': l.title,
                      'description': l.description,
                      'price_naira': price,
                      'shop_link': s.url,
                      if (l.stock != null) 'units_remaining': l.stock,
                      if (price < l.price) 'offer_ends_at': l.priceDropEndsAt,
                    }),
                  ),
                );
              case 'share':
                shareText(context, tr.businessShareListing(l.title, naira(l.priceAt(DateTime.now())), s.name, s.url));
              case 'boost':
                await boostListingFlow(context, ref, l, act);
              case 'startDrop':
                showDialog<void>(
                  context: context,
                  builder: (_) => _PriceDropDialog(
                    listing: l,
                    onSave: (params) => act('startPriceDrop', params, tr.businessPriceDropLive),
                  ),
                );
              case 'endDrop':
                final confirmed = await showDialog<bool>(
                  context: context,
                  builder: (dialog) => AlertDialog(
                    title: Text(tr.businessEndPriceDrop),
                    content: Text(tr.businessEndPriceDropHelp),
                    actions: [
                      TextButton(onPressed: () => Navigator.pop(dialog), child: Text(tr.cancel)),
                      TextButton(onPressed: () => Navigator.pop(dialog, true), child: Text(tr.businessEndPriceDrop)),
                    ],
                  ),
                );
                if (confirmed == true && context.mounted) {
                  await act('endPriceDrop', {'id': l.id}, tr.businessPriceDropEnded);
                }
              case 'delete':
                final confirmed = await showDialog<bool>(
                  context: context,
                  builder: (dialog) => AlertDialog(
                    title: Text(tr.storeRemoveItemTitle),
                    content: Text(tr.storeRemoveItemBody(l.title)),
                    actions: [
                      TextButton(onPressed: () => Navigator.pop(dialog), child: Text(tr.cancel)),
                      TextButton(onPressed: () => Navigator.pop(dialog, true), child: Text(tr.remove)),
                    ],
                  ),
                );
                if (confirmed == true && context.mounted) {
                  await act('deleteListing', {'id': l.id}, tr.removed);
                }
            }
          },
          itemBuilder: (_) => [
            PopupMenuItem(value: 'edit', child: Text(tr.edit)),
            if (l.active && l.category == 'physical_goods' && l.stock == 0 && l.preOrderDeliveryDate == null)
              PopupMenuItem(value: 'restockDemand', child: Text(tr.businessRestockDemandTitle)),
            if (s.isLive && l.active && (l.stock == null || l.stock! > 0))
              ...[
                PopupMenuItem(value: 'share', child: Text(tr.businessShareItem)),
                if (l.category == 'physical_goods' && l.preOrderDeliveryDate == null)
                  PopupMenuItem(value: 'draftPromotion', child: Text(tr.businessDraftPromotion)),
                if (canBoost(s, l, now)) PopupMenuItem(value: 'boost', child: Text(tr.boostAction)),
              ],
            if (price < l.price)
              PopupMenuItem(value: 'endDrop', child: Text(tr.businessEndPriceDrop))
            else if (s.isLive && l.active && l.category == 'physical_goods' && (l.stock ?? 0) > 0)
              PopupMenuItem(value: 'startDrop', child: Text(tr.businessStartPriceDrop)),
            PopupMenuItem(value: 'delete', child: Text(tr.remove)),
          ],
        ),
      ]),
    );
  }
}

/// About tab editor: what buyers read before they order, and the WhatsApp number for orders.
class StoreDetailsSheet extends HookWidget {
  const StoreDetailsSheet({required this.store, required this.act});
  final Storefront store;
  final StoreAct act;
  @override
  Widget build(BuildContext context) {
    final bio = useTextEditingController(text: store.bio);
    final city = useTextEditingController(text: store.city);
    final delivery = useTextEditingController(text: store.deliveryInfo);
    final returns = useTextEditingController(text: store.returnsInfo);
    final hours = useTextEditingController(text: store.hours);
    final whatsapp = useTextEditingController(text: store.whatsapp);
    final pickupKey = useMemoized(GlobalKey<DeliveryAddressFormState>.new);
    final busy = useState(false);
    return SingleChildScrollView(
      child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Text(tr.storeEditDetails, style: context.typo.titleLarge),
        const Gap(12),
        TextField(controller: bio, maxLines: 3, maxLength: 500, decoration: InputDecoration(labelText: tr.aboutYourStore)),
        TextField(controller: city, textCapitalization: TextCapitalization.words, decoration: InputDecoration(labelText: tr.storeLocation)),
        const Gap(8),
        TextField(controller: delivery, maxLength: 140, decoration: InputDecoration(labelText: tr.delivery, hintText: tr.storeDeliveryHint, counterText: '')),
        const Gap(8),
        TextField(controller: returns, maxLength: 140, decoration: InputDecoration(labelText: tr.storeReturns, hintText: tr.storeReturnsHint, counterText: '')),
        const Gap(8),
        TextField(controller: hours, maxLength: 140, decoration: InputDecoration(labelText: tr.storeHours, hintText: tr.storeHoursHint, counterText: '')),
        const Gap(8),
        TextField(controller: whatsapp, keyboardType: TextInputType.phone, decoration: InputDecoration(labelText: tr.storeWhatsappNumber, helperText: tr.storeWhatsappHelp)),
        const Gap(18),
        Text(tr.shopPickupTitle, style: context.typo.titleSmall),
        const Gap(4),
        Text(store.courierReady ? tr.shopPickupSaved : tr.shopPickupHelp, style: context.typo.bodySmall),
        const Gap(8),
        DeliveryAddressForm(key: pickupKey, nameLabel: tr.shopPickupName, initialName: store.name),
        const Gap(14),
        KitPrimaryButton(
          label: tr.save,
          busy: busy.value,
          onPressed: () async {
            busy.value = true;
            final ok = await act('update', {
              'bio': bio.text.trim(), 'city': city.text.trim(), 'deliveryInfo': delivery.text.trim(),
              'returnsInfo': returns.text.trim(), 'hours': hours.text.trim(), 'whatsapp': whatsapp.text.trim(),
              // Only sent when the seller filled it in, so saving other details never wipes a saved pickup address.
              if (pickupKey.currentState?.place != null) 'pickupPlace': pickupKey.currentState!.place,
            }, tr.saved);
            if (!context.mounted) return;
            busy.value = false;
            if (ok) Navigator.pop(context);
          },
        ),
        const Gap(12),
      ]),
    );
  }
}

class _Locked extends StatelessWidget {
  const _Locked({required this.e, required this.hasBank});
  final StorefrontEligibility e;
  final bool hasBank;
  @override
  Widget build(BuildContext context) {
    final reqs = <(bool, String, String, VoidCallback?)>[
      (e.ninVerified, tr.storeReqId, tr.storeReqIdSub, () => VerifyIdentityRoute().push(context)),
      (e.lostDisputes == 0, tr.storeReqDisputes, e.lostDisputes == 0 ? tr.cleanRecord : tr.storeReqDisputesLost(e.lostDisputes), null),
      (hasBank, tr.storeReqBank, hasBank ? tr.storeReqBankDone : tr.storeReqBankTodo, () => PayoutDestinationRoute().push(context)),
    ];
    final met = reqs.where((r) => r.$1).length;
    return Center(
      child: ConstrainedBox(
        constraints: const BoxConstraints(maxWidth: 560),
        child: ListView(padding: const EdgeInsets.all(16), children: [
          Center(child: KitIconBox(PhosphorIconsFill.storefront, size: 64)),
          const Gap(14),
          Text(tr.storeUnlocksSoon, textAlign: TextAlign.center, style: context.typo.headlineSmall),
          const Gap(6),
          Text(tr.storeUnlocksSoonBody, textAlign: TextAlign.center, style: context.typo.bodyMedium.copyWith(color: AppColors.grey800)),
          const Gap(16),
          Row(children: [
            Expanded(
              child: ClipRRect(
                borderRadius: BorderRadius.circular(6),
                child: LinearProgressIndicator(value: met / reqs.length, minHeight: 8, backgroundColor: AppColors.surfaceSoft, valueColor: const AlwaysStoppedAnimation(AppColors.green700)),
              ),
            ),
            const Gap(10),
            Text(tr.storeReqProgress(met, reqs.length), style: context.typo.labelMedium.copyWith(color: AppColors.grey800, fontWeight: FontWeight.w600)),
          ]),
          const Gap(12),
          for (final (ok, t, d, go) in reqs)
            Padding(
              padding: const EdgeInsets.only(bottom: 8),
              child: Material(
                color: ok ? AppColors.successLight : Colors.white,
                shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14), side: BorderSide(color: ok ? AppColors.green200 : AppColors.outline)),
                child: InkWell(
                  borderRadius: BorderRadius.circular(14),
                  onTap: ok ? null : go,
                  child: Padding(
                    padding: const EdgeInsets.all(12),
                    child: Row(children: [
                      PhosphorIcon(ok ? PhosphorIconsFill.checkCircle : PhosphorIconsRegular.circle, size: 22, color: ok ? AppColors.green700 : AppColors.grey300),
                      const Gap(10),
                      Expanded(
                        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                          Text(t, style: context.typo.labelMedium.copyWith(color: AppColors.grey1000, fontWeight: FontWeight.w600)),
                          Text(d, style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
                        ]),
                      ),
                      if (!ok && go != null) PhosphorIcon(PhosphorIconsBold.caretRight, size: 14, color: AppColors.grey500),
                    ]),
                  ),
                ),
              ),
            ),
          const Gap(8),
          Text(tr.storeUntilThen, textAlign: TextAlign.center, style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
          const Gap(12),
          KitPrimaryButton(label: tr.storeCreatePaymentLinkInstead, icon: PhosphorIconsBold.linkSimple, navy: true, onPressed: () => PaymentLinksRoute().push(context)),
        ]),
      ),
    );
  }
}

class _CreateStore extends HookWidget {
  const _CreateStore({required this.onCreate});
  final Future<void> Function(Map<String, dynamic>) onCreate;
  @override
  Widget build(BuildContext context) {
    final name = useTextEditingController();
    final handle = useTextEditingController();
    final city = useTextEditingController();
    final bio = useTextEditingController();
    final busy = useState(false);
    useListenable(name); useListenable(handle); useListenable(city);
    final valid = RegExp(r'^[a-z0-9](?:[a-z0-9-]{1,22}[a-z0-9])$').hasMatch(handle.text);
    return ListView(padding: const EdgeInsets.all(16), children: [
      Text(tr.youReEligible, style: context.typo.headlineSmall),
      const Gap(12),
      TextField(controller: name, textCapitalization: TextCapitalization.words, decoration: InputDecoration(labelText: tr.storeName)),
      const Gap(8),
      TextField(controller: handle, inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[a-z0-9-]')), LengthLimitingTextInputFormatter(24)], decoration: InputDecoration(labelText: tr.link, prefixText: '${AppConfig.publicHost}/s/', errorText: handle.text.isNotEmpty && !valid ? tr.t324LowercaseLettersNumbersOr : null)),
      const Gap(8),
      // The area puts the shop in Find a product from the first day, so it is asked for here.
      AreaField(key: const Key('create-area'), controller: city, label: tr.editShopArea, helper: tr.editShopAreaHelp),
      const Gap(8),
      TextField(controller: bio, maxLines: 3, decoration: InputDecoration(labelText: tr.aboutYourStore)),
      const Gap(16),
      FilledButton(
        key: const Key('create-shop'),
        onPressed: name.text.trim().isNotEmpty && valid && city.text.trim().isNotEmpty && !busy.value
            ? () async {
                busy.value = true;
                final point = pointOfArea(city.text);
                await onCreate({'name': name.text.trim(), 'handle': handle.text, 'city': city.text.trim(), 'bio': bio.text.trim(), if (point != null) ...{'latitude': point.latitude, 'longitude': point.longitude}});
                busy.value = false;
              }
            : null,
        child: Text(tr.createStorefront),
      ),
    ]);
  }
}

class ListingEditorSheet extends HookConsumerWidget {
  const ListingEditorSheet({super.key, this.listing, required this.onSave, this.shelves = const [], this.start});
  final StoreListing? listing;
  /// For a new listing opened from a tool: 'pre' starts as a pre-order, 'booking' as a service with an appointment.
  final String? start;
  /// Shelves already used in this shop, offered as one-tap choices.
  final List<String> shelves;
  final Future<bool> Function(Map<String, dynamic>) onSave;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final title = useTextEditingController(text: listing?.title);
    final price = useTextEditingController(text: listing?.price.toString());
    final desc = useTextEditingController(text: listing?.description);
    final stock = useTextEditingController(text: listing?.stock?.toString());
    final weightKg = useTextEditingController(text: listing?.weightKg?.toString());
    final collection = useTextEditingController(text: listing?.collection);
    final tag = useTextEditingController(text: listing?.tag);
    final category = useState(listing?.category ?? (start == 'booking' ? 'service_work' : 'physical_goods'));
    final deliveryDate = useState(DateTime.tryParse(listing?.preOrderDeliveryDate ?? ''));
    final preOrder = useState(deliveryDate.value != null || (listing == null && start == 'pre'));
    final bookingTime = useState(DateTime.tryParse(listing?.bookingStartsAt ?? ''));
    final booking = useState(bookingTime.value != null || (listing == null && start == 'booking'));
    final bookingEnabled = booking.value && category.value == 'service_work';
    final methods = useState<Set<String>>({...?listing?.deliveryMethods, if (listing == null) ...['COURIER', 'MEETUP']});
    // Nearby and Nearby-Service: the shop's rider fee and day, and a service's call-out, parts and how it is priced.
    final riderFee = useTextEditingController(text: listing?.ownDeliveryFee?.round().toString());
    final riderDays = useState<int>(listing?.ownDeliveryDays ?? 0);
    final callOut = useTextEditingController(text: listing?.callOutFee?.round().toString());
    final parts = useState<bool>(listing?.partsIncluded ?? false);
    final afterLook = useState<bool>(listing?.quoteOnly ?? false);
    useListenable(riderFee); useListenable(callOut);
    final riderFeeValue = double.tryParse(riderFee.text);
    final callOutValue = double.tryParse(callOut.text);
    final termsValid = (riderFeeValue == null || (riderFeeValue >= 0 && riderFeeValue <= CleerRules.listingOwnDeliveryFeeMax)) &&
        (callOutValue == null || (callOutValue >= 0 && callOutValue <= CleerRules.listingCallOutFeeMax));
    final photos = useState<List<String>>(listing?.photoKeys ?? []);
    final video = useState<String?>(listing?.videoKey);
    final videoBusy = useState(false);
    final busy = useState(false);
    useListenable(title); useListenable(price); useListenable(stock); useListenable(collection);
    final remaining = bookingEnabled ? (listing?.stock ?? 1) : int.tryParse(stock.text);
    final canSaveBooking = !bookingEnabled || bookingTime.value != null;
    final preOrderEnabled = preOrder.value && category.value == 'physical_goods';
    final canSavePreOrder = !preOrderEnabled ||
        (deliveryDate.value != null && remaining != null && (remaining > 0 || listing != null));
    final p = double.tryParse(price.text) ?? 0;
    final selectedDate = preOrderEnabled && deliveryDate.value != null
        ? DateFormat('yyyy-MM-dd', 'en').format(deliveryDate.value!)
        : null;
    return SingleChildScrollView(child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(listing == null ? tr.newListing : tr.editListing, style: context.typo.titleLarge),
      Gap(12),
      if (listing == null) ...[
        VoiceListingButton(onDraft: (d) {
          if (d.title != null) title.text = d.title!;
          if (d.price != null) price.text = '${d.price}';
          if (d.stock != null) stock.text = '${d.stock}';
          if (d.tag != null) tag.text = d.tag!;
          if (d.description != null) desc.text = d.description!;
          if (d.category != null) category.value = d.category!;
        }),
        Gap(12),
      ],
      TextField(controller: title, decoration: InputDecoration(labelText: tr.title)),
      Gap(8),
      Row(children: [
        Expanded(child: TextField(controller: price, keyboardType: const TextInputType.numberWithOptions(decimal: true), inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))], decoration: InputDecoration(labelText: tr.price, prefixText: '₦'))),
        Gap(8),
        Expanded(child: TextField(controller: stock, enabled: !bookingEnabled, keyboardType: TextInputType.number, inputFormatters: [FilteringTextInputFormatter.digitsOnly], decoration: InputDecoration(labelText: tr.stockOptional))),
      ]),
      Gap(8),
      if (category.value == 'physical_goods' && !bookingEnabled) ...[
        TextField(
          controller: weightKg,
          keyboardType: const TextInputType.numberWithOptions(decimal: true),
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[0-9.]'))],
          decoration: InputDecoration(labelText: tr.listingWeightKg, helperText: tr.listingWeightHelp),
        ),
        Gap(8),
      ],
      // Ava rewrites the description and asks what is still missing (size, colour, condition and the like).
      Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          key: const Key('listing-ava-coach'),
          icon: const Icon(Icons.auto_awesome_rounded, size: 18),
          label: Text(tr.avaCoachButton),
          onPressed: () => guestGuard(context, ref, () async {
            if (title.text.trim().length < 2) {
              ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr.avaCoachNeedTitle)));
              return;
            }
            final draft = await showAvaListingCoach(context, title: title.text.trim(), description: desc.text.trim(), category: category.value);
            if (draft != null) desc.text = draft;
          }),
        ),
      ),
      TextField(controller: desc, maxLines: 2, decoration: InputDecoration(labelText: tr.description)),
      Gap(8),
      Row(children: [
        Expanded(child: TextField(controller: collection, maxLength: 24, textCapitalization: TextCapitalization.words, decoration: InputDecoration(labelText: tr.storeShelfLabel, hintText: tr.storeShelfHint, counterText: ''))),
        Gap(8),
        Expanded(child: TextField(controller: tag, maxLength: 24, decoration: InputDecoration(labelText: tr.storeTagLabel, hintText: tr.storeTagHint, counterText: ''))),
      ]),
      if (shelves.isNotEmpty) ...[
        Gap(6),
        Wrap(spacing: 6, runSpacing: 6, children: [for (final shelf in shelves) KitChip(label: shelf, selected: collection.text.trim() == shelf, onTap: () => collection.text = shelf)]),
      ],
      Gap(8),
      SegmentedButton<String>(segments: [ButtonSegment(value: 'physical_goods', label: Text(tr.product)), ButtonSegment(value: 'service_work', label: Text(tr.service))], selected: {category.value}, onSelectionChanged: listing?.bookingStartsAt != null
          ? null
          : (s) => category.value = s.first),
      if (category.value == 'service_work' && (listing == null || listing!.bookingStartsAt != null)) ...[
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(tr.businessBooking),
          subtitle: Text(tr.businessBookingSellerHelp),
          value: booking.value,
          onChanged: busy.value || listing != null ? null : (enabled) => booking.value = enabled,
        ),
        if (bookingEnabled)
          OutlinedButton.icon(
            icon: const Icon(Icons.event_outlined),
            label: Text(bookingTime.value == null
                ? tr.businessChooseBookingTime
                : tr.businessAppointmentAt(DateFormat('d MMM yyyy, h:mm a').format(
                    bookingTime.value!.toUtc().add(const Duration(hours: 1)),
                  ))),
            onPressed: busy.value || listing != null ? null : () async {
              final wat = DateTime.now().toUtc().add(const Duration(hours: 1));
              final today = DateTime(wat.year, wat.month, wat.day);
              final date = await showDatePicker(
                context: context,
                firstDate: today,
                lastDate: DateTime(today.year + 2, today.month, today.day),
                initialDate: today,
              );
              if (!context.mounted || date == null) return;
              final time = await showTimePicker(
                context: context,
                initialTime: TimeOfDay(hour: wat.hour, minute: wat.minute),
                helpText: tr.businessChooseBookingTime,
              );
              if (!context.mounted || time == null) return;
              final chosen = DateTime.utc(date.year, date.month, date.day, time.hour, time.minute)
                  .subtract(const Duration(hours: 1));
              if (!chosen.isAfter(DateTime.now())) {
                ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr.businessBookingFutureTime)));
                return;
              }
              bookingTime.value = chosen;
            },
          ),
      ],
      if (category.value == 'physical_goods') ...[
        SwitchListTile(
          contentPadding: EdgeInsets.zero,
          title: Text(tr.businessPreOrder),
          subtitle: Text(tr.businessPreOrderSellerHelp),
          value: preOrder.value,
          onChanged: busy.value ? null : (enabled) => preOrder.value = enabled,
        ),
        if (preOrderEnabled)
          OutlinedButton.icon(
            icon: const Icon(Icons.event_outlined),
            label: Text(deliveryDate.value == null
                ? tr.businessChooseDeliveryDate
                : tr.businessDeliverBy(DateFormat('d MMM yyyy').format(deliveryDate.value!))),
            onPressed: busy.value ? null : () async {
              final lagos = DateTime.now().toUtc().add(const Duration(hours: 1));
              final tomorrow = DateTime(lagos.year, lagos.month, lagos.day + 1);
              final current = deliveryDate.value;
              final lastDate = DateTime(tomorrow.year + 2, tomorrow.month, tomorrow.day);
              final selected = await showDatePicker(
                context: context,
                firstDate: tomorrow,
                lastDate: lastDate,
                initialDate: current == null || current.isBefore(tomorrow) || current.isAfter(lastDate)
                    ? tomorrow
                    : current,
              );
              if (context.mounted && selected != null) deliveryDate.value = selected;
            },
          ),
        Gap(8),
        Wrap(spacing: 6, children: [for (final m in [('COURIER', tr.courier), ('RIDER', tr.rider), ('BUS', tr.bus), ('MEETUP', tr.meetup)])
          FilterChip(label: Text(m.$2), selected: methods.value.contains(m.$1), onSelected: (v) { final n = {...methods.value}; v ? n.add(m.$1) : n.remove(m.$1); methods.value = n; })]),
        if (methods.value.contains('RIDER')) ...[
          const Gap(8),
          TextField(
            key: const Key('listing-rider-fee'),
            controller: riderFee,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(5)],
            decoration: InputDecoration(labelText: tr.sellRiderFeeLabel, helperText: tr.sellRiderFeeHelp(naira(CleerRules.listingOwnDeliveryFeeMax)), helperMaxLines: 2),
          ),
          const Gap(6),
          Text(tr.sellRiderWhen, style: context.typo.bodySmall.copyWith(color: AppColors.grey700)),
          Wrap(spacing: 6, children: [
            for (final d in const [0, 1, 2])
              ChoiceChip(key: Key('listing-rider-days-$d'), label: Text(shopRiderWhen(d)), selected: riderDays.value == d, onSelected: (_) => riderDays.value = d),
          ]),
        ],
      ],
      if (category.value == 'service_work' && !bookingEnabled) ...[
        const Gap(8),
        TextField(
          key: const Key('listing-call-out'),
          controller: callOut,
          keyboardType: TextInputType.number,
          inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(6)],
          decoration: InputDecoration(labelText: tr.sellCallOutLabel, helperText: tr.sellCallOutHelp, helperMaxLines: 2),
        ),
        SwitchListTile(key: const Key('listing-parts'), contentPadding: EdgeInsets.zero, title: Text(tr.sellPartsIncluded), value: parts.value, onChanged: busy.value ? null : (v) => parts.value = v),
        SwitchListTile(
          key: const Key('listing-after-look'),
          contentPadding: EdgeInsets.zero,
          title: Text(tr.sellPricedAfterLook),
          subtitle: Text(tr.sellPricedAfterLookHelp),
          value: afterLook.value,
          onChanged: busy.value ? null : (v) => afterLook.value = v,
        ),
      ],
      const Gap(8),
      // Shop files live in storefronts/, which buyers can open even when signed out.
      if (photos.value.isNotEmpty) ...[
        ListingPhotoStrip(keys: photos.value, onRemove: (k) => photos.value = [...photos.value]..remove(k)),
        const Gap(8),
      ],
      OutlinedButton.icon(onPressed: () async { final k = await pickAndUploadPhotos(context, ref, scope: 'listing', folder: 'storefronts'); if (k != null) photos.value = [...photos.value, ...k]; }, icon: const Icon(Icons.add_a_photo_outlined), label: Text(photos.value.isEmpty ? tr.addPhotos : tr.storeAddMorePhotos)),
      const Gap(8),
      OutlinedButton.icon(
        onPressed: videoBusy.value
            ? null
            : video.value != null
                ? () => video.value = null
                : () async {
                    final f = await ImagePicker().pickVideo(source: ImageSource.gallery, maxDuration: const Duration(seconds: 60));
                    if (f == null) return;
                    if (await f.length() > 30 * 1024 * 1024) {
                      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr.videoTooLarge)));
                      return;
                    }
                    videoBusy.value = true;
                    try {
                      video.value = await ref.uploadProof(f, folder: 'storefronts', scope: 'video');
                    } catch (e) {
                      if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(e))));
                    } finally {
                      videoBusy.value = false;
                    }
                  },
        icon: Icon(video.value != null ? Icons.videocam : Icons.videocam_outlined),
        label: Text(videoBusy.value ? tr.videoUploading : video.value != null ? tr.videoAdded : tr.videoAdd),
      ),
      const Gap(12),
      SizedBox(width: double.infinity, child: FilledButton(
        onPressed: title.text.trim().isNotEmpty && p >= 100 && !busy.value && canSavePreOrder && canSaveBooking && termsValid ? () async {
          busy.value = true;
          final saved = await onSave({
            if (listing != null) 'id': listing!.id,
            'title': title.text.trim(),
            'price': p,
            if (listing != null) 'expectedPrice': listing!.price,
            'description': desc.text.trim(),
            'category': category.value,
            'collection': collection.text.trim(),
            'tag': tag.text.trim(),
            if (listing == null && bookingEnabled) 'bookingStartsAt': bookingTime.value!.toUtc().toIso8601String(),
            if (listing == null || selectedDate != listing!.preOrderDeliveryDate) ...{
              'preOrderDeliveryDate': selectedDate,
              if (listing != null) 'expectedPreOrderDate': listing!.preOrderDeliveryDate,
            },
            if (listing == null || remaining != listing!.stock) ...{
              'stock': remaining,
              if (listing != null) 'expectedStock': listing!.stock,
            },
            'deliveryMethods': methods.value.toList(),
            if (category.value == 'physical_goods' && methods.value.contains('RIDER')) ...{
              'ownDeliveryFee': riderFeeValue,
              'ownDeliveryDays': riderFeeValue == null ? null : riderDays.value,
            } else ...{'ownDeliveryFee': null, 'ownDeliveryDays': null},
            if (category.value == 'service_work' && !bookingEnabled) ...{
              'callOutFee': callOutValue ?? 0,
              'partsIncluded': parts.value,
              'priceKind': afterLook.value ? 'QUOTE' : 'FIXED',
            },
            if (category.value == 'physical_goods' && (double.tryParse(weightKg.text) != listing?.weightKg)) 'weightKg': double.tryParse(weightKg.text),
            'photos': [for (final k in photos.value) {'key': k}],
            if (video.value != listing?.videoKey) 'videoKey': video.value,
          });
          if (context.mounted) {
            if (saved) {
              Navigator.pop(context);
            } else {
              busy.value = false;
            }
          }
        } : null,
        child: Text(tr.save),
      )),
      const Gap(12),
    ]));
  }
}


class _PriceDropDialog extends HookWidget {
  const _PriceDropDialog({required this.listing, required this.onSave});

  final StoreListing listing;
  final Future<bool> Function(Map<String, dynamic>) onSave;

  @override
  Widget build(BuildContext context) {
    final percent = useState(10);
    final hours = useState(24);
    final saving = useState(false);
    final price = (listing.price * (100 - percent.value)).round() / 100;
    return AlertDialog(
      scrollable: true,
      title: Text(tr.businessStartPriceDrop),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(listing.title),
          DropdownButtonFormField<int>(
            initialValue: percent.value,
            decoration: InputDecoration(labelText: tr.businessDiscount),
            onChanged: saving.value ? null : (value) {
              if (value != null) percent.value = value;
            },
            items: [
              for (final value in [5, 10, 15, 20])
                DropdownMenuItem(value: value, child: Text('$value%')),
            ],
          ),
          DropdownButtonFormField<int>(
            initialValue: hours.value,
            decoration: InputDecoration(labelText: tr.businessOfferLength),
            onChanged: saving.value ? null : (value) {
              if (value != null) hours.value = value;
            },
            items: [
              for (final value in [24, 48, 72])
                DropdownMenuItem(value: value, child: Text(tr.businessOfferHours(value))),
            ],
          ),
          const Gap(16),
          Text(tr.businessOfferPrice(naira(price))),
        ],
      ),
      actions: [
        TextButton(
          onPressed: saving.value ? null : () => Navigator.pop(context),
          child: Text(tr.cancel),
        ),
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
          onPressed: saving.value || price < 100 ? null : () async {
            saving.value = true;
            final saved = await onSave({
              'id': listing.id, 'percent': percent.value, 'hours': hours.value,
            });
            if (!context.mounted) return;
            if (saved) {
              Navigator.pop(context);
            } else {
              saving.value = false;
            }
          },
          child: Text(tr.businessStartPriceDrop),
        ),
      ],
    );
  }
}

class _LowStockCard extends StatelessWidget {
  const _LowStockCard({required this.listings});

  final List<StoreListing> listings;

  @override
  Widget build(BuildContext context) => Card(
    child: Padding(
      padding: const EdgeInsets.all(16),
      child: Column(
        crossAxisAlignment: CrossAxisAlignment.start,
        children: [
          Text(tr.businessLowStock, style: context.typo.titleMedium),
          const Gap(8),
          for (final listing in listings)
            Text(tr.businessUnitsLeft(listing.title, listing.stock!)),
          AvaDraftButton(
            agent: 'SELLER',
            initialPrompt: tr.businessRestockDraftPrompt,
            factsBuilder: () => jsonEncode([
              for (final listing in listings)
                {'product': listing.title, 'units_remaining': listing.stock},
            ]),
          ),
        ],
      ),
    ),
  );
}

/// The seller's answer inbox for questions buyers asked on listings.
void showSellerQuestionsInbox(BuildContext context) => CustomBottomSheet.show(
      context: context,
      child: SafeArea(
        child: Padding(
          padding: EdgeInsets.fromLTRB(20, 8, 20, 20 + MediaQuery.viewInsetsOf(context).bottom),
          child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Text(tr.qaInboxTitle, style: context.typo.titleMedium.copyWith(color: AppColors.grey1000)),
            const Gap(12),
            const Flexible(child: SingleChildScrollView(child: SellerQuestionsList())),
          ]),
        ),
      ),
    );

/// Owner only: questions buyers asked on listings, with how many still need an answer. Opens the answer inbox.
class OwnerQuestionsRow extends ConsumerWidget {
  const OwnerQuestionsRow({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final loaded = ref.watch(sellerQuestionsProvider(null));
    final open = (loaded.value ?? const []).where((q) => q.answer == null).length;
    return KitCard(
      padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
      onTap: () => showSellerQuestionsInbox(context),
      child: Row(children: [
        PhosphorIcon(PhosphorIconsFill.chatsCircle, size: 20, color: AppColors.secondary),
        const Gap(10),
        Expanded(child: Text(tr.qaInboxTitle, style: context.typo.labelMedium.copyWith(color: AppColors.grey1000, fontWeight: FontWeight.w600))),
        if (loaded.hasValue)
          Text(open > 0 ? tr.qaInboxRow(open) : tr.qaInboxAllAnswered, style: context.typo.bodySmall.copyWith(fontWeight: FontWeight.w600, color: open > 0 ? AppColors.amberStrong : AppColors.green700)),
        const Gap(4),
        PhosphorIcon(PhosphorIconsBold.caretRight, size: 14, color: AppColors.grey500),
      ]),
    );
  }
}
