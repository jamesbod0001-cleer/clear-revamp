import 'package:cleer/domain/policies/limit_overage.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/common/flow_page.dart';
import 'package:cleer/ui/core/format/naira.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/core/widgets/share_text.dart';
import 'package:cleer_core/models/v5/v5_models.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:hooks_riverpod/legacy.dart';

/// The seller chose "accept anyway" on Edge-Limit-Mid for this deal (by its short code): the acceptance asks the server
/// for it (acceptOverLimit). The server works out the part over itself and may still refuse.
final acceptOverLimitProvider = StateProvider.family<bool, String>((ref, shortCode) => false);

/// For the seller accepting a deal: true when the item price fits their account limit, or when they chose to accept
/// anyway (then [acceptOverLimitProvider] is set for [dealCode]). Otherwise Edge-Limit-Mid opens (what is over, and how
/// to raise the limit, split the deal or accept anyway) and this returns false. The server enforces the same limit.
Future<bool> ensureSellerWithinLimit(BuildContext context, WidgetRef ref, double amount, {String? dealCode, bool staged = false}) async {
  late AccountLimit limit;
  try {
    limit = await ref.refresh(accountLimitProvider.future);
  } catch (_) {
    if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr.limitCheckFailed)));
    return false;
  }
  if (dealCode != null) ref.read(acceptOverLimitProvider(dealCode).notifier).state = false;
  if (limit.allows(amount)) return true;
  if (!context.mounted) return false;
  final anyway = await Navigator.of(context).push(MaterialPageRoute<bool>(
      builder: (_) => LimitMidScreen(limit: limit, amount: amount, dealCode: dealCode, canAcceptAnyway: dealCode != null && !staged)));
  if (anyway != true || dealCode == null) return false;
  ref.read(acceptOverLimitProvider(dealCode).notifier).state = true;
  return true;
}

/// Edge-Limit-Mid: a deal the seller is accepting would take them over their account limit. Shows the limit, what
/// is used, the deal and the part over, and what works: raise the limit, ask the buyer to split it into a deal that
/// fits now and one for later, or accept anyway. Accepting anyway holds the WHOLE payout (the payout engine pays a deal
/// in one transfer) until the part over fits within a day's limit; this screen says exactly that.
class LimitMidScreen extends StatelessWidget {
  const LimitMidScreen({super.key, required this.limit, required this.amount, this.dealCode, this.canAcceptAnyway = false});
  final AccountLimit limit;
  final double amount;
  final String? dealCode;

  /// Whether this acceptance may go ahead over the limit (one payout, not stages). Choosing it pops `true`.
  final bool canAcceptAnyway;

  @override
  Widget build(BuildContext context) {
    final o = limitOverage(limit, amount);
    final anyway = canAcceptAnyway && canAcceptOverLimit(limit, o, staged: false);
    void acceptAnyway() => Navigator.of(context).pop(true);
    final next = limit.nextTier;
    final raiseTitle = switch (next) { KycTier.nin => tr.buy2LimitVerifyNin, KycTier.business => tr.buy2LimitAddCac, _ => tr.buy2LimitTopTier };
    final raiseSub = next == null ? tr.buy2LimitTopTierSub : tr.buy2LimitRaisesTo(naira(limit.nextLimit ?? 0));

    void raise() => switch (next) {
          KycTier.nin => VerifyIdentityRoute().push<void>(context),
          KycTier.business => BusinessVerificationRoute().push<void>(context),
          _ => HelpSupportRoute().push<void>(context),
        };

    Future<void> split() => shareText(context, tr.buy2LimitSplitShare(dealCode ?? '', naira(o.fits), naira(o.overBy)));

    return FlowPage(
      title: tr.buy2LimitMidTitle,
      listenText: '${tr.buy2LimitHeading}. ${tr.buy2LimitSub(naira(limit.remaining), naira(o.amount))}',
      primaryKey: const Key('limit-mid-raise'),
      primaryLabel: next == null ? tr.contactSupport : tr.buy2LimitRaise,
      onPrimary: raise,
      secondaryLabel: o.canSplit ? tr.buy2LimitSplit : tr.notNow,
      onSecondary: o.canSplit ? split : () => Navigator.of(context).maybePop(),
      children: [
        Row(children: [
          if (dealCode != null) ...[KitPill('#$dealCode', tone: KitTone.neutral), const Gap(6)],
          KitPill(tr.buy2LimitYoureSeller, tone: KitTone.neutral),
        ]),
        const Gap(12),
        FlowHeading(tr.buy2LimitHeading, sub: tr.buy2LimitSub(naira(limit.remaining), naira(o.amount))),
        KitCard(
          child: Column(children: [
            FlowRow(tr.buy2LimitYours, naira(limit.limit)),
            FlowRow(tr.buy2LimitUsed, naira(limit.used)),
            FlowRow(tr.buy2LimitThisDeal, naira(o.amount)),
            const Divider(height: 16),
            FlowRow(tr.buy2LimitOverBy, naira(o.overBy), strong: true, valueColor: AppColors.error),
          ]),
        ),
        const Gap(10),
        KitNote(text: tr.buy2LimitLifetime),
        const Gap(16),
        Text(tr.buy2LimitOptions, style: context.typo.titleSmall.copyWith(fontWeight: FontWeight.w600, color: AppColors.grey1000)),
        const Gap(8),
        _Option(key: const Key('limit-mid-option-raise'), n: 1, title: raiseTitle, sub: raiseSub, onTap: raise),
        if (o.canSplit) ...[
          const Gap(8),
          _Option(key: const Key('limit-mid-option-split'), n: 2, title: tr.buy2LimitSplit, sub: tr.buy2LimitSplitSub(naira(o.fits), naira(o.overBy)), onTap: split),
        ],
        if (anyway) ...[
          const Gap(8),
          _Option(key: const Key('limit-mid-option-anyway'), n: o.canSplit ? 3 : 2, title: tr.buy2LimitAnyway,
              sub: tr.buy2LimitAnywaySub(naira(o.overBy), naira(o.amount)), onTap: acceptAnyway),
        ],
      ],
    );
  }
}

class _Option extends StatelessWidget {
  const _Option({super.key, required this.n, required this.title, required this.sub, required this.onTap});
  final int n;
  final String title, sub;
  final VoidCallback onTap;

  @override
  Widget build(BuildContext context) => KitCard(
        onTap: onTap,
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Container(
            width: 26,
            height: 26,
            decoration: const BoxDecoration(color: AppColors.brandTint, shape: BoxShape.circle),
            child: Center(child: Text('$n', style: context.typo.labelLarge.copyWith(fontWeight: FontWeight.w700, color: AppColors.brandDeep))),
          ),
          const Gap(10),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: context.typo.bodyMedium.copyWith(fontWeight: FontWeight.w600, color: AppColors.grey1000)),
              Text(sub, style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
            ]),
          ),
          const PhosphorIcon(PhosphorIconsBold.caretRight, size: 12, color: AppColors.grey300),
        ]),
      );
}
