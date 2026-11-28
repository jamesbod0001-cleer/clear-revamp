import 'dart:async';
import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/delivery/widgets/delivery_sheets.dart';
import 'package:cleer/ui/kyc/widgets/limit_gate.dart' show ensureWithinLimit;
import 'package:cleer/ui/statements/statement_screens.dart' show naira;
import 'package:cleer/ui/preview/guest_gate.dart';
import 'package:cleer_api/cleer_api.dart';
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
import 'package:cleer/ui/storefront/widgets/storefront_shared.dart';
import 'package:cleer/ui/storefront/widgets/listing_questions.dart';
import 'package:cleer/ui/storefront/widgets/storefront_bundles.dart';
import 'package:cleer/domain/use_cases/storage/storage_use_case.dart';
import 'package:cleer_ui/widgets/bottom_sheets/custom_bottom_sheet.dart';
import 'package:url_launcher/url_launcher.dart';

/// Route: PublicStorefrontRoute (/s/:handle) — public, like /a/:shortCode. "Buy safely" creates an escrow agreement.
class PublicStorefrontScreen extends HookConsumerWidget {
  const PublicStorefrontScreen({super.key, required this.handle, this.fromBadge = false, this.listingId});
  final String handle;
  final bool fromBadge;

  /// From "Buy with escrow" in Find a product: that listing is shown first.
  final String? listingId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(publicStorefrontProvider(handle));
    final tab = useState(0);
    final query = useState('');
    final shelf = useState<String?>(null);
    useEffect(() {
      if (fromBadge && async.value?.isLive == true) {
        final repository = ref.read(growthRepositoryProvider);
        unawaited(Future<void>(() async {
          try {
            await runPublic(repository, 'badgeVisit', {'handle': handle});
          } catch (_) {
            // Analytics must not interrupt a shop visit.
          }
        }));
      }
      return null;
    }, [fromBadge, handle, async.value?.isLive]);
    return Scaffold(
      backgroundColor: AppColors.surfaceMuted,
      appBar: AppBar(
        backgroundColor: AppColors.surfaceMuted,
        title: Text(async.value?.name ?? tr.storefront),
      ),
      body: async.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text(failureText(e))),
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
                        decoration: BoxDecoration(color: const Color(0xFFFBEEF2), borderRadius: BorderRadius.circular(16), border: Border.all(color: const Color(0xFF9F1B1D), width: 2)),
                        child: Row(children: [
                          const PhosphorIcon(PhosphorIconsFill.warningOctagon, size: 28, color: Color(0xFF9F1B1D)),
                          const Gap(12),
                          Expanded(
                            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                              const Text('Not a Cleer seller', style: TextStyle(fontSize: 17, fontWeight: FontWeight.w600, color: Color(0xFF9F1B1D))),
                              const Gap(2),
                              Text('No shop on Cleer has this link (@$handle). Don’t pay anyone who sent it to you.', style: const TextStyle(fontSize: 13, height: 1.4, color: Color(0xFF424742))),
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
                  ]),
                ),
              ),
            );
          }
          final profile = ref.watch(sellerProfileProvider(handle)).value ?? const SellerProfile();
          final q = query.value.trim().toLowerCase();
          final ordered = [
            ...s.listings.where((l) => l.id == listingId),
            ...s.listings.where((l) => l.id != listingId),
          ].where((l) => inShelf(l, shelf.value) && (q.isEmpty || l.title.toLowerCase().contains(q))).toList();
          final seller = (s.verifiedSellerName ?? '').isNotEmpty ? s.verifiedSellerName!.split(' ').first : s.name;
          return Center(
            child: ConstrainedBox(
              constraints: const BoxConstraints(maxWidth: 680),
              child: ListView(
                padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
                children: [
                  StoreHeader(store: s, profile: profile),
                  const Gap(10),
                  KitBanner(tone: KitTone.good, icon: PhosphorIconsFill.shieldCheck, text: tr.storeEscrowBar(seller)),
                  const Gap(10),
                  StoreStatsStrip(store: s, profile: profile),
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
                        key: ValueKey(l.id),
                        l: BundleView.of(l, s.listings) == null ? l : withBundleStock(l, BundleView.of(l, s.listings)!),
                        bundle: BundleView.of(l, s.listings),
                        ownerId: s.ownerId,
                        promo: ref.watch(shopPromoProvider(handle)),
                        onPromoRejected: () => ref.read(shopPromoProvider(handle).notifier).state = null,
                        onRefresh: () =>
                            ref.invalidate(publicStorefrontProvider(handle)),
                      ),
                    if (s.listings.isEmpty) Text(tr.noListingsYet)
                    else if (ordered.isEmpty) Padding(padding: const EdgeInsets.all(20), child: Text(tr.storeNoProductsMatch(query.value.trim()), textAlign: TextAlign.center, style: context.typo.bodySmall.copyWith(color: AppColors.grey600))),
                  ] else if (tab.value == 1)
                    StoreReviewsTab(profile: profile)
                  else
                    StoreAboutTab(store: s, profile: profile),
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
        onPressed: code.text.trim().length >= 4 && !busy.value ? () => guestGuard(context, ref, apply) : null,
        child: Text(tr.shopPromoApply),
      ),
    ]);
  }
}

class _ListingCard extends HookConsumerWidget {
  const _ListingCard({super.key, required this.l, required this.onRefresh, required this.ownerId, this.promo, this.onPromoRejected, this.bundle});
  final String ownerId;
  final BundleView? bundle;
  final ShopPromo? promo;
  final VoidCallback? onPromoRejected;
  final StoreListing l;
  final VoidCallback onRefresh;
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final buying = useState(false);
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
                  unitPrice: unitPrice,
                ),
              )
            : 1;
        if (quantity == null || !context.mounted) return;
        if (!await ensureWithinLimit(context, ref, unitPrice * quantity) ||
            !context.mounted) {
          return;
        }
        final result = await ref.read(storefrontRepositoryProvider).action(
          'buyListing',
          {
            'listingId': l.id,
            'quantity': quantity,
            'expectedUnitPrice': unitPrice,
            if (promo != null && !reduced) 'promoCode': promo!.code,
            if (l.bookingStartsAt != null)
              'expectedBookingStartsAt': l.bookingStartsAt,
            if (bookingLabel != null) ...{
              'acceptBookingNoShowTerms': true,
              'acceptBookingLateCancelTerms': true,
            },
            if (l.preOrderDeliveryDate != null)
              'expectedPreOrderDate': l.preOrderDeliveryDate,
          },
        );
        if (!context.mounted) return;
        result.fold(
          (agreement) =>
              AgreementDetailsRoute(id: agreement['id'] as String).go(context),
          (error) {
            ScaffoldMessenger.of(
              context,
            ).showSnackBar(SnackBar(content: Text(failureText(error))));
            if (failureCode(error) == 'LISTING_CHANGED') onRefresh();
            if (failureCode(error) == 'PROMO_INVALID') onPromoRejected?.call();
          },
        );
      } finally {
        if (context.mounted) buying.value = false;
      }
    }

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
            if (l.photoKeys.isNotEmpty) ProofThumbs(keys: l.photoKeys),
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
              if (l.videoKey != null)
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
            ],
            Row(
              children: [
                Expanded(
                  child: Text(naira(unitPrice), style: context.typo.titleLarge),
                ),
                const Gap(8),
                FilledButton(
                  style: FilledButton.styleFrom(minimumSize: const Size(0, 48)),
                  onPressed:
                      l.stock == 0 ||
                          batchClosed ||
                          appointmentClosed ||
                          buying.value
                      ? null
                      : () => guestGuard(context, ref, buy),
                  child: Text(
                    appointmentClosed
                        ? tr.businessBookingClosed
                        : bookingLabel != null
                        ? tr.businessBookThisTime
                        : batchClosed
                        ? tr.businessPreOrderClosed
                        : l.stock == 0
                        ? tr.soldOut
                        : dateLabel != null
                        ? tr.businessPreOrder
                        : tr.buySafely,
                  ),
                ),
              ],
            ),
          ],
        ),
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
    final repository = ref.watch(storefrontRepositoryProvider);
    final revision = useState(0);
    final busy = useState(false);
    final watching = useState<bool?>(null);
    final status = useMemoized(() async {
      if (guest) return false;
      final response = await repository.action('restockWatchStatus', {
        'listingId': listingId,
      });
      return response.getOrThrow()['watching'] == true;
    }, [guest, repository, listingId, revision.value]);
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
              (snapshot.connectionState != ConnectionState.done && !guest)
          ? null
          : () {
              if (snapshot.hasError && watching.value == null) {
                revision.value++;
                return;
              }
              guestGuard(context, ref, () async {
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
    required this.unitPrice,
  });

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
            Text(tr.businessBookingNoShowTerms),
            const Gap(6),
            Text(tr.businessBookingLateCancelTerms),
            const Gap(6),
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
          Text(tr.businessItemsTotal(naira(unitPrice * quantity.value))),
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
          child: Text(tr.continueToPayment),
        ),
      ],
    );
  }
}
