import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/delivery/widgets/delivery_sheets.dart';
import 'package:cleer/ui/kyc/widgets/limit_gate.dart';
import 'package:cleer/ui/preview/guest_gate.dart';
import 'package:cleer_api/cleer_api.dart';
import 'package:cleer_core/models/v5/v5_models.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

/// Route: PublicStorefrontRoute (/s/:handle) — public, like /a/:shortCode. "Buy safely" creates an escrow agreement.
class PublicStorefrontScreen extends ConsumerWidget {
  const PublicStorefrontScreen({super.key, required this.handle});
  final String handle;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(publicStorefrontProvider(handle));
    return Scaffold(
      backgroundColor: AppColors.surfaceMuted,
      appBar: AppBar(backgroundColor: AppColors.surfaceMuted, title: Text(async.value?.name ?? tr.storefront)),
      body: async.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text(failureText(e))),
        data: (s) {
          if (s == null || !s.isLive) {
            return Center(child: Padding(padding: const EdgeInsets.all(32), child: Text(s == null ? tr.thisStorefrontDoesnTExist : tr.thisStorefrontIsNotTakingOrders, textAlign: TextAlign.center)));
          }
          return ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
            Row(children: [
              PhosphorIcon(PhosphorIcons.sealCheck(PhosphorIconsStyle.fill), color: context.color.primary),
              const Gap(6),
              Text(s.isRegisteredBusiness ? tr.verifiedRegisteredBusiness : tr.verifiedSeller, style: context.typo.labelLarge),
            ]),
            if (s.bio != null) ...[const Gap(8), Text(s.bio!, style: context.typo.bodyMedium)],
            if (s.city != null) Text(s.city!, style: context.typo.bodySmall),
            const Gap(12),
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: context.color.white, borderRadius: BorderRadius.circular(14), border: Border.all(color: context.color.outline)),
              child: Text(tr.yourMoneyIsHeldByCleer, style: context.typo.bodySmall),
            ),
            const Gap(16),
            for (final l in s.listings) _ListingCard(l: l),
            if (s.listings.isEmpty) Text(tr.noListingsYet),
          ]);
        },
      ),
    );
  }
}

class _ListingCard extends ConsumerWidget {
  const _ListingCard({required this.l});
  final StoreListing l;
  @override
  Widget build(BuildContext context, WidgetRef ref) => Card(
        margin: const EdgeInsets.only(bottom: 12),
        shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: context.color.outline)),
        child: Padding(
          padding: const EdgeInsets.all(12),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            if (l.photoKeys.isNotEmpty) ProofThumbs(keys: l.photoKeys),
            const Gap(8),
            Text(l.title, style: context.typo.titleMedium),
            if (l.description != null) Text(l.description!, style: context.typo.bodySmall),
            const Gap(8),
            Row(children: [
              Text(naira(l.price), style: context.typo.titleLarge),
              const Spacer(),
              FilledButton(
                onPressed: l.stock == 0 ? null : () => guestGuard(context, ref, () async {
                  if (!await ensureWithinLimit(context, ref, l.price)) return;
                  final r = await ref.read(storefrontRepositoryProvider).action('buyListing', {'listingId': l.id});
                  r.fold((a) { if (context.mounted) AgreementDetailsRoute(id: a['id'] as String).go(context); },
                      (f) { if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(f)))); });
                }),
                child: Text(l.stock == 0 ? tr.soldOut : tr.buySafely),
              ),
            ]),
          ]),
        ),
      );
}
