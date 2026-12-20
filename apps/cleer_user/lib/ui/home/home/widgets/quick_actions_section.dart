import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/preview/guest_gate.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';

/// "Start a transaction": clean white cards + Payment link / Refer & earn tiles.
class QuickActionsSection extends ConsumerWidget {
  const QuickActionsSection({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    // Prototype v2: the question, then the two actions with the seller's first. The four tool links live under
    // Home's "More" (HomeToolLinks below).
    return Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(tr.home2WhatToDo, style: context.typo.bodyMedium.copyWith(fontSize: 15, fontWeight: FontWeight.w600, height: 1.3, color: AppColors.grey1000)),
      const Gap(12),
      IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(
            child: _ActionCard(
              key: const Key('home-get-paid'),
              icon: PhosphorIconsBold.arrowDownLeft,
              iconBg: AppColors.primaryBlue,
              title: tr.home2GetPaid,
              subtitle: tr.home2GetPaidSub,
              pill: tr.youReTheSeller,
              pillBg: AppColors.brandTint,
              pillFg: AppColors.blue800,
              onTap: () => guestGuard(context, ref, () => CreateAgreementRoute(type: .request).push(context)),
            ),
          ),
          const Gap(10),
          Expanded(
            child: _ActionCard(
              key: const Key('home-pay-seller'),
              icon: PhosphorIconsBold.arrowUpRight,
              iconBg: AppColors.primary,
              title: tr.home2PaySeller,
              subtitle: tr.home2PaySellerSub,
              pill: tr.youReTheBuyer,
              pillBg: AppColors.successLight,
              pillFg: AppColors.success,
              // Kept from the earlier decision: Home has no separate abroad banner, so this card says it.
              tag: tr.worksFromAbroad,
              onTap: () => guestGuard(context, ref, () => CreateAgreementRoute(type: .send).push(context)),
            ),
          ),
        ]),
      ),
    ]);
  }
}

/// Payment link, Refer and earn, Verify a link and Seller badge: shown under Home's "More".
class HomeToolLinks extends ConsumerWidget {
  const HomeToolLinks({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) => Material(
        color: context.color.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: const BorderSide(color: AppColors.border)),
        child: Padding(
          padding: const EdgeInsets.symmetric(vertical: 12, horizontal: 4),
          child: Row(children: [
            _Link(icon: PhosphorIconsDuotone.linkSimple, label: tr.paymentLink, onTap: () => guestGuard(context, ref, () => PaymentLinksRoute().push(context))),
            _Link(icon: PhosphorIconsDuotone.gift, label: tr.referEarn, onTap: () => guestGuard(context, ref, () => ReferralsRoute().push(context))),
            _Link(icon: PhosphorIconsDuotone.shieldCheck, label: tr.verifyLink, onTap: () => VerifyLinkRoute().push(context)),
            _Link(icon: PhosphorIconsDuotone.sealCheck, label: tr.sellerBadge, onTap: () => guestGuard(context, ref, () => SellerBadgeRoute().push(context))),
          ]),
        ),
      );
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
              decoration: BoxDecoration(color: AppColors.brandTint, borderRadius: BorderRadius.circular(12)),
              child: Center(child: PhosphorIcon(icon, size: 20, color: AppColors.brandDeep)),
            ),
            const Gap(6),
            Text(label,
                textAlign: TextAlign.center,
                maxLines: 1,
                overflow: TextOverflow.ellipsis,
                style: context.typo.labelSmall.copyWith(color: AppColors.grey800, fontSize: 11, fontWeight: FontWeight.w600, height: 1.2)),
          ]),
        ),
      );
}

class _ActionCard extends StatelessWidget {
  const _ActionCard({super.key, required this.icon, required this.iconBg, required this.title, required this.subtitle, required this.onTap, this.pill, this.pillBg, this.pillFg, this.tag});
  final String? pill;
  final Color? pillBg, pillFg;

  /// A second, quiet pill such as "Works from abroad".
  final String? tag;
  final PhosphorIconData icon;
  final Color iconBg;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => Material(
        color: context.color.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: const BorderSide(color: AppColors.border)),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.all(12),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(
                width: 34,
                height: 34,
                decoration: BoxDecoration(color: iconBg, borderRadius: BorderRadius.circular(10)),
                child: Center(child: PhosphorIcon(icon, color: AppColors.secondary, size: 20)),
              ),
              const Gap(10),
              Text(title, style: context.typo.bodyMedium.copyWith(fontSize: 15, fontWeight: FontWeight.w600, height: 1.3, color: AppColors.grey1000)),
              const Gap(3),
              Text(subtitle, style: context.typo.bodySmall.copyWith(fontSize: 12, height: 1.45, color: AppColors.grey600)),
              if (pill != null || tag != null) ...[
                const Gap(10),
                Wrap(spacing: 6, runSpacing: 4, children: [
                  if (pill != null) _Pill(pill!, bg: pillBg ?? AppColors.surfaceSoft, fg: pillFg ?? AppColors.grey800),
                  if (tag != null) _Pill(tag!, bg: AppColors.surfaceSoft, fg: AppColors.grey800),
                ]),
              ],
            ]),
          ),
        ),
      );
}


class _Pill extends StatelessWidget {
  const _Pill(this.text, {required this.bg, required this.fg});
  final String text;
  final Color bg, fg;
  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 2),
        decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(10)),
        child: Text(text, style: context.typo.labelSmall.copyWith(color: fg, fontSize: 11, fontWeight: FontWeight.w600)),
      );
}
