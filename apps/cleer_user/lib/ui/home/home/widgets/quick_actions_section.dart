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
      Text(l10n.startATransaction, style: context.typo.titleMedium),
      const Gap(12),
      IntrinsicHeight(
        child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Expanded(
            child: _ActionCard(
              icon: PhosphorIcons.arrowUpRight(PhosphorIconsStyle.bold),
              iconBg: context.color.primary,
              title: l10n.sendFunds,
              subtitle: tr.heldSafelyUntilYouConfirmDelivery,
              onTap: () => guestGuard(context, ref, () => CreateAgreementRoute(type: .send).push(context)),
            ),
          ),
          const Gap(10),
          Expanded(
            child: _ActionCard(
              icon: PhosphorIcons.arrowDownLeft(PhosphorIconsStyle.bold),
              iconBg: context.color.primaryBlueLight,
              title: l10n.requestPayment,
              subtitle: tr.securedBeforeYouStartTheWork,
              onTap: () => guestGuard(context, ref, () => CreateAgreementRoute(type: .request).push(context)),
            ),
          ),
        ]),
      ),
      const Gap(10),
      Row(children: [
        Expanded(
          child: _Tile(
            dark: true,
            icon: PhosphorIcons.linkSimple(PhosphorIconsStyle.duotone),
            title: tr.paymentLink,
            subtitle: tr.forYourSiteAds,
            onTap: () => PaymentLinksRoute().push(context),
          ),
        ),
        const Gap(10),
        Expanded(
          child: _Tile(
            dark: false,
            icon: PhosphorIcons.gift(PhosphorIconsStyle.duotone),
            title: tr.referEarn,
            subtitle: tr.t1000PerFriend,
            onTap: () => ReferralsRoute().push(context),
          ),
        ),
      ]),
    ]);
  }
}

class _ActionCard extends StatelessWidget {
  const _ActionCard({required this.icon, required this.iconBg, required this.title, required this.subtitle, required this.onTap});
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
            ]),
          ),
        ),
      );
}

class _Tile extends StatelessWidget {
  const _Tile({required this.dark, required this.icon, required this.title, required this.subtitle, required this.onTap});
  final bool dark;
  final PhosphorIconData icon;
  final String title;
  final String subtitle;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) {
    final bg = dark ? context.color.secondary : context.color.primary;
    final fg = dark ? context.color.background : context.color.green1000;
    return Material(
      color: bg,
      borderRadius: BorderRadius.circular(16),
      child: InkWell(
        borderRadius: BorderRadius.circular(16),
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
          child: Row(children: [
            PhosphorIcon(icon, size: 22, color: dark ? context.color.primaryBlue : context.color.secondary),
            const Gap(10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: context.typo.titleSmall.copyWith(color: fg)),
                Text(subtitle, style: context.typo.bodySmall.copyWith(color: dark ? context.color.blue300 : context.color.green900, fontSize: 11)),
              ]),
            ),
          ]),
        ),
      ),
    );
  }
}
