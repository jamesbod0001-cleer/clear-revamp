import 'package:go_router/go_router.dart';
import 'package:cleer/ui/kyc/widgets/limit_gate.dart' show ensureWithinLimit;
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer_api/cleer_api.dart' show growthRepositoryProvider;
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/domain/providers/payment_link/payment_link_provider.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

/// PUBLIC buyer checkout — /p/:handle/:slug (works on web + deep link, like AcceptAgreementRoute).
/// Pay → createAgreementFromLink mutation creates an AWAITING_FUNDING agreement with the buyer as
/// sender, then hands off to the existing payment orchestrator. Buyers without an account are sent
/// to CreateAccountRoute(redirectTo: this location) first.
class PaymentLinkCheckoutScreen extends HookConsumerWidget {
  const PaymentLinkCheckoutScreen({super.key, required this.handle, required this.slug});
  final String handle;
  final String slug;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(publicPaymentLinkProvider(handle, slug));
    final buyerAmt = useTextEditingController();
    useListenable(buyerAmt);
    final fmt = NumberFormat('#,##0');

    return Scaffold(
      backgroundColor: const Color(0xFFF6F7F9),
      appBar: AppBar(title: Text('cleer.ng/p/$handle/$slug', style: context.typo.bodySmall), centerTitle: true),
      body: async.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, __) => const Center(child: Text('This link isn’t available')),
        data: (link) {
          if (link == null || !link.active) return const Center(child: Text('This link is no longer active'));
          final amount = link.amount ?? (double.tryParse(buyerAmt.text.replaceAll(',', '')) ?? 0);
          final ok = amount >= 100;
          return ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 32), children: [
            if (link.seller != null) ...[
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(color: context.color.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: context.color.outline)),
                child: Row(children: [
                  CircleAvatar(backgroundColor: context.color.grayComponent, child: Text(link.seller!.name.characters.first)),
                  const Gap(12),
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [Flexible(child: Text(link.seller!.business ?? link.seller!.name, style: context.typo.titleSmall)), if (link.seller!.verified) ...[const Gap(4), PhosphorIcon(PhosphorIcons.sealCheck(PhosphorIconsStyle.fill), size: 16, color: context.color.primary)]]),
                    Text('${link.seller!.completed} completed${link.seller!.trust != null ? ' · trust ${link.seller!.trust}' : ''}${link.seller!.verified ? ' · NIN verified' : ''}', style: context.typo.bodySmall),
                  ])),
                ]),
              ),
              const Gap(12),
            ],
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(color: context.color.white, borderRadius: BorderRadius.circular(20), border: Border.all(color: context.color.outline)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('You’re paying for', style: context.typo.bodySmall.copyWith(color: context.color.grey600)),
                const Gap(4),
                Text(link.title, style: context.typo.titleLarge),
                const Gap(8),
                if (link.amount != null)
                  Text('₦${fmt.format(link.amount)}', style: context.typo.headlineMedium.copyWith(color: context.color.secondary))
                else ...[
                  TextField(
                    controller: buyerAmt,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    style: context.typo.headlineSmall,
                    decoration: const InputDecoration(prefixText: '₦ ', hintText: 'Enter amount'),
                  ),
                  const Gap(6),
                  Text('Agree the price with the seller first. Minimum ₦100.', style: context.typo.bodySmall.copyWith(color: context.color.grey600)),
                ],
              ]),
            ),
            const Gap(16),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(color: context.color.successLight, borderRadius: BorderRadius.circular(20), border: Border.all(color: context.color.green200)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 10, children: [
                Row(children: [
                  PhosphorIcon(PhosphorIcons.shieldCheck(PhosphorIconsStyle.fill), color: context.color.green700, size: 18),
                  const Gap(6),
                  Text('How you’re protected', style: context.typo.titleSmall),
                ]),
                for (final t in const [
                  '1. You pay into Cleer escrow — not to the seller directly.',
                  '2. The seller ships and can see the money is secured.',
                  '3. Check it when it arrives. Release, or report a problem and get your money back.',
                ])
                  Text(t, style: context.typo.bodySmall.copyWith(color: context.color.green850)),
              ]),
            ),
            const Gap(20),
            FilledButton.icon(
              onPressed: ok
                  ? () async {
                      final here = GoRouterState.of(context).uri.toString();
                      if (ref.read(userProfileProvider).value == null) { CreateAccountRoute(redirectTo: here).go(context); return; }
                      if (!await ensureWithinLimit(context, ref, amount)) return;
                      try {
                        final id = await createAgreementFromLink(ref.read(growthRepositoryProvider), link.id, amount);
                        // Agreement details shows the existing "Pay into escrow" flow for AWAITING_FUNDING (buyer).
                        if (context.mounted) AgreementDetailsRoute(id: id).go(context);
                      } catch (e) {
                        if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(e))));
                      }
                    }
                  : null,
              icon: PhosphorIcon(PhosphorIcons.lockSimple(PhosphorIconsStyle.bold)),
              label: Text(ok ? 'Pay ₦${fmt.format(amount * 1.02)} into escrow' : 'Enter an amount to pay'),
            ),
            const Gap(8),
            Center(child: Text('Card · Bank transfer · USSD · OPay — powered by Flutterwave', style: context.typo.bodySmall.copyWith(color: context.color.grey500))),
          ]);
        },
      ),
    );
  }
}
