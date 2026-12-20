import 'package:cleer_core/config/cleer_rules.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer_core/models/v5/v5_models.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/widgets/bottom_sheets/custom_bottom_sheet.dart';
import 'package:flutter/material.dart';
import 'package:cleer/ui/kyc/kyc_text.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';

final _n = NumberFormat('#,##0');
String naira(num v) => '₦${_n.format(v)}';

/// Call before create / accept / fund. Returns true if the amount fits the account limit;
/// otherwise shows the upgrade sheet and returns false. The server enforces the same rule.
Future<bool> ensureWithinLimit(BuildContext context, WidgetRef ref, double amount) async {
  late AccountLimit limit;
  try {
    limit = await ref.refresh(accountLimitProvider.future);
  } catch (_) {
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr.limitCheckFailed)));
    return false;
  }
  if (limit.allows(amount)) return true;
  if (!context.mounted) return false;
  await CustomBottomSheet.show(context: context, scrollable: true, child: LimitReachedSheet(limit: limit, amount: amount));
  return false;
}

class LimitReachedSheet extends StatelessWidget {
  const LimitReachedSheet({super.key, required this.limit, required this.amount});
  final AccountLimit limit;
  final double amount;

  @override
  Widget build(BuildContext context) {
    final next = limit.nextTier;
    return Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
      PhosphorIcon(PhosphorIconsDuotone.identificationCard, size: 36, color: context.color.secondary),
      const Gap(12),
      Text(
        limit.idRequired ? tr.verifyIdToStart : next == KycTier.nin ? tr.verifyYourNinToContinue : next == KycTier.business ? tr.verifyYourBusinessToContinue : tr.accountLimitReached,
        key: const Key('limit-sheet-title'),
        style: context.typo.titleLarge,
      ),
      const Gap(8),
      Text(
        // No allowance was used up: the account has simply not been verified yet, so no amounts are compared.
        limit.idRequired
            ? '${tr.verifyIdToStartBody} ${tr.verifyIdToStartAllows(naira(limit.nextLimit ?? 0))}'
            : tr.isMoreThanYourRemaining('${naira(amount)}', '${naira(limit.remaining)}') +
                '${limit.tier == KycTier.phone ? tr.unverifiedAccountsBelow(naira(limit.limit)) : tr.yourAccountLimitIs('${naira(limit.limit)}')}' +
                '${next != null ? tr.verifyingRaisesItTo('${naira(limit.nextLimit ?? 0)}') : ''}',
        key: const Key('limit-sheet-body'),
        style: context.typo.bodyMedium.copyWith(color: context.color.grey800),
      ),
      const Gap(20),
      if (next != null)
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            onPressed: () {
              Navigator.of(context).pop();
              next == KycTier.nin ? VerifyIdentityRoute().push(context) : BusinessVerificationRoute().push(context);
            },
            child: Text(next == KycTier.nin ? tr.verifyNin2Minutes : tr.verifyBusiness),
          ),
        )
      else
        SizedBox(
          width: double.infinity,
          child: FilledButton(
            onPressed: () {
              Navigator.of(context).pop();
              HelpSupportRoute().push(context);
            },
            child: Text(tr.contactSupport),
          ),
        ),
      TextButton(onPressed: () => Navigator.of(context).pop(), child: Text(tr.notNow)),
      const Gap(8),
    ]);
  }
}

/// Compact card for Home / Profile: tier, used vs limit, upgrade CTA.
class AccountLimitCard extends ConsumerWidget {
  const AccountLimitCard({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(accountLimitProvider);
    return async.maybeWhen(
      orElse: () => const SizedBox.shrink(),
      data: (l) => Material(
        color: context.color.white,
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: context.color.outline)),
        child: InkWell(
          borderRadius: BorderRadius.circular(18),
          onTap: () => l.tier == KycTier.business ? null : (l.tier == KycTier.phone ? VerifyIdentityRoute().push(context) : BusinessVerificationRoute().push(context)),
          child: Padding(
            padding: const EdgeInsets.all(16),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                Expanded(child: Text(tierTitle(l.tier), style: context.typo.titleSmall)),
                if (!l.idRequired) Text(tr.limitUsedOf(naira(l.used), naira(l.limit)), style: context.typo.bodySmall.copyWith(color: context.color.grey800)),
              ]),
              const Gap(10),
              ClipRRect(borderRadius: BorderRadius.circular(4), child: LinearProgressIndicator(value: l.usedFraction, minHeight: 6, color: AppColors.brandDeep, backgroundColor: context.color.grayComponent)),
              if (l.nextTier != null) ...[
                const Gap(10),
                Text(l.idRequired ? tr.verifyIdToStart : l.nextTier == KycTier.nin ? tr.verifyYourNinToRaiseYour(naira(CleerRules.limitId)) : tr.addYourCacBusinessToRaise(naira(CleerRules.limitBusiness)),
                    style: context.typo.bodySmall.copyWith(color: context.color.secondary, fontWeight: FontWeight.w600)),
              ],
            ]),
          ),
        ),
      ),
    );
  }
}
