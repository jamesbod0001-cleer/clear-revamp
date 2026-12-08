import 'package:cleer/domain/policies/find_request.dart';
import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/providers/guest/sample_buy2.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/common/flow_page.dart';
import 'package:cleer/ui/core/format/naira.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/storefront/find/find_widgets.dart';
import 'package:cleer/ui/trust/trust_band_ui.dart';
import 'package:cleer_api/cleer_api.dart' show growthRepositoryProvider;
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';

/// Back-2-Reorder: a buyer's finished shop order and the same listing today (growth action reorderInfo, shared/reorder.ts).
final reorderInfoProvider = FutureProvider.autoDispose.family<Map<String, dynamic>, String>((ref, agreementId) async {
  if (ref.watch(guestModeProvider)) return SampleBuy2.reorder();
  return Map<String, dynamic>.from(await runGrowth(ref.read(growthRepositoryProvider), 'reorderInfo', {'agreementId': agreementId}) as Map);
});

/// How today's price compares with what the buyer last paid for the item.
String reorderPriceLine(num last, num now, DateTime? when) {
  final date = when == null ? '' : DateFormat('d MMM').format(when.toLocal());
  final diff = (now - last).abs();
  if (diff < 1) return tr.buy2PriceSame(date);
  return now > last ? tr.buy2PriceUp(naira(diff), date) : tr.buy2PriceDown(naira(diff), date);
}

/// On a released deal the buyer bought from a shop: order the same thing again. Shows nothing for other deals.
class ReorderEntry extends ConsumerWidget {
  const ReorderEntry({super.key, required this.agreementId});
  final String agreementId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final r = ref.watch(reorderInfoProvider(agreementId)).value;
    if (r == null || r['reorderable'] != true || r['available'] != true) return const SizedBox.shrink();
    final price = r['price'] as num?;
    return Padding(
      padding: const EdgeInsets.only(bottom: 8),
      child: KitCard(
        key: const Key('reorder-entry'),
        onTap: () => ReorderScreen.open(context, agreementId),
        child: Row(children: [
          const KitIconBox(PhosphorIconsDuotone.arrowsClockwise),
          const Gap(10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(tr.buy2ReorderEntry, style: context.typo.bodyMedium.copyWith(fontWeight: FontWeight.w600, color: AppColors.grey1000)),
              if (price != null) Text(tr.buy2ReorderEntrySub('${r['storeName']}', naira(price)), style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
            ]),
          ),
          const PhosphorIcon(PhosphorIconsBold.caretRight, size: 12, color: AppColors.grey300),
        ]),
      ),
    );
  }
}

class ReorderScreen extends ConsumerWidget {
  const ReorderScreen({super.key, required this.agreementId});
  final String agreementId;

  static Future<void> open(BuildContext context, String agreementId) =>
      Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => ReorderScreen(agreementId: agreementId)));

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(reorderInfoProvider(agreementId));
    final r = async.value;
    void compare() => context.push(Uri(path: const NearbyStorefrontsRoute().location, queryParameters: {if (r?['title'] is String) 'q': r!['title'] as String}).toString());
    if (r == null || r['reorderable'] != true) {
      return FlowPage(
        title: tr.buy2ReorderTitle,
        children: [
          if (async.isLoading)
            const Center(child: Padding(padding: EdgeInsets.all(32), child: CircularProgressIndicator(color: AppColors.brandDeep)))
          else
            KitNote(text: async.hasError ? failureText(async.error!) : tr.buy2ReorderUnavailable('')),
        ],
      );
    }
    final available = r['available'] == true;
    final cost = available ? findCost(r) : null;
    final store = '${r['storeName']}';
    final trust = (r['trust'] as num?)?.round();
    final last = r['lastPrice'] as num?;
    final now = r['price'] as num?;
    final item = r['listingId'] is String
        ? Uri(path: PublicStorefrontRoute(handle: '${r['handle']}').location, queryParameters: {'listing': r['listingId'] as String}).toString()
        : PublicStorefrontRoute(handle: '${r['handle']}').location;
    return FlowPage(
      title: tr.buy2ReorderTitle,
      primaryKey: const Key('reorder-pay'),
      primaryLabel: available ? tr.buy2ReorderPay : tr.buy2ReorderCompare,
      onPrimary: available ? () => context.push(item) : compare,
      secondaryLabel: available ? tr.buy2ReorderCompare : null,
      onSecondary: available ? compare : null,
      children: [
        FlowHeading(tr.buy2ReorderHeading),
        KitCard(
          child: Row(children: [
            Container(
              width: 44,
              height: 44,
              decoration: BoxDecoration(color: AppColors.brandTint, borderRadius: BorderRadius.circular(12)),
              child: Center(child: Text(shopInitials(store), style: context.typo.labelLarge.copyWith(fontWeight: FontWeight.w700, color: AppColors.brandDeep))),
            ),
            const Gap(10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('${r['title']}', style: context.typo.titleSmall.copyWith(fontWeight: FontWeight.w600)),
                const Gap(2),
                Wrap(spacing: 6, runSpacing: 4, crossAxisAlignment: WrapCrossAlignment.center, children: [
                  Text(store, style: context.typo.bodySmall.copyWith(color: AppColors.grey700)),
                  if (trust != null) TrustBandPill(score: trust, compact: true),
                ]),
              ]),
            ),
          ]),
        ),
        const Gap(10),
        if (!available)
          KitBanner(key: const Key('reorder-unavailable'), tone: KitTone.warn, text: tr.buy2ReorderUnavailable(store))
        else ...[
          if (last != null && now != null)
            KitNote(key: const Key('reorder-price-line'), text: reorderPriceLine(last, now, DateTime.tryParse('${r['lastAt'] ?? ''}')), caution: now > last),
          const Gap(10),
          if (cost != null) KitCard(child: FindCostRows(cost: cost)),
          const Gap(10),
          Text(tr.buy2ReorderAddress, style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
        ],
      ],
    );
  }
}
