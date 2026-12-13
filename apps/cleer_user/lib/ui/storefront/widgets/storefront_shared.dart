import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/core/format/naira.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer_api/cleer_api.dart';
import 'package:cleer_core/models/v5/v5_models.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';

/// Public facts about a shop's seller: verification, trust, completed deals and reviews.
class SellerProfile {
  const SellerProfile({this.verified = false, this.business = false, this.trust, this.completed = 0, this.level, this.levelKnown = false, this.memberSince, this.lostDisputes, this.reviewCount = 0, this.average, this.distribution = const [0, 0, 0, 0, 0], this.reviews = const [], this.disputedPercent, this.avgDeliveryDays, this.bankInName = false});
  /// Seller card figures, from finished Cleer deals only. Null until there is enough history.
  final double? disputedPercent, avgDeliveryDays;
  final bool verified, business;
  /// Trust-Public: the account payouts go to is in the seller's verified name (only yes or no is shared).
  final bool bankInName;
  final int? trust, lostDisputes;
  final int completed, reviewCount;
  /// The level the seller's account really holds (BRONZE, SILVER, GOLD, PLATINUM, or null for none yet), as the
  /// server worked it out with every condition applied. [levelKnown] is false only when the server did not say.
  final String? level;
  final bool levelKnown;
  final DateTime? memberSince;
  final double? average;
  /// Counts for 5, 4, 3, 2 and 1 stars.
  final List<int> distribution;
  final List<SellerReview> reviews;

  factory SellerProfile.fromJson(Map<String, dynamic>? j) {
    if (j == null) return const SellerProfile();
    final p = Map<String, dynamic>.from(j['profile'] as Map? ?? const {});
    final r = Map<String, dynamic>.from(j['reviews'] as Map? ?? const {});
    final dist = ((r['distribution'] as List?) ?? const []).map((e) => (e as num).toInt()).toList();
    return SellerProfile(
      verified: p['verified'] == true,
      bankInName: j['bankInName'] == true,
      business: p['level'] == 'BUSINESS',
      trust: (p['trust'] as num?)?.toInt(),
      completed: (p['completed'] as num?)?.toInt() ?? 0,
      level: p['sellerLevel'] as String?,
      levelKnown: p.containsKey('sellerLevel'),
      memberSince: DateTime.tryParse('${j['memberSince'] ?? ''}'),
      lostDisputes: (j['lostDisputes'] as num?)?.toInt(),
      disputedPercent: ((j['card'] as Map?)?['disputedPercent'] as num?)?.toDouble(),
      avgDeliveryDays: ((j['card'] as Map?)?['avgDeliveryDays'] as num?)?.toDouble(),
      reviewCount: (r['count'] as num?)?.toInt() ?? 0,
      average: (r['average'] as num?)?.toDouble(),
      distribution: dist.length == 5 ? dist : const [0, 0, 0, 0, 0],
      reviews: [for (final e in (r['recent'] as List?) ?? const []) SellerReview.fromJson(Map<String, dynamic>.from(e as Map))],
    );
  }
}

class SellerReview {
  const SellerReview({required this.stars, required this.name, this.comment = '', this.tags = const [], this.date});
  final int stars;
  final String name, comment;
  final List<String> tags;
  final DateTime? date;
  factory SellerReview.fromJson(Map<String, dynamic> j) => SellerReview(
        stars: (j['stars'] as num?)?.toInt() ?? 0,
        name: '${j['name'] ?? ''}',
        comment: '${j['comment'] ?? ''}',
        tags: [for (final t in (j['tags'] as List?) ?? const []) '$t'],
        date: DateTime.tryParse('${j['date'] ?? ''}'),
      );
}

/// Seller facts for a shop handle. A failure only hides the badges and reviews; the shop still opens.
final sellerProfileProvider = FutureProvider.autoDispose.family<SellerProfile, String>((ref, handle) => _sellerProfile(ref, handle));

/// The same facts plus the seller card figures (share of deals disputed, average delivery time). Those read a year
/// of the seller's deals, so only the seller card asks for them.
final sellerCardProfileProvider = FutureProvider.autoDispose.family<SellerProfile, String>((ref, handle) => _sellerProfile(ref, handle, card: true));

Future<SellerProfile> _sellerProfile(Ref ref, String handle, {bool card = false}) async {
  try {
    final r = await runPublic(ref.watch(growthRepositoryProvider), 'sellerProfile', {'handle': handle.toLowerCase(), if (card) 'card': true});
    return SellerProfile.fromJson(r is Map ? Map<String, dynamic>.from(r) : null);
  } catch (_) {
    return const SellerProfile();
  }
}

String storeInitials(String name) {
  final w = name.trim().split(RegExp(r'\s+')).where((x) => x.isNotEmpty).toList();
  if (w.isEmpty) return '·';
  return (w.length == 1 ? w.first.substring(0, w.first.length.clamp(1, 2)) : w[0][0] + w[1][0]).toUpperCase();
}

/// The shop's level badge. It shows the level the server says the account holds, so a seller who has the deals but
/// not the other conditions (no lost dispute, verified ID, registered business) is never shown a level they lack.
/// Only when the server did not say (sample shops) is the level read from the number of finished deals.
String levelName(SellerProfile p) {
  if (p.levelKnown) {
    return switch (p.level) {
      'PLATINUM' => tr.storeLevelPlatinum,
      'GOLD' => tr.storeLevelGold,
      'SILVER' => tr.storeLevelSilver,
      'BRONZE' => tr.storeLevelBronze,
      _ => tr.storeNewSeller,
    };
  }
  final completed = p.completed;
  return completed >= 200 ? tr.storeLevelPlatinum : completed >= 50 ? tr.storeLevelGold : completed >= 25 ? tr.storeLevelSilver : completed >= 1 ? tr.storeLevelBronze : tr.storeNewSeller;
}

/// Navy shop header: initials, name, place, link and the trust badges.
class StoreHeader extends StatelessWidget {
  const StoreHeader({super.key, required this.store, required this.profile, this.trailing});
  final Storefront store;
  final SellerProfile profile;
  final Widget? trailing;

  @override
  Widget build(BuildContext context) {
    final badges = <(IconData, String, KitTone)>[
      if (profile.verified) (PhosphorIconsFill.sealCheck, tr.storeIdVerified, KitTone.good),
      if (store.isRegisteredBusiness || profile.business) (PhosphorIconsFill.buildings, tr.storeCacRegistered, KitTone.info),
      if (profile.bankInName) (PhosphorIconsFill.bank, tr.storeBankInName(storeFirstName(store)), KitTone.good),
      if (profile.trust != null) (PhosphorIconsFill.shootingStar, tr.trust('${profile.trust}'), profile.trust! < 60 ? KitTone.bad : KitTone.info),
      (profile.completed == 0 ? PhosphorIconsFill.sparkle : PhosphorIconsFill.medal, levelName(profile), KitTone.neutral),
    ];
    return Container(
      padding: const EdgeInsets.all(16),
      decoration: HeroCard.decoration(radius: 20),
      child: OnMint(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            width: 52,
            height: 52,
            alignment: Alignment.center,
            decoration: BoxDecoration(color: AppColors.onHeroTile, borderRadius: BorderRadius.circular(16)),
            child: Text(storeInitials(store.name), style: context.typo.titleMedium.copyWith(color: AppColors.onHero, fontWeight: FontWeight.w700)),
          ),
          const Gap(12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(store.name, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.typo.titleLarge.copyWith(color: AppColors.onHero)),
              if ((store.city ?? '').isNotEmpty) Text(store.city!, style: context.typo.bodySmall.copyWith(color: AppColors.onHeroSoft)),
              Text(store.url.replaceFirst('https://', ''), maxLines: 1, overflow: TextOverflow.ellipsis, style: context.typo.bodySmall.copyWith(color: AppColors.onHero, fontWeight: FontWeight.w600)),
            ]),
          ),
          if (trailing != null) trailing!,
        ]),
        const Gap(12),
        Wrap(spacing: 6, runSpacing: 6, children: [for (final b in badges) KitPill(b.$2, tone: b.$3, icon: b.$1)]),
      ])),
    );
  }
}

/// Sales · Rating · Reviews · Disputes lost.
class StoreStatsStrip extends StatelessWidget {
  const StoreStatsStrip({super.key, required this.store, required this.profile});
  final Storefront store;
  final SellerProfile profile;
  @override
  Widget build(BuildContext context) {
    final sold = store.listings.fold<int>(0, (t, l) => t + l.soldCount);
    return KitStats(items: [
      ('${sold > profile.completed ? sold : profile.completed}', tr.storeStatSales),
      (profile.average == null ? '—' : '${profile.average!.toStringAsFixed(1)} / 5', tr.storeStatRating),
      ('${profile.reviewCount}', tr.storeStatReviews),
      (profile.lostDisputes == null ? '—' : '${profile.lostDisputes}', tr.storeStatDisputesLost),
    ]);
  }
}

/// The seller's first name for "Pay Bimbo safely": the verified name when there is one, else the shop name.
String storeFirstName(Storefront s) => (s.verifiedSellerName ?? '').trim().isNotEmpty ? s.verifiedSellerName!.trim().split(' ').first : s.name;

String deliveryLine(StoreListing l) {
  if (l.category != 'physical_goods') {
    // A service: its call-out fee, when it has one, is paid with the job.
    final callOut = l.callOutFee ?? 0;
    return callOut > 0 ? '${tr.service} · ${tr.shopCallOutLine(naira(callOut))}' : tr.service;
  }
  final names = {'COURIER': tr.courier, 'RIDER': tr.rider, 'BUS': tr.bus, 'MEETUP': tr.storePickup};
  final list = [for (final m in l.deliveryMethods) if (names[m] != null) names[m]!];
  final line = list.isEmpty ? tr.courier : list.join(' · ');
  final rider = shopRider(l);
  return rider == null ? line : '$line\n${tr.shopRiderLine(shopRiderWhen(rider.days), naira(rider.fee))}';
}

/// The shop's own rider on this listing, when it set a fee: what it costs and in how many days (0 is today).
({double fee, int days})? shopRider(StoreListing l) => l.category == 'physical_goods' && l.deliveryMethods.contains('RIDER') && l.ownDeliveryFee != null
    ? (fee: l.ownDeliveryFee!, days: l.ownDeliveryDays ?? 0)
    : null;

/// "today", "tomorrow" or "in 3 days".
String shopRiderWhen(int days) => switch (days) {
      0 => tr.shopRiderToday,
      1 => tr.shopRiderTomorrow,
      final d => tr.shopRiderDays(d),
    };

/// The label over a product: sold out, a live price drop, low stock, or the seller's own tag.
({String text, KitTone tone})? listingTag(StoreListing l, DateTime now) {
  if (l.stock == 0 && l.preOrderDeliveryDate == null) return (text: tr.soldOut, tone: KitTone.neutral);
  final price = l.priceAt(now);
  if (price < l.price && l.price > 0) {
    final pct = ((1 - price / l.price) * 100).round();
    final ends = DateTime.tryParse(l.priceDropEndsAt ?? '');
    final left = ends?.difference(now);
    final when = left == null ? '' : left.inHours >= 1 ? tr.storeHoursLeft(left.inHours) : tr.storeMinutesLeft(left.inMinutes.clamp(1, 59));
    return (text: ['−$pct%', if (when.isNotEmpty) when].join(' · '), tone: KitTone.bad);
  }
  if (l.stock != null && l.stock! > 0 && l.stock! <= 3 && l.category == 'physical_goods') return (text: tr.storeOnlyLeft(l.stock!), tone: KitTone.bad);
  if ((l.tag ?? '').isNotEmpty) return (text: l.tag!, tone: KitTone.info);
  return null;
}

/// Shelves for the chip row: the seller's own collections, or Products / Services when none are set.
List<String> storeShelves(List<StoreListing> listings) {
  final own = <String>{for (final l in listings) if ((l.collection ?? '').trim().isNotEmpty) l.collection!.trim()};
  if (own.isNotEmpty) return own.toList()..sort();
  final kinds = {for (final l in listings) l.category == 'physical_goods' ? tr.storeShelfProducts : tr.storeShelfServices};
  return kinds.length > 1 ? (kinds.toList()..sort()) : const [];
}

bool inShelf(StoreListing l, String? shelf) {
  if (shelf == null) return true;
  if ((l.collection ?? '').trim().isNotEmpty) return l.collection!.trim() == shelf;
  return shelf == (l.category == 'physical_goods' ? tr.storeShelfProducts : tr.storeShelfServices);
}

/// Search box and shelf chips above the product list.
class StoreShopFilters extends StatelessWidget {
  const StoreShopFilters({super.key, required this.listings, required this.query, required this.shelf, required this.onQuery, required this.onShelf});
  final List<StoreListing> listings;
  final String query;
  final String? shelf;
  final ValueChanged<String> onQuery;
  final ValueChanged<String?> onShelf;
  @override
  Widget build(BuildContext context) {
    final shelves = storeShelves(listings);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      TextField(
        onChanged: onQuery,
        textInputAction: TextInputAction.search,
        decoration: InputDecoration(
          hintText: tr.storeSearchProducts,
          prefixIcon: PhosphorIcon(PhosphorIconsRegular.magnifyingGlass, size: 20, color: AppColors.grey600),
          isDense: true,
        ),
      ),
      if (shelves.isNotEmpty) ...[
        const Gap(10),
        SingleChildScrollView(
          scrollDirection: Axis.horizontal,
          child: Row(children: [
            KitChip(label: tr.all, badge: null, selected: shelf == null, onTap: () => onShelf(null)),
            for (final s in shelves) ...[const Gap(8), KitChip(label: '$s · ${listings.where((l) => inShelf(l, s)).length}', selected: shelf == s, onTap: () => onShelf(s))],
          ]),
        ),
      ],
    ]);
  }
}

/// Reviews tab: average, star distribution and the latest reviews from completed deals.
class StoreReviewsTab extends StatelessWidget {
  const StoreReviewsTab({super.key, required this.profile});
  final SellerProfile profile;
  @override
  Widget build(BuildContext context) {
    if (profile.reviewCount == 0) {
      return KitCard(
        padding: const EdgeInsets.all(20),
        child: Column(children: [
          const KitIconBox(PhosphorIconsFill.star, bg: AppColors.amberTint, fg: AppColors.amberBright, size: 48),
          const Gap(10),
          Text(tr.storeNoReviewsTitle, style: context.typo.titleSmall.copyWith(color: AppColors.grey1000)),
          const Gap(4),
          Text(tr.storeNoReviewsBody, textAlign: TextAlign.center, style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
        ]),
      );
    }
    final max = profile.distribution.fold<int>(1, (m, c) => c > m ? c : m);
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      KitCard(
        child: Row(children: [
          Column(children: [
            Text(profile.average!.toStringAsFixed(1), style: context.typo.headlineMedium.copyWith(color: AppColors.grey1000, fontSize: 36)),
            _Stars(profile.average!.round()),
            const Gap(2),
            Text(tr.storeReviewCount(profile.reviewCount), style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
          ]),
          const Gap(16),
          Expanded(
            child: Column(children: [
              for (final (i, c) in profile.distribution.indexed)
                Padding(
                  padding: const EdgeInsets.symmetric(vertical: 2),
                  child: Row(children: [
                    SizedBox(width: 12, child: Text('${5 - i}', style: context.typo.bodySmall.copyWith(color: AppColors.grey600))),
                    const Gap(6),
                    Expanded(
                      child: ClipRRect(
                        borderRadius: BorderRadius.circular(4),
                        child: LinearProgressIndicator(value: c / max, minHeight: 6, backgroundColor: AppColors.surfaceSoft, valueColor: const AlwaysStoppedAnimation(AppColors.amberBright)),
                      ),
                    ),
                    const Gap(6),
                    SizedBox(width: 22, child: Text('$c', textAlign: TextAlign.end, style: context.typo.bodySmall.copyWith(color: AppColors.grey600))),
                  ]),
                ),
            ]),
          ),
        ]),
      ),
      for (final r in profile.reviews) ...[
        const Gap(8),
        KitCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text(r.name, style: context.typo.labelMedium.copyWith(color: AppColors.grey1000, fontWeight: FontWeight.w600))),
              _Stars(r.stars),
            ]),
            if (r.comment.isNotEmpty) ...[const Gap(4), Text(r.comment, style: context.typo.bodySmall.copyWith(color: AppColors.grey800, height: 1.4))],
            if (r.tags.isNotEmpty) ...[const Gap(6), Wrap(spacing: 6, runSpacing: 6, children: [for (final t in r.tags) KitPill(t, tone: KitTone.neutral)])],
            const Gap(6),
            Row(children: [
              PhosphorIcon(PhosphorIconsFill.sealCheck, size: 13, color: AppColors.green700),
              const Gap(4),
              Expanded(
                child: Text(
                  r.date == null ? tr.storeVerifiedPurchase : '${tr.storeVerifiedPurchase} · ${DateFormat('d MMM y').format(r.date!)}',
                  style: context.typo.bodySmall.copyWith(color: AppColors.grey600, fontSize: 11),
                ),
              ),
            ]),
          ]),
        ),
      ],
    ]);
  }
}

class _Stars extends StatelessWidget {
  const _Stars(this.stars);
  final int stars;
  @override
  Widget build(BuildContext context) => Row(mainAxisSize: MainAxisSize.min, children: [
        for (var i = 1; i <= 5; i++) PhosphorIcon(PhosphorIconsFill.star, size: 14, color: i <= stars ? AppColors.amberBright : AppColors.grey200),
      ]);
}

/// About tab: the shop's own words and the practical details.
class StoreAboutTab extends StatelessWidget {
  const StoreAboutTab({super.key, required this.store, required this.profile, this.onEdit, this.footer});
  final Storefront store;
  final SellerProfile profile;
  final VoidCallback? onEdit;
  final Widget? footer;
  @override
  Widget build(BuildContext context) {
    final since = store.createdAt ?? profile.memberSince;
    final rows = <(IconData, String, String)>[
      if ((store.deliveryInfo ?? '').isNotEmpty) (PhosphorIconsBold.truck, tr.delivery, store.deliveryInfo!),
      if ((store.returnsInfo ?? '').isNotEmpty) (PhosphorIconsBold.arrowsClockwise, tr.storeReturns, store.returnsInfo!),
      if ((store.hours ?? '').isNotEmpty) (PhosphorIconsBold.clock, tr.storeHours, store.hours!),
      if ((store.city ?? '').isNotEmpty) (PhosphorIconsBold.mapPin, tr.storeLocation, store.city!),
      (PhosphorIconsBold.buildings, tr.storeBusiness, store.isRegisteredBusiness || profile.business ? tr.registeredBusiness : tr.storeIndividualSeller),
      if (since != null) (PhosphorIconsBold.calendarBlank, tr.storeOnCleerSince, DateFormat('MMMM y').format(since)),
    ];
    return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      if ((store.bio ?? '').isNotEmpty) ...[
        KitCard(child: Text(store.bio!, style: context.typo.bodyMedium.copyWith(color: AppColors.grey800, height: 1.45))),
        const Gap(8),
      ],
      KitCard(
        padding: EdgeInsets.zero,
        child: Column(children: [
          for (final (i, r) in rows.indexed) ...[
            if (i > 0) const Divider(height: 1, color: AppColors.surfaceSoft),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
              child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                PhosphorIcon(r.$1, size: 18, color: AppColors.brandDeep),
                const Gap(10),
                SizedBox(width: 104, child: Text(r.$2, style: context.typo.bodySmall.copyWith(color: AppColors.grey600))),
                Expanded(child: Text(r.$3, style: context.typo.bodySmall.copyWith(color: AppColors.grey1000, fontWeight: FontWeight.w600))),
              ]),
            ),
          ],
        ]),
      ),
      if (onEdit != null) ...[
        const Gap(8),
        OutlinedButton.icon(onPressed: onEdit, icon: PhosphorIcon(PhosphorIconsBold.pencilSimple, size: 16), label: Text(tr.storeEditDetails)),
      ],
      if (footer != null) ...[const Gap(8), footer!],
    ]);
  }
}
