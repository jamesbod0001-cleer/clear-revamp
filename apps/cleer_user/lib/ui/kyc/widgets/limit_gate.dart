import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer_core/models/v5/v5_models.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/widgets/bottom_sheets/custom_bottom_sheet.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

final _n = NumberFormat('#,##0');
String naira(num v) => '₦${_n.format(v)}';

/// Call before create / accept / fund. Returns true if the amount fits the account limit;
/// otherwise shows the upgrade sheet and returns false. The server enforces the same rule.
Future<bool> ensureWithinLimit(BuildContext context, WidgetRef ref, double amount) async {
  final limit = await ref.refresh(accountLimitProvider.future).catchError((_) => const AccountLimit(tier: KycTier.phone, limit: 10000, used: 0, remaining: 10000));
  if (limit.allows(amount)) return true;
  if (!context.mounted) return false;
  await CustomBottomSheet.show(context: context, child: LimitReachedSheet(limit: limit, amount: amount));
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
      PhosphorIcon(PhosphorIcons.identificationCard(PhosphorIconsStyle.duotone), size: 36, color: context.color.secondary),
      const Gap(12),
      Text(next == KycTier.nin ? 'Verify your NIN to continue' : next == KycTier.business ? 'Verify your business to continue' : 'Account limit reached', style: context.typo.titleLarge),
      const Gap(8),
      Text(
        '${naira(amount)} is more than your remaining ${naira(limit.remaining)}. '
        '${limit.tier == KycTier.phone ? 'Unverified accounts can transact up to ₦10,000 in total.' : 'Your account limit is ${naira(limit.limit)}.'}'
        '${next != null ? ' Verifying raises it to ${naira(limit.nextLimit ?? 0)}.' : ''}',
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
            child: Text(next == KycTier.nin ? 'Verify NIN · 2 minutes' : 'Verify business'),
          ),
        ),
      TextButton(onPressed: () => Navigator.of(context).pop(), child: const Text('Not now')),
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
                Expanded(child: Text(TierSpec.all[l.tier.index].title, style: context.typo.titleSmall)),
                Text('${naira(l.used)} of ${naira(l.limit)}', style: context.typo.bodySmall.copyWith(color: context.color.grey800)),
              ]),
              const Gap(10),
              ClipRRect(borderRadius: BorderRadius.circular(4), child: LinearProgressIndicator(value: l.usedFraction, minHeight: 6, color: context.color.secondary, backgroundColor: context.color.grayComponent)),
              if (l.nextTier != null) ...[
                const Gap(10),
                Text(l.nextTier == KycTier.nin ? 'Verify your NIN to raise your limit to ₦1,000,000 →' : 'Add your CAC business to raise it to ₦20,000,000 →',
                    style: context.typo.bodySmall.copyWith(color: context.color.secondary, fontWeight: FontWeight.w600)),
              ],
            ]),
          ),
        ),
      ),
    );
  }
}
