import 'package:cleer/domain/policies/find_request.dart';
import 'package:cleer/ui/common/flow_page.dart';
import 'package:cleer/ui/core/format/naira.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:intl/intl.dart';

/// "Within 10 km", "Anywhere in Lagos", or nothing when the search had no radius.
String? findRadiusText(FindRequest r, {String? wholeArea}) => r.radiusKm != null
    ? tr.buy2FindWithinKm(r.radiusKm!)
    : r.wholeArea && (wholeArea ?? '').isNotEmpty
        ? tr.buy2FindAnywhereIn(wholeArea!)
        : null;

/// "Today or tomorrow", "This week", "Sat 12 Dec".
String findWhenText(FindRequest r) => switch (r.when) {
      JobWhen.soon => tr.buy2WhenSoon,
      JobWhen.thisWeek => tr.buy2WhenThisWeek,
      JobWhen.date => r.date == null ? tr.buy2WhenSoon : DateFormat('EEE d MMM').format(r.date!),
    };

String findIncludesText(JobIncludes i) => i == JobIncludes.partsAndLabour ? tr.buy2IncludesParts : tr.buy2IncludesLabour;

/// The lines of a request as the "Here's what we're looking for" card and Find-Ask show them.
List<(String, String)> findRequestLines(FindRequest r, {String? whereLine}) => [
      (r.isService ? tr.buy2LineJob : tr.buy2LineItem, r.item),
      if (r.isService)
        (tr.buy2LineIncludes, findIncludesText(r.includes))
      else if (r.type.trim().isNotEmpty)
        (tr.buy2LineType, r.type.trim()),
      if ((whereLine ?? r.where).isNotEmpty) (tr.buy2LineWhere, whereLine ?? r.where),
      if (r.isService) (tr.buy2LineWhen, findWhenText(r)),
      (tr.buy2LineBudget, r.budget == null ? tr.buy2BudgetAny : tr.buy2BudgetUpTo(naira(r.budget!))),
    ];

/// "Here's what we're looking for · Tap a line to change it". Each line opens Find-Edit.
class FindLookingForCard extends StatelessWidget {
  const FindLookingForCard({super.key, required this.request, required this.onEdit, this.whereLine});
  final FindRequest request;
  final VoidCallback onEdit;
  final String? whereLine;

  @override
  Widget build(BuildContext context) {
    final lines = findRequestLines(request, whereLine: whereLine);
    return Container(
      key: const ValueKey('find-looking-for'),
      decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: AppColors.outline)),
      clipBehavior: Clip.antiAlias,
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        Padding(
          padding: const EdgeInsets.fromLTRB(14, 12, 14, 6),
          child: Row(children: [
            Expanded(child: Text(tr.buy2LookingForTitle, style: context.typo.titleSmall.copyWith(fontWeight: FontWeight.w600, color: AppColors.grey1000))),
            Text(tr.buy2LookingForTap, style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
          ]),
        ),
        for (final (label, value) in lines)
          InkWell(
            onTap: onEdit,
            child: Padding(
              padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 9),
              child: Row(children: [
                SizedBox(width: 72, child: Text(label, style: context.typo.bodySmall.copyWith(color: AppColors.grey600))),
                Expanded(child: Text(value, maxLines: 2, overflow: TextOverflow.ellipsis, style: context.typo.bodyMedium.copyWith(fontWeight: FontWeight.w600, color: AppColors.grey1000))),
                const PhosphorIcon(PhosphorIconsBold.pencilSimple, size: 13, color: AppColors.grey500),
              ]),
            ),
          ),
        const Gap(6),
      ]),
    );
  }
}

/// What one result costs: price, how it gets to you, Cleer's fee, and what you pay. Delivery is only priced where
/// the data has it; a courier is priced at checkout, so the total says "before delivery".
class FindCostRows extends StatelessWidget {
  const FindCostRows({super.key, required this.cost});
  final FindCost cost;

  @override
  Widget build(BuildContext context) {
    final c = cost;
    final service = c.delivery == FindDelivery.service;
    final (deliveryLabel, deliveryValue) = switch (c.delivery) {
      FindDelivery.ownRider => (findRiderLabel(c.deliveryDays), naira(c.deliveryFee)),
      FindDelivery.courier => (tr.buy2DeliveryCourier, tr.buy2DeliveryAtCheckout),
      FindDelivery.seller => (tr.buy2DeliverySeller, tr.buy2DeliveryAgree),
      FindDelivery.pickupOnly => (tr.buy2DeliveryPickup, naira(0)),
      FindDelivery.service || FindDelivery.unknown => ('', ''),
    };
    final extra = c.delivery == FindDelivery.courier || c.delivery == FindDelivery.seller;
    return Column(key: const ValueKey('find-cost'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      FlowRow(service ? findServicePriceLabel(c) : tr.buy2CostPrice, naira(c.price)),
      if (service) FlowRow(tr.buy2CostCallOut, naira(c.callOut)),
      if (deliveryLabel.isNotEmpty) FlowRow(deliveryLabel, deliveryValue),
      FlowRow(tr.buy2CostFee, naira(c.fee)),
      FlowRow(extra ? tr.buy2CostTotalBeforeDelivery : tr.buy2CostTotal, naira(c.total), strong: true),
    ]);
  }
}

/// "Delivery · rider, today" for the shop's own rider.
String findRiderLabel(int? days) => switch (days) {
      0 || null => tr.buy2DeliveryRiderToday,
      1 => tr.buy2DeliveryRiderTomorrow,
      final d => tr.buy2DeliveryRiderDays(d),
    };

/// "Delivers today" on a result whose shop delivers with its own rider.
String? findDeliversTag(FindCost c) => c.delivery != FindDelivery.ownRider
    ? null
    : switch (c.deliveryDays) {
        0 || null => tr.buy2DeliversToday,
        1 => tr.buy2DeliversTomorrow,
        final d => tr.buy2DeliversInDays(d),
      };

/// "Fixed price · parts included" (Nearby-Service), or "Fixed price" when the provider didn't say.
String findServicePriceLabel(FindCost c) => switch (c.partsIncluded) {
      true => tr.buy2FixedPartsIncluded,
      false => tr.buy2FixedLabourOnly,
      null => tr.buy2CostFixedPrice,
    };

/// "₦89,710 total" under a result that isn't the top one.
String findTotalLine(FindCost c) => c.estimate
    ? tr.buy2FromEstimate(naira(c.price))
    : c.delivery == FindDelivery.pickupOnly
    ? tr.buy2TotalNoDelivery(naira(c.total))
    : c.delivery == FindDelivery.courier || c.delivery == FindDelivery.seller
        ? tr.buy2TotalPlusDelivery(naira(c.total))
        : tr.buy2TotalShort(naira(c.total));

/// "Delivers · courier", "Pick up only" and so on, for the small line under a result.
String? findDeliveryShort(FindDelivery d) => switch (d) {
      FindDelivery.courier => tr.buy2ShortCourier,
      FindDelivery.ownRider => null,
      FindDelivery.seller => tr.buy2ShortSeller,
      FindDelivery.pickupOnly => tr.buy2ShortPickup,
      FindDelivery.service || FindDelivery.unknown => null,
    };

/// Two-letter initials for a shop avatar ("Halima Foods" → "HF").
String shopInitials(String name) {
  final words = name.trim().split(RegExp(r'\s+')).where((w) => w.isNotEmpty).toList();
  if (words.isEmpty) return '';
  final first = words.first.characters.first;
  final second = words.length > 1 ? words[1].characters.first : (words.first.characters.length > 1 ? words.first.characters.elementAt(1) : '');
  return (first + second).toUpperCase();
}
