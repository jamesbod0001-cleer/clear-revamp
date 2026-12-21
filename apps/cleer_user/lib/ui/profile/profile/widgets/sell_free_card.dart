import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';

/// "Selling on Cleer is free" (CEO, 20 Dec 2026): the three seller promises and the selling tools as one free
/// package. Folded until tapped so the Profile stays short.
class SellFreeCard extends HookWidget {
  const SellFreeCard({super.key});

  @override
  Widget build(BuildContext context) {
    final c = context.color;
    final open = useState(false);
    final promises = [
      (PhosphorIconsFill.lightning, tr.sellFreePaidFast),
      (PhosphorIconsFill.shieldCheck, tr.sellFreeNoFakeAlerts),
      (PhosphorIconsFill.handCoins, tr.sellFreeBuyerPays),
    ];
    final tools = [tr.sellFreeToolShop, tr.sellFreeToolAva, tr.sellFreeToolEdit, tr.sellFreeToolStatus, tr.sellFreeToolBadge];
    Widget row(PhosphorIconData i, String text) => Padding(
      padding: const EdgeInsets.only(top: 10),
      child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
        PhosphorIcon(i, size: 18, color: AppColors.secondary),
        const Gap(10),
        Expanded(child: Text(text, style: context.typo.bodySmall.copyWith(color: c.grey800, height: 1.4))),
      ]),
    );
    return Material(
      key: const ValueKey('profile-sell-free'),
      color: c.white,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: c.outline)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: () => open.value = !open.value,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(tr.sellFreeTitle, style: context.typo.bodyMedium.copyWith(fontWeight: FontWeight.w600)),
                const Gap(2),
                Text(tr.sellFreeSub, style: context.typo.bodySmall.copyWith(color: c.grey600, height: 1.35)),
              ])),
              PhosphorIcon(open.value ? PhosphorIconsBold.caretUp : PhosphorIconsBold.caretDown, size: 16, color: c.grey600),
            ]),
            if (open.value) ...[
              for (final p in promises) row(p.$1, p.$2),
              const Gap(14),
              Text(tr.sellFreeToolsTitle, style: context.typo.labelMedium.copyWith(fontWeight: FontWeight.w600)),
              for (final t in tools) row(PhosphorIconsBold.check, t),
            ],
          ]),
        ),
      ),
    );
  }
}
