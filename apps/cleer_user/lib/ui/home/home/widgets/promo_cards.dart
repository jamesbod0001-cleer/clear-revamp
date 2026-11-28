import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/domain/providers/promo/promo_provider.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:hooks_riverpod/legacy.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';

/// Hidden for the rest of the session once the customer taps "Not now".
final promoDismissedProvider = StateProvider<bool>((ref) => false);

/// Home: "First transaction free" (new users) or "We've missed you" (dormant ≥ 30 days).
/// Place under EscrowSummaryCard.
class PromoCard extends ConsumerWidget {
  const PromoCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final promo = ref.watch(activePromoProvider).value;
    if (promo == null) return const SizedBox.shrink();
    final start = () => CreateAgreementRoute(type: .send).push(context);

    if (promo.kind != PromoKind.firstTransactionFree) {
      if (ref.watch(promoDismissedProvider)) return const SizedBox.shrink();
      final first = ref.watch(userProfileProvider).value?.firstName ?? '';
      final winback = promo.kind == PromoKind.winback;
      // Prototype win-back card: white, green icon box, two equal buttons.
      Widget button(String label, Color bg, Color fg, VoidCallback onTap) => Expanded(
            child: Material(
              color: bg,
              borderRadius: BorderRadius.circular(12),
              clipBehavior: Clip.antiAlias,
              child: InkWell(onTap: onTap, child: SizedBox(height: 40, child: Center(child: Text(label, style: TextStyle(fontSize: 14, fontWeight: FontWeight.w600, height: 1.3, color: fg))))),
            ),
          );
      return Container(
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(18), border: Border.all(color: const Color(0xFFE6E8EB))),
        child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Row(children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(color: const Color(0xFFEEFDF3), borderRadius: BorderRadius.circular(12)),
              child: const Center(child: PhosphorIcon(PhosphorIconsFill.handHeart, size: 20, color: Color(0xFF005833))),
            ),
            const Gap(12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(winback ? (first.isEmpty ? tr.promoMissedYou : tr.promoMissedYouName(first)) : promo.label, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, height: 1.3, color: Color(0xFF1C211C))),
                const Gap(2),
                Text(tr.promoFeeFreeUpTo('${(promo.maxAmount / 1000).round()}'), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w400, height: 1.3, color: Color(0xFF6D716D))),
              ]),
            ),
          ]),
          const Gap(12),
          Row(children: [
            button(tr.promoClaimOffer, const Color(0xFF60E491), const Color(0xFF04190C), start),
            const Gap(8),
            button(tr.notNow, const Color(0xFFF2F3F2), const Color(0xFF424742), () => ref.read(promoDismissedProvider.notifier).state = true),
          ]),
        ]),
      );
    }
    return Material(
      color: Colors.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: const BorderSide(color: Color(0xFFE6E8EB))),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: start,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(color: const Color(0xFFEEFDF3), borderRadius: BorderRadius.circular(12)),
              child: const Center(child: PhosphorIcon(PhosphorIconsFill.gift, size: 20, color: Color(0xFF005833))),
            ),
            const Gap(12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(tr.yourFirstTransactionIsFree, style: const TextStyle(fontSize: 14, fontWeight: FontWeight.w600, height: 1.3, color: Color(0xFF1C211C))),
                const Gap(2),
                Text(tr.weCoverTheFeesOnYour('${(promo.maxAmount / 1000).round()}'), style: const TextStyle(fontSize: 12, fontWeight: FontWeight.w400, height: 1.3, color: Color(0xFF6D716D))),
              ]),
            ),
            const PhosphorIcon(PhosphorIconsBold.caretRight, size: 14, color: Color(0xFFB3B5B3)),
          ]),
        ),
      ),
    );
  }
}
