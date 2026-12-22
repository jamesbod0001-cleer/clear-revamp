import 'package:cleer/domain/services/low_data.dart';
import 'package:cleer/domain/services/checkout_recovery.dart';
import 'package:cleer/ui/service/service_booking_screens.dart' show ServiceBookingPicker;
import 'package:cleer/ui/core/widgets/request_failure_view.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/ui/storefront/widgets/buy_delivery_sheet.dart';
import 'package:cleer/ui/core/widgets/dead_end.dart';
import 'package:cleer_core/utils/fee_calculator.dart';
import 'package:cleer/ui/core/widgets/payment_breakdown_card.dart';
import 'dart:async';
import 'dart:math' as math;
import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/delivery/widgets/delivery_sheets.dart';
import 'package:cleer/ui/kyc/widgets/limit_gate.dart' show ensureWithinLimit;
import 'package:cleer/ui/statements/statement_screens.dart' show naira;
import 'package:cleer/ui/preview/guest_gate.dart';
import 'package:cleer/domain/use_cases/auth/auth_use_case.dart';
import 'package:cleer/ui/auth/auth_state.dart';
import 'package:go_router/go_router.dart';
import 'package:cleer_api/cleer_api.dart';
import 'package:cleer_core/config/cleer_rules.dart';
import 'package:cleer_core/models/v5/v5_models.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:hooks_riverpod/legacy.dart';
import 'package:intl/intl.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/common/with_cleer_label.dart';
import 'package:cleer/ui/storefront/widgets/storefront_shared.dart';
import 'package:cleer/ui/storefront/widgets/listing_questions.dart';
import 'package:cleer/ui/storefront/widgets/storefront_bundles.dart';
import 'package:cleer/domain/use_cases/storage/storage_use_case.dart';
import 'package:cleer_ui/widgets/bottom_sheets/custom_bottom_sheet.dart';
import 'package:url_launcher/url_launcher.dart';

/// Route: PublicStorefrontRoute (/s/:handle) — public, like /a/:shortCode. "Buy safely" creates an escrow agreement.
class PublicStorefrontScreen extends HookConsumerWidget {
  const PublicStorefrontScreen({super.key, required this.handle, this.fromBadge = false, this.listingId, this.bringToken, this.buyNow = false, this.srcTag});
  final String handle;
  final bool fromBadge;

  /// From "Buy with escrow" in Find a product: that listing is shown first.
  final String? listingId;

  /// From "Buy safely" on a Find result: checkout for [listingId] opens straight away, with no second tap here.
  final bool buyNow;

  /// From a seller's own WhatsApp message (Bring-2): lets the seller see that this customer opened the shop.
  final String? bringToken;

  /// Growth hub: the tagged share link this visit came from (?src=ig-bio). Sent with the view and with an order.
  final String? srcTag;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(publicStorefrontProvider(handle));
    final lowData = ref.watch(lowDataModeProvider).value ?? false;
    final tab = useState(0);
    final query = useState('');
    final shelf = useState<String?>(null);
    useEffect(() {
      final shop = async.value;
      if (shop != null && shop.isLive) {
        final repository = ref.read(growthRepositoryProvider);
        // The seller looking at their own shop is not a store view.
        final ownShop = ref.exists(userProfileProvider) && ref.read(userProfileProvider).value?.id == shop.ownerId;
        unawaited(Future<void>(() async {
          for (final kind in [if (!ownShop) 'storeView', if (fromBadge) 'badgeVisit', if (!ownShop && bringToken != null) 'bringOpened']) {
            try {
              await runPublic(repository, kind, {'handle': handle, if (kind == 'bringOpened') 'token': bringToken, if (kind == 'storeView' && srcTag != null) 'src': srcTag});
            } catch (_) {
              // Analytics must not interrupt a shop visit.
            }
          }
        }));
      }
      return null;
    }, [fromBadge, handle, bringToken, srcTag, async.value?.isLive]);
    return Scaffold(
      backgroundColor: AppColors.surfaceMuted,
      appBar: AppBar(
        backgroundColor: AppColors.surfaceMuted,
        title: Text(async.value?.name ?? tr.storefront),
        // Trust-Public: the figures below were read from Cleer when this page opened, not copied onto it.
        actions: [
          IconButton(tooltip: lowData ? 'Turn off low data mode' : 'Turn on low data mode', icon: Icon(lowData ? Icons.data_saver_on : Icons.data_saver_off), onPressed: () => ref.read(lowDataModeProvider.notifier).toggle()),
          if (async.value?.isLive == true)
            Padding(
              padding: const EdgeInsets.only(right: 12),
              child: KitPill(tr.storeCheckedJustNow, key: const Key('store-checked-now'), tone: KitTone.good, icon: PhosphorIconsBold.sealCheck),
            ),
        ],
      ),
      body: async.when(
        loading: () => const Center(child: CircularProgressIndicator(color: AppColors.brandDeep)),
        // A failed load is not a missing shop: offer another try instead of a dead end.
        error: (e, _) => RequestFailureView(error: e, onRetry: () => ref.invalidate(publicStorefrontProvider(handle))),
        data: (s) {
          if (s == null || !s.isLive) {
            return Center(
              child: ConstrainedBox(
                constraints: const BoxConstraints(maxWidth: 480),
                child: Padding(
                  padding: const EdgeInsets.all(24),
                  child: Column(mainAxisSize: MainAxisSize.min, children: [
                    if (s == null)
                      // No shop has this address: say so loudly, because copycat pages share look-alike links.
                      Container(
                        padding: const EdgeInsets.all(16),
                        margin: const EdgeInsets.only(bottom: 16),
                        decoration: BoxDecoration(color: AppColors.errorLight, borderRadius: BorderRadius.circular(16), border: Border.all(color: AppColors.error, width: 2)),
                        child: Row(children: [
                          const PhosphorIcon(PhosphorIconsFill.warningOctagon, size: 28, color: AppColors.error),
                          const Gap(12),
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              Text(tr.notACleerSeller, style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: AppColors.error)),
                              const Gap(2),
                              Text(tr.noShopOnCleerHasThis('$handle'), style: const TextStyle(fontSize: 13, height: 1.4, color: AppColors.grey800)),
                            ]),
                          ),
                        ]),
                      )
                    else
                      const KitIconBox(PhosphorIconsFill.storefront, size: 64, bg: AppColors.grayComponent, fg: AppColors.grey600),
                    const Gap(14),
                    Text(s == null ? tr.thisStorefrontDoesnTExist : tr.storeNotOpenTitle, textAlign: TextAlign.center, style: context.typo.titleMedium.copyWith(color: AppColors.grey1000)),
                    const Gap(6),
                    Text(
                      s == null
                          ? tr.storeNotFoundBody
                          : s.status == 'SUSPENDED' ? tr.storefrontSellerNotVerified : tr.storeNotOpenBody,
                      textAlign: TextAlign.center,
                      style: context.typo.bodySmall.copyWith(color: AppColors.grey600, height: 1.45),
                    ),
                    const Gap(18),
                    // Someone sent this link: let them check who they are dealing with, or find the item from a real Cleer seller.
                    DeadEndAction(label: tr.findCheckSellerOrLink, filled: true, onPressed: () => const ScamCheckRoute().push(context)),
                    const Gap(8),
                    DeadEndAction(label: tr.nearbyTitle, onPressed: () => const NearbyStorefrontsRoute().push(context)),
                    const Gap(6),
                    const GoToCleerButton(),
                  ]),
                ),
              ),
            );
          }
          final profile = ref.watch(sellerProfileProvider(handle)).value ?? const SellerProfile();
          final q = query.value.trim().toLowerCase();
          // Autopilot "pause my shop when stock is zero": buyers don't see sold-out items; the owner still does.
          final hideSoldOut = s.hideSoldOut && !(ref.exists(userProfileProvider) && ref.read(userProfileProvider).value?.id == s.ownerId);
          final ordered = [
            ...s.listings.where((l) => l.id == listingId),
            ...s.listings.where((l) => l.id != listingId),
          ].where((l) => inShelf(l, shelf.value) && (q.isEmpty || l.title.toLowerCase().contains(q)) && !(hideSoldOut && l.stock == 0)).toList();
          // The shop's name: buyers came to this shop, and may not know the owner's own name.
          final seller = s.name;
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                children: [
                  StoreHeader(store: s, profile: profile, lowData: lowData),
                  const Gap(10),
                  KitBanner(tone: KitTone.good, icon: PhosphorIconsFill.shieldCheck, text: tr.storeEscrowBar(seller)),
                  const Gap(10),
                  StoreStatsStrip(store: s, profile: profile),
                  if (s.offerPickup) ...[
                    const Gap(8),
                    Align(alignment: Alignment.centerLeft, child: KitPill(tr.sellLocPickupPill, key: const Key('store-pickup'), tone: KitTone.good, icon: PhosphorIconsBold.storefront)),
                  ],
                  if ((s.whatsapp ?? '').isNotEmpty) ...[
                    const Gap(10),
                    SizedBox(
                      height: 46,
                      child: OutlinedButton.icon(
                        style: OutlinedButton.styleFrom(backgroundColor: AppColors.successLight, foregroundColor: AppColors.success, side: const BorderSide(color: AppColors.green200), shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(14))),
                        onPressed: () => launchUrl(
                          Uri.https('wa.me', '/${s.whatsapp!.replaceAll(RegExp(r'\D'), '')}', {'text': tr.storeWhatsappOrderText(s.name, s.url)}),
                          mode: LaunchMode.externalApplication,
                        ),
                        icon: PhosphorIcon(PhosphorIconsFill.whatsappLogo, size: 18),
                        label: Text(tr.storeOrderOnWhatsapp),
                      ),
                    ),
                    const Gap(4),
                    Text(tr.storeWhatsappPayNote, textAlign: TextAlign.center, style: context.typo.bodySmall.copyWith(color: AppColors.grey600, fontSize: 11)),
                  ],
                  const Gap(14),
                  KitSegments<int>(
                    items: [
                      (0, '${tr.storeTabShop} · ${s.listings.length}', null),
                      (1, profile.reviewCount == 0 ? tr.storeTabReviews : '${tr.storeTabReviews} · ${profile.reviewCount}', null),
                      (2, tr.storeTabAbout, null),
                    ],
                    value: tab.value,
                    onChanged: (v) => tab.value = v,
                  ),
                  const Gap(14),
                  if (tab.value == 0) ...[
                    // Svc-4: a shop with appointment slots leads with "pick a style, then a time".
                    if (ServiceBookingPicker.openSlots(s.listings, DateTime.now()).isNotEmpty) ...[
                      ServiceBookingPicker(
                        listings: s.listings,
                        seller: seller,
                        slotCard: (slot) => _ListingCard(
                          srcTag: srcTag,
                          key: ValueKey('pick-${slot.id}'),
                          l: slot,
                          ownerId: s.ownerId,
                          courierReady: s.courierReady,
                          noShowWait: s.bookingNoShowOff ? null : CleerRules.bookingNoShowWait.inMinutes,
                          promo: ref.watch(shopPromoProvider(handle)),
                          onPromoRejected: () => ref.read(shopPromoProvider(handle).notifier).state = null,
                          onRefresh: () => ref.invalidate(publicStorefrontProvider(handle)),
                        ),
                      ),
                      const Gap(12),
                    ],
                    if (s.listings.length > 3) ...[
                      StoreShopFilters(listings: s.listings, query: query.value, shelf: shelf.value, onQuery: (v) => query.value = v, onShelf: (v) => shelf.value = v),
                      const Gap(12),
                    ],
                    if (s.listings.isNotEmpty) ...[
                      _PromoEntry(handle: handle, listingId: (s.listings.where((l) => l.priceAt(DateTime.now()) >= l.price).firstOrNull ?? s.listings.first).id),
                      const Gap(12),
                    ],
                    for (final l in ordered)
                      _ListingCard(
                        srcTag: srcTag,
                        key: ValueKey(l.id),
                        buyNow: buyNow && l.id == listingId,
                        l: BundleView.of(l, s.listings) == null ? l : withBundleStock(l, BundleView.of(l, s.listings)!),
                        bundle: BundleView.of(l, s.listings),
                        ownerId: s.ownerId,
                        courierReady: s.courierReady,
                        noShowWait: s.bookingNoShowOff ? null : CleerRules.bookingNoShowWait.inMinutes,
                        promo: ref.watch(shopPromoProvider(handle)),
                        onPromoRejected: () => ref.read(shopPromoProvider(handle).notifier).state = null,
                        onRefresh: () =>
                            ref.invalidate(publicStorefrontProvider(handle)),
                      ),
                    if (s.listings.isEmpty) Text(tr.noListingsYet)
                    else if (ordered.isEmpty) Padding(padding: const EdgeInsets.all(20), child: Text(tr.storeNoProductsMatch(query.value.trim()), textAlign: TextAlign.center, style: context.typo.bodySmall.copyWith(color: AppColors.grey600))),
                  ] else if (tab.value == 1) ...[
                    StoreReviewsTab(profile: profile),
                    const Gap(10),
                    Text(tr.storeReviewsOnlyPaid(seller), key: const Key('store-reviews-paid-only'), style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
                  ] else
                    StoreAboutTab(store: s, profile: profile),
                  // Trust-Public: from the reviews or the seller's details, the way to pay, and a way to report the page.
                  if (tab.value != 0 && s.listings.isNotEmpty) ...[
                    const Gap(16),
                    FilledButton.icon(
                      key: const Key('store-pay-safely'),
                      onPressed: () => tab.value = 0,
                      icon: const PhosphorIcon(PhosphorIconsFill.shieldCheck, size: 18),
                      label: Text(tr.storePaySafely(seller)),
                    ),
                  ],
                  const Gap(8),
                  Center(
                    child: TextButton.icon(
                      key: const Key('store-report-page'),
                      style: TextButton.styleFrom(foregroundColor: AppColors.grey600),
                      onPressed: () => CustomBottomSheet.show(context: context, scrollable: true, child: ReportShopSheet(handle: handle)),
                      icon: const PhosphorIcon(PhosphorIconsBold.flag, size: 16),
                      label: Text(tr.storeReportPage),
                    ),
                  ),
                ],
              ),
            ),
          );
        },
      ),
    );
  }
}

typedef ShopPromo = ({String code, int percent});

/// What one item costs with a shop code applied. Rounded exactly as the backend does when it makes the deal.
double promoUnitPrice(double unitPrice, int percent) => math.max(100.0, (unitPrice * (100 - percent)).round() / 100);

/// The code a buyer typed on this shop page. It is checked again by the backend at checkout.
final shopPromoProvider = StateProvider.autoDispose.family<ShopPromo?, String>((ref, handle) => null);

class _PromoEntry extends HookConsumerWidget {
  const _PromoEntry({required this.handle, required this.listingId});
  final String handle, listingId;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final promo = ref.watch(shopPromoProvider(handle));
    final open = useState(false);
    final busy = useState(false);
    final code = useTextEditingController();
    useListenable(code);
    if (promo != null) {
      return KitBanner(
        tone: KitTone.good,
        icon: PhosphorIconsFill.ticket,
        text: tr.shopPromoApplied(promo.code, '${promo.percent}'),
        action: tr.shopPromoRemove,
        onAction: () => ref.read(shopPromoProvider(handle).notifier).state = null,
      );
    }
    if (!open.value) {
      return Align(
        alignment: Alignment.centerLeft,
        child: TextButton.icon(
          onPressed: () => open.value = true,
          icon: const PhosphorIcon(PhosphorIconsBold.ticket, size: 16),
          label: Text(tr.shopPromoHave),
        ),
      );
    }
    Future<void> apply() async {
      final typed = code.text.trim().toUpperCase();
      busy.value = true;
      final r = await ref.read(storefrontRepositoryProvider).action('promoCheck', {'listingId': listingId, 'code': typed});
      if (!context.mounted) return;
      busy.value = false;
      r.fold((m) {
        if (m['valid'] == true) {
          ref.read(shopPromoProvider(handle).notifier).state = (code: typed, percent: (m['percent'] as num).toInt());
        } else {
          ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr.shopPromoInvalid)));
        }
      }, (e) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(e)))));
    }

    return Row(children: [
      Expanded(
        child: TextField(
          controller: code,
          textCapitalization: TextCapitalization.characters,
          inputFormatters: [FilteringTextInputFormatter.allow(RegExp(r'[A-Za-z0-9]')), LengthLimitingTextInputFormatter(12)],
          decoration: InputDecoration(labelText: tr.shopPromoEnter, isDense: true),
        ),
      ),
      const Gap(8),
      FilledButton(
        style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
        onPressed: code.text.trim().length >= 4 && !busy.value ? () => accountGuard(context, ref, apply) : null,
        child: Text(tr.shopPromoApply),
      ),
    ]);
  }
}

class _ListingCard extends HookConsumerWidget {
  const _ListingCard({super.key, required this.l, required this.onRefresh, required this.ownerId, this.promo, this.onPromoRejected, this.bundle, this.courierReady = false, this.buyNow = false, this.noShowWait, this.srcTag});
  /// The shop's no-show terms for a booking: minutes after the start before a missed booking can be claimed, or null
  /// when the shop has turned the claim off (Biz-Bookings).
  final int? noShowWait;
  /// Opened from a Find result's "Buy safely": this card starts its checkout once, as if its button were tapped.
  final bool buyNow;
  /// The shop has a pickup address, so courier prices can be shown before the buyer pays.
  final bool courierReady;
  final String ownerId;
  final BundleView? bundle;
  final ShopPromo? promo;
  final VoidCallback? onPromoRejected;
  /// Growth hub: the tagged link the buyer came from, sent with the order (server ignores anything not a short slug).
  final String? srcTag;
  final StoreListing l;
  final VoidCallback onRefresh;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final lowData = ref.watch(lowDataModeProvider).value ?? false;
    final showPhotos = useState(false);
    final buying = useState(false);
    final pending = useRef<Map<String, dynamic>?>(null);
    final expiryVersion = useState(0);
    final dropEnd = DateTime.tryParse(l.priceDropEndsAt ?? '');
    useEffect(() {
      if (dropEnd == null || !dropEnd.isAfter(DateTime.now())) return null;
      final timer = Timer(
        dropEnd.difference(DateTime.now()),
        () => expiryVersion.value++,
      );
      return timer.cancel;
    }, [l.priceDropEndsAt]);
    final unitPrice = l.priceAt(DateTime.now());
    final reduced = unitPrice < l.price;
    // A shop code never stacks on a price drop. This is what the buyer pays for one item.
    final payPrice = promo != null && !reduced ? promoUnitPrice(unitPrice, promo!.percent) : unitPrice;
    final bookingTime = DateTime.tryParse(l.bookingStartsAt ?? '');
    final bookingLabel = bookingTime == null
        ? null
        : DateFormat(
            'd MMM yyyy, h:mm a',
          ).format(bookingTime.toUtc().add(const Duration(hours: 1)));
    final appointmentClosed =
        bookingTime != null &&
        (l.stock != 1 || !bookingTime.isAfter(DateTime.now()));
    final preorderDate = DateTime.tryParse(l.preOrderDeliveryDate ?? '');
    final lagos = DateTime.now().toUtc().add(const Duration(hours: 1));
    final batchClosed =
        preorderDate != null &&
        !preorderDate.isAfter(DateTime(lagos.year, lagos.month, lagos.day));
    final dateLabel = preorderDate == null
        ? null
        : DateFormat('d MMM yyyy').format(preorderDate);
    Future<void> buy() async {
      if (buying.value) return;
      buying.value = true;
      try {
        final owner = ref.read(userProfileProvider).value?.id;
        if (owner == null) return;
        const recovery = CheckoutRecovery();
        final nonce = await recovery.getOrCreate(owner, 'listing', l.id);
        final resumed = await ref.read(storefrontRepositoryProvider).action('resumeListingCheckout', {'listingId': l.id, 'requestId': nonce});
        final prior = resumed.getOrThrow();
        if (!context.mounted) return;
        if (prior['id'] is String) {
          await recovery.clear(owner, 'listing', l.id);
          if (context.mounted) AgreementDetailsRoute(id: prior['id'] as String).go(context);
          return;
        }
        if (pending.value == null) {
        final quantity =
            bookingLabel != null ||
                dateLabel != null ||
                (l.category == 'physical_goods' && (l.stock ?? 0) > 1)
            ? await showDialog<int>(
                context: context,
                builder: (_) => _QuantityDialog(
                  listing: l,
                  deliveryDate: dateLabel,
                  appointment: bookingLabel,
                  noShowWait: noShowWait,
                  unitPrice: payPrice,
                  deliveryNext: (courierReady && l.weightKg != null && l.category == 'physical_goods' && bookingLabel == null && l.deliveryMethods.contains('COURIER')) ||
                      (bookingLabel == null && dateLabel == null && shopRider(l) != null),
                ),
              )
            : 1;
        if (quantity == null || !context.mounted) return;
        if (!await ensureWithinLimit(context, ref, payPrice * quantity) ||
            !context.mounted) {
          return;
        }
        // Goods a courier can carry: the buyer sees the delivery price and the whole payment before any deal is made.
        BuyDeliveryChoice? delivery;
        final canQuote = courierReady && l.weightKg != null && l.category == 'physical_goods' && bookingLabel == null && l.deliveryMethods.contains('COURIER');
        // The shop's own rider at the fee it set: the buyer chooses it, a courier, or to arrange it with the shop.
        final rider = bookingLabel == null && dateLabel == null ? shopRider(l) : null;
        var useRider = false;
        _HowDelivered? lastHow;
        if (rider != null) {
          final how = await showModalBottomSheet<_HowDelivered>(context: context, builder: (_) => _HowDeliveredSheet(rider: rider, courier: canQuote));
          if (how == null || !context.mounted) return;
          useRider = how == _HowDelivered.rider;
          lastHow = how;
        }
        if (canQuote && !useRider && (rider == null || lastHow == _HowDelivered.courier)) {
          final me = ref.read(userProfileProvider).value;
          delivery = await CustomBottomSheet.show<BuyDeliveryChoice>(
            context: context,
            child: BuyDeliverySheet(listing: l, quantity: quantity, itemTotal: payPrice * quantity, buyerName: me == null ? null : '${me.firstName} ${me.lastName}'.trim(), buyerPhone: me?.phoneNumber),
          );
          if (delivery == null || !context.mounted) return;
        }
        final courierQuote = delivery?.quote;
        pending.value = {
            'requestId': nonce,
            'listingId': l.id,
            'quantity': quantity,
            // The courier price the buyer chose goes on in the same step. If it has expired, no deal is made.
            if (courierQuote?.quoteToken != null) 'quoteToken': courierQuote!.quoteToken,
            if (useRider) ...{'ownRider': true, 'expectedOwnDeliveryFee': rider!.fee},
            // A service's call-out fee goes on with the job; the server refuses if it changed since this page loaded.
            if (l.category == 'service_work') 'expectedCallOutFee': l.callOutFee ?? 0,
            'expectedUnitPrice': unitPrice,
            if (srcTag != null) 'src': srcTag,
            if (promo != null && !reduced) 'promoCode': promo!.code,
            if (l.bookingStartsAt != null)
              'expectedBookingStartsAt': l.bookingStartsAt,
            if (bookingLabel != null && noShowWait != null) ...{
              'acceptBookingNoShowTerms': true,
              'acceptBookingLateCancelTerms': true,
            },
            if (l.preOrderDeliveryDate != null)
              'expectedPreOrderDate': l.preOrderDeliveryDate,
          };
        }
        final result = await ref.read(storefrontRepositoryProvider).action('buyListing', pending.value!);
        if (!context.mounted) return;
        await result.fold(
          (agreement) async {
              await recovery.clear(owner, 'listing', l.id);
              // "Continue to Payment" opens the payment step on the deal; closing it leaves the buyer on the deal page.
              if (context.mounted) AgreementDetailsRoute(id: agreement['id'] as String, action: 'pay').go(context);
          },
          (error) async {
            ScaffoldMessenger.of(
              context,
            ).showSnackBar(SnackBar(content: Text(failureText(error))));
            if (['LISTING_CHANGED', 'QUOTE_EXPIRED', 'PROMO_INVALID', 'OUT_OF_STOCK', 'COURIER_NOT_OFFERED'].contains(failureCode(error))) { pending.value = null; await recovery.clear(owner, 'listing', l.id); }
            if (failureCode(error) == 'LISTING_CHANGED') onRefresh();
            if (failureCode(error) == 'PROMO_INVALID') onPromoRejected?.call();
          },
        );
      } catch (e) {
        if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(e))));
      } finally {
        if (context.mounted) buying.value = false;
      }
    }
    // A visitor who is not signed in creates an account or logs in, then comes back to this item.
    void startBuy() {
      final here = GoRouter.of(context).routerDelegate.currentConfiguration.uri;
      accountGuard(context, ref, buy, redirectTo: here.replace(queryParameters: {...here.queryParameters, 'listing': l.id}).toString());
    }
    // Opened from a Find result: start this item's checkout once, when it can be bought as it stands.
    useEffect(() {
      if (!buyNow || l.quoteOnly || l.stock == 0 || batchClosed || appointmentClosed) return null;
      WidgetsBinding.instance.addPostFrameCallback((_) {
        if (context.mounted) startBuy();
      });
      return null;
    }, const []);

    return Card(
      margin: const EdgeInsets.only(bottom: 12),
      shape: RoundedRectangleBorder(
        borderRadius: BorderRadius.circular(16),
        side: BorderSide(color: context.color.outline),
      ),
      child: Padding(
        padding: const EdgeInsets.all(12),
        child: Column(
          crossAxisAlignment: CrossAxisAlignment.start,
          children: [
            if (l.photoKeys.isNotEmpty && (!lowData || showPhotos.value)) ProofThumbs(keys: l.photoKeys),
            if (l.photoKeys.isNotEmpty && lowData && !showPhotos.value) TextButton(onPressed: () => showPhotos.value = true, child: Text(tr.publicStorefrontLoadProductPhotos)),
            const Gap(8),
            if (listingTag(l, DateTime.now()) case final tag?) ...[KitPill(tag.text, tone: tag.tone), const Gap(4)],
            Text(l.title, style: context.typo.titleMedium),
            if (bundle != null) ...[
              Text(tr.bundleIncludes(bundle!.includes), style: context.typo.bodySmall.copyWith(color: AppColors.grey800)),
              if (bundle!.worth > l.price) Text(tr.bundleSave(naira(bundle!.worth - l.price)), style: context.typo.bodySmall.copyWith(color: AppColors.green700, fontWeight: FontWeight.w600)),
            ],
            Text(deliveryLine(l), style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
            if (l.description != null)
              Text(l.description!, style: context.typo.bodySmall),
            Wrap(spacing: 16, children: [
              TextButton.icon(
                style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 0, vertical: 4), visualDensity: VisualDensity.compact),
                onPressed: () => CustomBottomSheet.show(context: context, child: ListingQuestionsSheet(listingId: l.id, title: l.title, ownerId: ownerId)),
                icon: PhosphorIcon(PhosphorIconsBold.chatsCircle, size: 16),
                label: Text(tr.qaLink),
              ),
              if (l.videoKey != null && (!lowData || showPhotos.value))
                TextButton.icon(
                  style: TextButton.styleFrom(padding: const EdgeInsets.symmetric(horizontal: 0, vertical: 4), visualDensity: VisualDensity.compact),
                  // A signed link to the seller's video; the browser or phone player opens it.
                  onPressed: () async {
                    final url = (await ref.read(storageUseCaseProvider.notifier).getUrl(l.videoKey!)).getOrNull();
                    if (url != null) await launchUrl(url, mode: LaunchMode.externalApplication);
                  },
                  icon: PhosphorIcon(PhosphorIconsBold.playCircle, size: 16),
                  label: Text(tr.videoWatch),
                ),
            ]),
            if (bookingLabel != null) ...[
              const Gap(6),
              Text(
                tr.businessAppointmentAt(bookingLabel),
                style: context.typo.bodySmall,
              ),
            ],
            if (dateLabel != null) ...[
              const Gap(6),
              Text(
                tr.businessDeliverBy(dateLabel),
                style: context.typo.bodySmall,
              ),
            ],
            if (reduced && dropEnd != null) ...[
              const Gap(6),
              Text(
                tr.businessOfferEnds(
                  DateFormat(
                    'd MMM, h:mm a',
                  ).format(dropEnd.toUtc().add(const Duration(hours: 1))),
                ),
              ),
              Text(
                naira(l.price),
                style: const TextStyle(decoration: TextDecoration.lineThrough),
              ),
            ],
            const Gap(8),
            if (l.active &&
                l.category == 'physical_goods' &&
                l.stock == 0 &&
                dateLabel == null)
              Align(
                alignment: Alignment.centerLeft,
                child: _RestockButton(key: ValueKey(l.id), listingId: l.id),
              ),
            if (promo != null && !reduced && l.stock != 0) ...[
              KitPill(tr.shopPromoPill('${promo!.percent}'), tone: KitTone.good, icon: PhosphorIconsFill.ticket),
              const Gap(6),
              Text(naira(unitPrice), style: const TextStyle(decoration: TextDecoration.lineThrough)),
            ],
            Builder(
              builder: (context) {
                // "Buy safely with Cleer" is too long to sit beside a big price, so that button takes its own full line.
                final safe = !l.quoteOnly && !appointmentClosed && bookingLabel == null && !batchClosed && l.stock != 0 && dateLabel == null;
                final price = Text(l.quoteOnly ? tr.buy2FromEstimate(naira(payPrice)) : naira(payPrice), style: context.typo.titleLarge);
                final button = FilledButton(
                  style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
                  // Priced after a look: nothing is bought at an estimate. The buyer asks the provider on the listing.
                  onPressed: pending.value != null ? (buying.value ? null : startBuy) : l.quoteOnly
                      ? () => CustomBottomSheet.show(context: context, child: ListingQuestionsSheet(listingId: l.id, title: l.title, ownerId: ownerId))
                      : l.stock == 0 ||
                          batchClosed ||
                          appointmentClosed ||
                          buying.value
                      ? null
                      : startBuy,
                  child: pending.value != null ? Text(tr.publicStorefrontResumeCheckout) : l.quoteOnly
                      ? Text(tr.buy2AskForQuote)
                      : appointmentClosed
                      ? Text(tr.businessBookingClosed)
                      : bookingLabel != null
                      ? Text(tr.businessBookThisTime)
                      : batchClosed
                      ? Text(tr.businessPreOrderClosed)
                      : l.stock == 0
                      ? Text(tr.soldOut)
                      : dateLabel != null
                      ? Text(tr.businessPreOrder)
                      : WithCleerLabel(tr.buySafely),
                );
                return safe
                    ? Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [price, const Gap(8), button])
                    : Row(children: [Expanded(child: price), const Gap(8), button]);
              },
            ),
          ],
        ),
      ),
    );
  }
}

enum _HowDelivered { rider, courier, arrange }

/// Before buying an item the shop sends with its own rider: that rider at the fee the shop set, a courier (where the
/// shop can be priced for one), or arranging it with the shop after paying.
class _HowDeliveredSheet extends StatelessWidget {
  const _HowDeliveredSheet({required this.rider, required this.courier});
  final ({double fee, int days}) rider;
  final bool courier;

  @override
  Widget build(BuildContext context) {
    Widget option(_HowDelivered how, IconData icon, String title, String sub) => KitCard(
          key: ValueKey('how-${how.name}'),
          onTap: () => Navigator.of(context).pop(how),
          child: Row(children: [
            KitIconBox(icon),
            const Gap(12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: context.typo.bodyMedium.copyWith(fontWeight: FontWeight.w600, color: AppColors.grey1000)),
                Text(sub, style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
              ]),
            ),
          ]),
        );
    return SafeArea(
      child: Padding(
        padding: const EdgeInsets.fromLTRB(16, 16, 16, 12),
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Text(tr.shopHowDelivered, style: context.typo.titleMedium.copyWith(color: AppColors.grey1000)),
          const Gap(12),
          option(_HowDelivered.rider, PhosphorIconsDuotone.moped, tr.shopUseRider(shopRiderWhen(rider.days)), tr.shopUseRiderSub(naira(rider.fee))),
          if (courier) ...[const Gap(8), option(_HowDelivered.courier, PhosphorIconsDuotone.truck, tr.shopUseCourier, tr.shopUseCourierSub)],
          const Gap(8),
          option(_HowDelivered.arrange, PhosphorIconsDuotone.chatsCircle, tr.shopArrange, tr.shopArrangeSub),
        ]),
      ),
    );
  }
}

class _RestockButton extends HookConsumerWidget {
  const _RestockButton({super.key, required this.listingId});
  final String listingId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final guest = ref.watch(guestModeProvider);
    // A signed-out visitor has no alert to look up: they are asked to sign in when they tap.
    final signedIn = ref.watch(authUseCaseProvider).value?.isAuthenticated ?? false;
    final repository = ref.watch(storefrontRepositoryProvider);
    final revision = useState(0);
    final busy = useState(false);
    final watching = useState<bool?>(null);
    final status = useMemoized(() async {
      if (guest || !signedIn) return false;
      final response = await repository.action('restockWatchStatus', {
        'listingId': listingId,
      });
      return response.getOrThrow()['watching'] == true;
    }, [guest, signedIn, repository, listingId, revision.value]);
    final snapshot = useFuture(status, preserveState: false);
    final enabled = watching.value ?? snapshot.data ?? false;
    return TextButton.icon(
      icon: Icon(
        enabled
            ? Icons.notifications_off_outlined
            : Icons.notifications_none_outlined,
      ),
      label: Text(
        snapshot.hasError && watching.value == null
            ? tr.tryAgain
            : enabled
            ? tr.businessStopRestockWatch
            : tr.businessStartRestockWatch,
      ),
      onPressed:
          busy.value ||
              (snapshot.connectionState != ConnectionState.done && !guest && signedIn)
          ? null
          : () {
              if (snapshot.hasError && watching.value == null) {
                revision.value++;
                return;
              }
              accountGuard(context, ref, () async {
                busy.value = true;
                try {
                  final result = await repository.action(
                    enabled ? 'stopRestockWatch' : 'startRestockWatch',
                    {'listingId': listingId},
                  );
                  final watchingNow = result.getOrThrow()['watching'] == true;
                  if (context.mounted) {
                    watching.value = watchingNow;
                    ScaffoldMessenger.of(context).showSnackBar(
                      SnackBar(
                        content: Text(
                          watchingNow
                              ? tr.businessRestockWatchSaved
                              : tr.businessRestockWatchStopped,
                        ),
                      ),
                    );
                  }
                } catch (error) {
                  if (context.mounted) {
                    ScaffoldMessenger.of(
                      context,
                    ).showSnackBar(SnackBar(content: Text(failureText(error))));
                  }
                } finally {
                  if (context.mounted) busy.value = false;
                }
              });
            },
    );
  }
}

class _QuantityDialog extends HookWidget {
  const _QuantityDialog({
    required this.listing,
    this.deliveryDate,
    this.appointment,
    this.noShowWait,
    required this.unitPrice,
    this.deliveryNext = false,
  });

  /// Minutes after the start before a missed booking can be claimed; null when the shop doesn't charge no-shows.
  final int? noShowWait;

  /// A delivery step follows this one, so the button says Continue, not Continue to Payment.
  final bool deliveryNext;
  final StoreListing listing;
  final String? deliveryDate, appointment;
  final double unitPrice;

  @override
  Widget build(BuildContext context) {
    final quantity = useState(1);
    final max = (listing.stock ?? 1).clamp(1, 100);
    return AlertDialog(
      scrollable: true,
      title: Text(
        appointment != null
            ? tr.businessBooking
            : deliveryDate == null
            ? tr.businessChooseQuantity
            : tr.businessPreOrder,
      ),
      content: Column(
        mainAxisSize: MainAxisSize.min,
        children: [
          Text(listing.title),
          if (appointment != null) ...[
            const Gap(6),
            Text(tr.businessAppointmentAt(appointment!)),
            const SizedBox(height: 8),
            if (noShowWait != null) ...[
              Text(tr.businessBookingNoShowTermsWait(CleerRules.bookingNoShowPercent, noShowWait!)),
              const Gap(6),
              Text(tr.businessBookingLateCancelTerms),
              const Gap(6),
            ] else ...[
              Text(tr.businessBookingNoShowFree),
              const Gap(6),
            ],
            Text(tr.businessBookingBuyerHelp, textAlign: TextAlign.center),
          ],
          if (deliveryDate != null) ...[
            const Gap(6),
            Text(tr.businessDeliverBy(deliveryDate!)),
            const Gap(6),
            Text(tr.businessPreOrderBuyerHelp, textAlign: TextAlign.center),
          ],
          if (appointment == null)
            Row(
              mainAxisAlignment: MainAxisAlignment.center,
              children: [
                IconButton(
                  tooltip: tr.businessRemoveOne,
                  onPressed: quantity.value <= 1
                      ? null
                      : () => quantity.value--,
                  icon: const Icon(Icons.remove),
                ),
                Text('${quantity.value}'),
                IconButton(
                  tooltip: tr.businessAddOne,
                  onPressed: quantity.value >= max
                      ? null
                      : () => quantity.value++,
                  icon: const Icon(Icons.add),
                ),
              ],
            ),
          const Gap(8),
          SizedBox(width: 320, child: PaymentBreakdownCard(breakdown: PaymentBreakdown.of(item: (unitPrice * quantity.value).toDouble()))),
        ],
      ),
      actions: [
        TextButton(
          onPressed: () => Navigator.pop(context),
          child: Text(tr.cancel),
        ),
        FilledButton(
          style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
          onPressed: () => Navigator.pop(context, quantity.value),
          child: Text(deliveryNext ? tr.continueText : tr.continueToPayment),
        ),
      ],
    );
  }
}


/// Trust-Public "Report this page": anyone can report a seller page, signed in or not. Staff look before anything changes.
class ReportShopSheet extends HookConsumerWidget {
  const ReportShopSheet({super.key, required this.handle, this.slug, this.initialReason});
  final String handle;

  /// A payment link's checkout (`/p/<handle>/<slug>`) rather than a shop page.
  final String? slug;

  /// The reason already chosen, e.g. PAY_OUTSIDE from "Asked to pay outside Cleer?" at checkout.
  final String? initialReason;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final reason = useState<String?>(initialReason);
    final note = useTextEditingController();
    final busy = useState(false);
    final reasons = [
      ('NOT_REAL', tr.storeReportNotReal, PhosphorIconsBold.question),
      ('NOT_DELIVERED', tr.storeReportNotDelivered, PhosphorIconsBold.package),
      ('PAY_OUTSIDE', tr.storeReportPayOutside, PhosphorIconsBold.warning),
      ('OTHER', tr.storeReportOther, PhosphorIconsBold.chatText),
    ];
    Future<void> send() async {
      busy.value = true;
      try {
        await runPublic(ref.read(growthRepositoryProvider), 'shopReport', {'handle': handle.toLowerCase(), 'slug': ?slug, 'reason': reason.value, 'note': note.text.trim()});
        if (!context.mounted) return;
        Navigator.of(context).pop();
        ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr.storeReportSent)));
      } catch (e) {
        if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(e))));
      } finally {
        if (context.mounted) busy.value = false;
      }
    }

    return Padding(
      padding: EdgeInsets.fromLTRB(20, 8, 20, 20 + MediaQuery.of(context).viewInsets.bottom),
      child: Column(
        mainAxisSize: MainAxisSize.min,
        crossAxisAlignment: CrossAxisAlignment.stretch,
        children: [
          Text(tr.storeReportTitle, style: context.typo.titleMedium.copyWith(fontWeight: FontWeight.w700, color: AppColors.grey1000)),
          const Gap(4),
          Text(tr.storeReportSub, style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
          const Gap(12),
          for (final (code, label, icon) in reasons) ...[
            KitOptionTile(
              key: Key('report-$code'),
              icon: icon,
              title: label,
              selected: reason.value == code,
              onTap: () => reason.value = code,
            ),
            const Gap(6),
          ],
          const Gap(8),
          TextField(controller: note, maxLength: 280, maxLines: 2, decoration: InputDecoration(hintText: tr.storeReportNoteHint)),
          const Gap(8),
          FilledButton(key: const Key('report-send'), onPressed: reason.value == null || busy.value ? null : send, child: Text(tr.storeReportSend)),
        ],
      ),
    );
  }
}
