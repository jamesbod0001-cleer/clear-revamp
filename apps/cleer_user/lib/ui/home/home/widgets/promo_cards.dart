import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/domain/providers/promo/promo_provider.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

/// Home: "First transaction free" (new users) or "We've missed you" (dormant ≥ 30 days).
/// Place under EscrowSummaryCard.
class PromoCard extends ConsumerWidget {
  const PromoCard({super.key, required this.firstName, this.daysAway});
  final String firstName;
  final int? daysAway;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final promo = ref.watch(activePromoProvider).value;
    if (promo == null) return const SizedBox.shrink();
    final start = () => CreateAgreementRoute(type: .send).push(context);

    if (promo.kind == PromoKind.winback) {
      return Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(color: context.color.secondary, borderRadius: BorderRadius.circular(18)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(tr.weVeMissedYou, style: context.typo.bodySmall.copyWith(color: context.color.green400, letterSpacing: 1, fontWeight: FontWeight.w600)),
          const Gap(6),
          Text(tr.itSBeenDays('${daysAway ?? 30}', '${firstName}', '${promo.label}'), style: context.typo.titleMedium.copyWith(color: Colors.white)),
          const Gap(12),
          FilledButton(onPressed: start, child: Text(tr.useMyOffer)),
        ]),
      );
    }
    return Material(
      color: context.color.successLight,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: context.color.green200)),
      child: ListTile(
        onTap: start,
        contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
        leading: CircleAvatar(backgroundColor: context.color.primary, child: PhosphorIcon(PhosphorIcons.gift(PhosphorIconsStyle.fill), color: context.color.secondary)),
        title: Text(tr.yourFirstTransactionIsFree, style: context.typo.titleSmall),
        subtitle: Text(tr.weCoverTheFeesOnYour('${(promo.maxAmount / 1000).round()}'), style: context.typo.bodySmall),
        trailing: PhosphorIcon(PhosphorIcons.caretRight(PhosphorIconsStyle.bold), size: 16),
      ),
    );
  }
}
