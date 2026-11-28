import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/preview/guest_gate.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';

/// "Start a transaction": clean white cards + Payment link / Refer & earn tiles.
class QuickActionsSection extends ConsumerWidget {
  const QuickActionsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(tr.startATransactionTitle, style: context.typo.bodyMedium.copyWith(fontSize: 15, fontWeight: FontWeight.w600, height: 1.3, color: const Color(0xFF1C211C))),
      const Gap(12),
      IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(
            child: _ActionCard(
              icon: PhosphorIconsBold.arrowUpRight,
              iconBg: const Color(0xFF60E491),
              title: tr.sendFundsTitle,
              subtitle: tr.heldUntilYouConfirmDelivery,
              pill: tr.youReTheBuyer,
              pillBg: const Color(0xFFEEFDF3),
              pillFg: const Color(0xFF005833),
              onTap: () => guestGuard(context, ref, () => CreateAgreementRoute(type: .send).push(context)),
            ),
          ),
          const Gap(10),
          Expanded(
            child: _ActionCard(
              icon: PhosphorIconsBold.arrowDownLeft,
              iconBg: const Color(0xFF62AFFF),
              title: tr.requestPaymentTitle,
              subtitle: tr.securedBeforeYouDeliver,
              pill: tr.youReTheSeller,
              pillBg: const Color(0xFFEBF1FC),
              pillFg: const Color(0xFF1D3B75),
              onTap: () => guestGuard(context, ref, () => CreateAgreementRoute(type: .request).push(context)),
            ),
          ),
        ]),
      ),
      const Gap(12),
      const AbroadBanner(),
      const Gap(12),
      Material(
        color: context.color.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: const BorderSide(color: Color(0xFFE6E8EB))),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
          child: Row(children: [
            _Link(icon: PhosphorIconsDuotone.linkSimple, label: tr.paymentLink, onTap: () => guestGuard(context, ref, () => PaymentLinksRoute().push(context))),
            _Link(icon: PhosphorIconsDuotone.gift, label: tr.referEarn, onTap: () => guestGuard(context, ref, () => ReferralsRoute().push(context))),
            _Link(icon: PhosphorIconsDuotone.shieldCheck, label: tr.verifyLink, onTap: () => VerifyLinkRoute().push(context)),
            _Link(icon: PhosphorIconsDuotone.sealCheck, label: tr.sellerBadge, onTap: () => guestGuard(context, ref, () => SellerBadgeRoute().push(context))),
          ]),
        ),
      ),
    ]);
  }
}

class _Link extends StatelessWidget {
  const _Link({required this.icon, required this.label, required this.onTap});
  final PhosphorIconData icon;
  final String label;
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) => Expanded(
        child: InkWell(
          onTap: onTap,
          borderRadius: BorderRadius.circular(12),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Container(
              width: 40,
              height: 40,
              decoration: BoxDecoration(color: const Color(0xFFEBF1FC), borderRadius: BorderRadius.circular(12)),
              child: Center(child: PhosphorIcon(icon, size: 20, color: const Color(0xFF030551))),
            ),
            const Gap(6),
            Text(label,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.typo.labelSmall.copyWith(color: const Color(0xFF424742), fontSize: 11, fontWeight: FontWeight.w600, height: 1.2)),
          ]),
        ),
      );
}

class _ActionCard extends StatelessWidget {
  const _ActionCard({required this.icon, required this.iconBg, required this.title, required this.subtitle, required this.onTap, this.pill, this.pillBg, this.pillFg});
  final String? pill;
  final Color? pillBg, pillFg;
  final PhosphorIconData icon;
  final Color iconBg;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: context.color.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: const BorderSide(color: Color(0xFFE6E8EB))),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(color: iconBg, borderRadius: BorderRadius.circular(12)),
                child: Center(child: PhosphorIcon(icon, color: const Color(0xFF030551), size: 20)),
              ),
              const Gap(14),
              Text(title, style: context.typo.bodyMedium.copyWith(fontSize: 15, fontWeight: FontWeight.w600, height: 1.3, color: const Color(0xFF1C211C))),
              const Gap(3),
              Text(subtitle, style: context.typo.bodySmall.copyWith(fontSize: 12, height: 1.45, color: const Color(0xFF6D716D))),
              if (pill != null) ...[
                const Gap(14),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
                  decoration: BoxDecoration(color: pillBg, borderRadius: BorderRadius.circular(10)),
                  child: Text(pill!, style: context.typo.labelSmall.copyWith(color: pillFg, fontSize: 11, fontWeight: FontWeight.w600)),
                ),
              ],
            ]),
          ),
        ),
      );
}


/// Navy banner under the two start cards: the way in for buyers living abroad.
class AbroadBanner extends StatelessWidget {
  const AbroadBanner({super.key});

  @override
  Widget build(BuildContext context) => Material(
        color: const Color(0xFF030551),
        borderRadius: BorderRadius.circular(18),
        clipBehavior: Clip.antiAlias,
        child: InkWell(
          onTap: () => const AbroadBuyingRoute().push(context),
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Row(children: [
              Container(
                width: 40,
                height: 40,
                decoration: BoxDecoration(color: const Color(0x2E62AFFF), borderRadius: BorderRadius.circular(12)),
                child: const Center(child: PhosphorIcon(PhosphorIconsDuotone.airplaneTilt, size: 20, color: Color(0xFF62AFFF))),
              ),
              const Gap(12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text('Buying at home from abroad?',
                      style: context.typo.bodyMedium.copyWith(fontSize: 14, fontWeight: FontWeight.w600, height: 1.3, color: const Color(0xFFFAFAFA))),
                  const Gap(2),
                  Text('Send to family in Nigeria, or ship Nigerian goods to you.',
                      style: context.typo.bodySmall.copyWith(fontSize: 12, height: 1.3, color: const Color(0xFFC2CBDE))),
                ]),
              ),
              const Gap(12),
              const PhosphorIcon(PhosphorIconsRegular.caretRight, size: 18, color: Color(0xFFC2CBDE)),
            ]),
          ),
        ),
      );
}
