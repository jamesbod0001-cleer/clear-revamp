import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/core/localization/generated/app_localizations.dart';
import 'package:cleer/ui/preview/guest_gate.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

/// "Start a transaction": clean white cards + Payment link / Refer & earn tiles.
class QuickActionsSection extends ConsumerWidget {
  const QuickActionsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final l10n = AppLocalizations.of(context)!;
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(tr.startATransactionTitle, style: context.typo.titleSmall),
      const Gap(12),
      IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(
            child: _ActionCard(
              icon: PhosphorIcons.arrowUpRight(PhosphorIconsStyle.bold),
              iconBg: context.color.primary,
              title: tr.sendFundsTitle,
              subtitle: tr.heldUntilYouConfirmDelivery,
              pill: tr.youReTheBuyer,
              pillBg: context.color.successLight,
              pillFg: context.color.success,
              onTap: () => guestGuard(context, ref, () => CreateAgreementRoute(type: .send).push(context)),
            ),
          ),
          const Gap(10),
          Expanded(
            child: _ActionCard(
              icon: PhosphorIcons.arrowDownLeft(PhosphorIconsStyle.bold),
              iconBg: context.color.primaryBlue,
              title: tr.requestPaymentTitle,
              subtitle: tr.securedBeforeYouDeliver,
              pill: tr.youReTheSeller,
              pillBg: context.color.infoLight,
              pillFg: context.color.blue900,
              onTap: () => guestGuard(context, ref, () => CreateAgreementRoute(type: .request).push(context)),
            ),
          ),
        ]),
      ),
      const Gap(10),
      Material(
        color: context.color.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: context.color.outline)),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
          child: Row(children: [
            _Link(icon: PhosphorIcons.linkSimple(PhosphorIconsStyle.duotone), label: tr.paymentLink, onTap: () => guestGuard(context, ref, () => PaymentLinksRoute().push(context))),
            _Link(icon: PhosphorIcons.gift(PhosphorIconsStyle.duotone), label: tr.referEarn, onTap: () => guestGuard(context, ref, () => ReferralsRoute().push(context))),
            _Link(icon: PhosphorIcons.shieldCheck(PhosphorIconsStyle.duotone), label: tr.verifyLink, onTap: () => VerifyLinkRoute().push(context)),
            _Link(icon: PhosphorIcons.sealCheck(PhosphorIconsStyle.duotone), label: tr.sellerBadge, onTap: () => guestGuard(context, ref, () => SellerBadgeRoute().push(context))),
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
              decoration: BoxDecoration(color: context.color.infoLight, borderRadius: BorderRadius.circular(12)),
              child: Center(child: PhosphorIcon(icon, size: 20, color: context.color.secondary)),
            ),
            const Gap(6),
            Text(label, style: context.typo.labelSmall.copyWith(color: context.color.grey800, fontWeight: FontWeight.w600)),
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
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: context.color.outline)),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(14),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(
                width: 44,
                height: 44,
                decoration: BoxDecoration(color: iconBg, borderRadius: BorderRadius.circular(14)),
                child: Center(child: PhosphorIcon(icon, color: context.color.secondary, size: 22)),
              ),
              const Gap(14),
              Text(title, style: context.typo.titleMedium),
              const Gap(3),
              Text(subtitle, style: context.typo.bodySmall.copyWith(color: context.color.grey600)),
              if (pill != null) ...[
                const Gap(10),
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

