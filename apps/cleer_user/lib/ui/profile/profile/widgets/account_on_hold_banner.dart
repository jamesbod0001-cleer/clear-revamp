import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';

/// Prototype v2 · Profile and Home: the account is locked to protect it (a payout bank change from a new phone), so
/// payouts are paused. Shown only while the server says the account is locked (securityLockProvider).
class AccountOnHoldBanner extends StatelessWidget {
  const AccountOnHoldBanner({super.key, required this.onTap});
  final VoidCallback onTap;
  @override
  Widget build(BuildContext context) {
    final c = context.color;
    return Material(
      key: const ValueKey('account-on-hold'),
      color: c.errorLight,
      shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: const BorderSide(color: AppColors.redBorder)),
      clipBehavior: Clip.antiAlias,
      child: InkWell(
        onTap: onTap,
        child: Padding(
          padding: const EdgeInsets.all(14),
          child: Row(children: [
            Container(
              width: 38,
              height: 38,
              decoration: BoxDecoration(color: c.white, borderRadius: BorderRadius.circular(12)),
              child: Center(child: PhosphorIcon(PhosphorIconsFill.lockKey, size: 18, color: c.error)),
            ),
            const Gap(12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(tr.pfxHoldTitle, style: context.typo.titleSmall.copyWith(color: c.error)),
                const Gap(2),
                Text(tr.pfxHoldBody, style: context.typo.bodySmall.copyWith(color: c.grey800, height: 1.4)),
              ]),
            ),
            PhosphorIcon(PhosphorIconsBold.caretRight, size: 14, color: c.error),
          ]),
        ),
      ),
    );
  }
}
