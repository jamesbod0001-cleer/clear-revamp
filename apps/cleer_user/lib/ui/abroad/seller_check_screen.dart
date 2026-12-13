import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/providers/guest/sample_xtra.dart';
import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/common/flow_page.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/trust/trust_band_ui.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';

/// "Check the seller": the seller's public Cleer record before paying (the lookupRecipient answer): identity, a
/// registered business, where payouts can go, finished deals, stars and disputes lost. Opened from "Who are you
/// paying?" in Send funds once the number is found on Cleer.
class SellerCheckScreen extends HookConsumerWidget {
  const SellerCheckScreen({super.key, required this.record});
  final Map<String, dynamic> record;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final guest = ref.watch(guestModeProvider);
    final requested = useState(false);
    final name = '${record['name'] ?? ''}'.trim();
    final initials = name.split(RegExp(r'\s+')).where((w) => w.isNotEmpty).take(2).map((w) => w[0].toUpperCase()).join();
    final score = (record['trustScore'] as num?)?.toInt();
    final deals = (record['completedCount'] as num?)?.toInt() ?? 0;
    final lost = (record['lostDisputes'] as num?)?.toInt() ?? 0;
    final verified = record['verified'] == true;
    final business = record['business'] == true;
    final rating = (record['rating'] as num?)?.toDouble();
    final since = DateTime.tryParse('${record['memberSince']}');

    Widget check(IconData icon, String title, String sub, {bool ok = true}) => Padding(
          padding: const EdgeInsets.only(top: 10),
          child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
            PhosphorIcon(icon, size: 20, color: ok ? AppColors.success : AppColors.amberStrong),
            const Gap(10),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: context.typo.bodyMedium.copyWith(fontWeight: FontWeight.w600, color: AppColors.grey1000)),
                Text(sub, style: context.typo.bodySmall.copyWith(color: AppColors.grey700, height: 1.35)),
              ]),
            ),
          ]),
        );

    return FlowPage(
      title: tr.xtraSellerCheckTitle,
      primaryKey: const Key('seller-check-continue'),
      primaryLabel: tr.xtraSellerCheckContinue,
      onPrimary: () => Navigator.of(context).pop(true),
      children: [
        KitCard(
          child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            Row(children: [
              CircleAvatar(radius: 22, backgroundColor: AppColors.brandTint, child: Text(initials, style: context.typo.titleSmall.copyWith(color: AppColors.brandDeep))),
              const Gap(12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(name, style: context.typo.titleSmall.copyWith(color: AppColors.grey1000)),
                  if (since != null) Text(tr.xtraSellerSince(DateFormat.yMMMM().format(since)), style: context.typo.bodySmall.copyWith(color: AppColors.grey700)),
                ]),
              ),
              TrustBandPill(score: score, hasHistory: deals > 0 || lost > 0),
            ]),
            const Divider(height: 22, color: AppColors.surfaceSoft),
            verified
                ? check(PhosphorIconsFill.identificationCard, tr.xtraSellerIdOk, tr.xtraSellerIdOkSub)
                : check(PhosphorIconsFill.warningCircle, tr.xtraSellerIdNo, tr.xtraSellerIdNoSub, ok: false),
            if (business) check(PhosphorIconsFill.buildings, tr.xtraSellerBusiness, tr.xtraSellerBusinessSub),
            if (verified) check(PhosphorIconsFill.lockKey, tr.xtraSellerPayoutLocked, tr.xtraSellerPayoutLockedSub),
            check(
              PhosphorIconsFill.handshake,
              rating == null ? tr.xtraSellerDeals(deals) : tr.xtraSellerDealsRated(deals, rating.toStringAsFixed(1)),
              tr.xtraSellerDisputesLost(lost),
              ok: lost == 0,
            ),
          ]),
        ),
        // Needs backend: a live proof photo with today's code, taken inside Cleer. Shown in preview only until it is built.
        if (guest) ...[
          const Gap(12),
          KitCard(
            key: const Key('seller-proof-photo'),
            child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Text(tr.xtraSellerProofTitle, style: context.typo.titleSmall.copyWith(color: AppColors.grey1000)),
              const Gap(4),
              Text(tr.xtraSellerProofBody(XtraSample.proofCode), style: context.typo.bodySmall.copyWith(color: AppColors.grey700, height: 1.4)),
              const Gap(10),
              OutlinedButton(
                onPressed: requested.value ? null : () => requested.value = true,
                child: Text(requested.value ? tr.xtraSellerProofRequested : tr.xtraSellerProofRequest),
              ),
            ]),
          ),
        ],
        const Gap(12),
        KitBanner(tone: KitTone.warn, icon: PhosphorIconsDuotone.warning, text: tr.xtraSellerNeverOutside),
      ],
    );
  }
}
