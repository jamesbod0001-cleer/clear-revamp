import 'package:cleer/domain/providers/wallet/wallet_provider.dart';
import 'package:cleer/ui/preview/guest_gate.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

/// ⚠ GATED: ship WalletComingSoonScreen (below) until the CBN licence is in place.
/// Keep kWalletEnabled = false; WalletRoute should build WalletComingSoonScreen.
/// Route: WalletRoute (/profile/wallet). Also add "Cleer Wallet" as the first
/// method in the payment-method sheet (label FASTEST) → wallet.payAgreement(id).
const kWalletEnabled = false;

class WalletComingSoonScreen extends StatelessWidget {
  const WalletComingSoonScreen({super.key, this.onNotifyMe});
  final VoidCallback? onNotifyMe; // TODO: subscribe to 'wallet_launch' topic

  @override
  Widget build(BuildContext context) => Scaffold(
        backgroundColor: const Color(0xFFF6F7F9),
        appBar: AppBar(title: const Text('Cleer Wallet'), backgroundColor: const Color(0xFFF6F7F9)),
        body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(color: context.color.secondary, borderRadius: BorderRadius.circular(22)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('COMING SOON', style: context.typo.bodySmall.copyWith(color: const Color(0xFFEBDBC7), letterSpacing: 1, fontWeight: FontWeight.w600)),
              const Gap(10),
              Text('Keep released money in Cleer and pay your next seller in one tap.', style: context.typo.titleLarge.copyWith(color: Colors.white)),
              const Gap(8),
              Text('We’re finalising the licence that lets us hold balances safely. Until then, released funds go straight to your payout bank.',
                  style: context.typo.bodySmall.copyWith(color: context.color.blue200)),
            ]),
          ),
          const Gap(16),
          FilledButton.icon(
            style: FilledButton.styleFrom(backgroundColor: context.color.secondary, foregroundColor: Colors.white),
            onPressed: onNotifyMe,
            icon: PhosphorIcon(PhosphorIcons.bellRinging(PhosphorIconsStyle.bold)),
            label: const Text('Notify me when it launches'),
          ),
        ]),
      );
}

class WalletScreen extends ConsumerWidget {
  const WalletScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(walletProvider);
    final n = NumberFormat('#,##0');
    return Scaffold(
      backgroundColor: const Color(0xFFF6F7F9),
      appBar: AppBar(title: const Text('Cleer Wallet'), backgroundColor: const Color(0xFFF6F7F9)),
      body: async.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, __) => const Center(child: Text('Couldn’t load your wallet')),
        data: (w) => ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(color: context.color.secondary, borderRadius: BorderRadius.circular(22)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Available balance', style: context.typo.bodySmall.copyWith(color: context.color.blue300)),
              const Gap(6),
              Text('₦${n.format(w.balance)}', style: context.typo.headlineLarge.copyWith(color: context.color.background)),
              const Gap(14),
              Row(children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: w.balance <= 0 ? null : () => guestGuard(context, ref, () => ref.read(walletProvider.notifier).withdraw()),
                    icon: PhosphorIcon(PhosphorIcons.arrowUpRight(PhosphorIconsStyle.bold)),
                    label: const Text('Withdraw'),
                  ),
                ),
                const Gap(8),
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(foregroundColor: Colors.white, side: BorderSide(color: Colors.white.withValues(alpha: .3))),
                    onPressed: () {/* TODO: show virtual account number for top-up */},
                    icon: PhosphorIcon(PhosphorIcons.plus(PhosphorIconsStyle.bold)),
                    label: const Text('Add money'),
                  ),
                ),
              ]),
              const Gap(10),
              Text('Instant withdrawal to your payout bank · free', style: context.typo.bodySmall.copyWith(color: context.color.blue400, fontSize: 11)),
            ]),
          ),
          const Gap(12),
          Material(
            color: context.color.white,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: context.color.outline)),
            child: SwitchListTile.adaptive(
              value: w.keepReleased,
              onChanged: (v) => ref.read(walletProvider.notifier).setKeepReleased(v),
              title: const Text('Keep released money in wallet'),
              subtitle: const Text('Pay your next seller in one tap'),
            ),
          ),
          const Gap(20),
          Text('History', style: context.typo.titleMedium),
          const Gap(12),
          Material(
            color: context.color.white,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: context.color.outline)),
            child: Column(children: [
              for (final t in w.history)
                ListTile(
                  leading: CircleAvatar(
                    backgroundColor: t.amount > 0 ? context.color.successLight : context.color.grayComponent,
                    child: PhosphorIcon(t.amount > 0 ? PhosphorIcons.arrowDownLeft(PhosphorIconsStyle.bold) : PhosphorIcons.arrowUpRight(PhosphorIconsStyle.bold),
                        size: 18, color: t.amount > 0 ? context.color.success : context.color.grey800),
                  ),
                  title: Text(t.title),
                  subtitle: Text(t.meta),
                  trailing: Text('${t.amount > 0 ? '+' : '−'}₦${n.format(t.amount.abs())}',
                      style: context.typo.titleSmall.copyWith(color: t.amount > 0 ? context.color.success : context.color.grey1000)),
                ),
            ]),
          ),
        ]),
      ),
    );
  }
}
