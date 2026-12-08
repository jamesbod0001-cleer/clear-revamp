import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/domain/providers/payout_destination/payout_destination_provider.dart';
import 'package:cleer/domain/providers/wallet/wallet_provider.dart';
import 'package:cleer/ui/preview/guest_gate.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer/ui/common/proto_page.dart';
import 'package:cleer/ui/business/tools/proto_kit.dart' show pt, w6;

/// ⚠ GATED: ship WalletComingSoonScreen (below) until the CBN licence is in place.
/// Keep kWalletEnabled = false; WalletRoute should build WalletComingSoonScreen.
/// Route: WalletRoute (/profile/wallet). Also add "Cleer Wallet" as the first
/// method in the payment-method sheet (label FASTEST) → wallet.payAgreement(id).
const kWalletEnabled = false;

final _walletWaitlist = FutureProvider.autoDispose<bool>((ref) {
  final guest = ref.watch(guestModeProvider);
  final userId = ref.watch(userProfileProvider.select((profile) => profile.value?.id));
  if (guest || userId == null) return Future.value(false);
  return ref.read(walletProvider.notifier).waitlistStatus();
});

class WalletComingSoonScreen extends HookConsumerWidget {
  const WalletComingSoonScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final status = ref.watch(_walletWaitlist);
    final saving = useState(false);
    final banks = ref.watch(guestModeProvider) ? null : ref.watch(userPayoutDestinationsProvider).value;
    // The account released money goes to: the newest one, the same as Profile and the backend use.
    final bank = banks == null ? null : latestPayoutDestination(banks);
    final joined = status.value == true;
    Future<void> notify() async {
      if (status.hasError) {
        ref.invalidate(_walletWaitlist);
        return;
      }
      if (saving.value) return;
      saving.value = true;
      try {
        await ref.read(walletProvider.notifier).joinWaitlist();
        if (context.mounted) ref.invalidate(_walletWaitlist);
      } catch (_) {
        if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(tr.couldnTLoadYourWallet)));
      } finally {
        if (context.mounted) saving.value = false;
      }
    }

    final bankLine = bank == null
        ? tr.noPayoutBankSelected
        : tr.walletPayoutBankLine(bank.bankName, bank.accountNumber.length > 4 ? bank.accountNumber.substring(bank.accountNumber.length - 4) : bank.accountNumber);
    return ProtoPage(
      title: tr.cleerWallet,
      subtitle: tr.comingSoonTitle,
      children: [
        Container(
          key: const ValueKey('wallet-hero'),
          padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 22),
          decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(22), border: Border.all(color: AppColors.border)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Container(
              padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
              decoration: BoxDecoration(color: AppColors.amberTint, borderRadius: BorderRadius.circular(20)),
              child: Row(mainAxisSize: MainAxisSize.min, children: [
                const PhosphorIcon(PhosphorIconsFill.clock, size: 11, color: AppColors.amberText),
                const SizedBox(width: 5),
                Text(tr.walletComingSoonTag, style: pt(11, w: w6, c: AppColors.amberText, ls: .08)),
              ]),
            ),
            const SizedBox(height: 12),
            Text(tr.walletHeadline, style: pt(24, w: w6, c: AppColors.secondary, ls: -.02, h: 1.2)),
            const SizedBox(height: 12),
            Text(tr.walletLicenceNote, style: pt(13, c: AppColors.grey700, h: 1.5)),
          ]),
        ),
        ProtoCard(
          padding: EdgeInsets.zero,
          child: Column(children: [
            for (final (i, w) in [
              (PhosphorIconsDuotone.lightning, tr.walletPerkPayTitle, tr.walletPerkPayBody),
              (PhosphorIconsDuotone.arrowDownLeft, tr.walletPerkLandTitle, tr.walletPerkLandBody),
              (PhosphorIconsDuotone.bank, tr.walletPerkWithdrawTitle, tr.walletPerkWithdrawBody),
            ].indexed)
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                decoration: BoxDecoration(border: i == 0 ? null : const Border(top: BorderSide(color: PP.hair))),
                child: Row(children: [
                  Container(width: 38, height: 38, decoration: BoxDecoration(color: PP.greenBg, borderRadius: BorderRadius.circular(12)), child: Center(child: PhosphorIcon(w.$1, size: 18, color: PP.greenDark))),
                  const SizedBox(width: 12),
                  Expanded(
                    child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                      Text(w.$2, style: pt(14, w: w6, c: PP.ink)),
                      const SizedBox(height: 1),
                      Text(w.$3, style: pt(12, c: PP.grey)),
                    ]),
                  ),
                ]),
              ),
          ]),
        ),
        ProtoButton(
          joined ? tr.walletNotifiedAtLaunch : (status.hasError ? tr.tryAgain : tr.walletNotifyMe),
          icon: joined ? PhosphorIconsFill.checkCircle : PhosphorIconsBold.bellRinging,
          // A second choice on this page (nothing to pay or confirm here), so it is outlined.
          bg: joined ? PP.greenBg : Colors.white,
          fg: joined ? PP.greenDark : AppColors.secondary,
          border: joined ? null : AppColors.secondary,
          onTap: status.isLoading || saving.value || joined ? null : () => guestGuard(context, ref, notify),
        ),
        Text(bankLine, textAlign: TextAlign.center, style: pt(12, c: PP.grey2)),
      ],
    );
  }
}


class WalletScreen extends ConsumerWidget {
  const WalletScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(walletProvider);
    final n = NumberFormat('#,##0');
    return Scaffold(
      backgroundColor: AppColors.surfaceMuted,
      appBar: AppBar(title: Text(tr.cleerWallet), backgroundColor: AppColors.surfaceMuted),
      body: async.when(
        loading: () => const Center(child: CircularProgressIndicator(color: AppColors.brandDeep)),
        error: (_, __) => Center(child: Text(tr.couldnTLoadYourWallet)),
        data: (w) => ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(color: Colors.white, borderRadius: BorderRadius.circular(22), border: Border.all(color: AppColors.border)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(tr.availableBalance, style: context.typo.bodySmall.copyWith(color: context.color.grey700)),
              const Gap(6),
              Text('₦${n.format(w.balance)}', style: context.typo.headlineLarge.copyWith(color: context.color.secondary)),
              const Gap(14),
              Row(children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: w.balance <= 0 ? null : () => guestGuard(context, ref, () => ref.read(walletProvider.notifier).withdraw()),
                    icon: PhosphorIcon(PhosphorIconsBold.arrowUpRight),
                    label: Text(tr.withdraw),
                  ),
                ),
                // Add money (top-up to a virtual account) isn't built yet, so there is no button for it: nothing dead
                // ships if kWalletEnabled is switched on. Add it here once top-up exists.
              ]),
              const Gap(10),
              Text(tr.instantWithdrawalToYourPayoutBank, style: context.typo.bodySmall.copyWith(color: context.color.grey700, fontSize: 11)),
            ]),
          ),
          const Gap(12),
          Material(
            color: context.color.white,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(16), side: BorderSide(color: context.color.outline)),
            child: SwitchListTile.adaptive(
              value: w.keepReleased,
              onChanged: (v) => ref.read(walletProvider.notifier).setKeepReleased(v),
              title: Text(tr.keepReleasedMoneyInWallet),
              subtitle: Text(tr.payYourNextSellerInOne),
            ),
          ),
          const Gap(20),
          Text(tr.history, style: context.typo.titleMedium),
          const Gap(12),
          Material(
            color: context.color.white,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: context.color.outline)),
            child: Column(children: [
              for (final t in w.history)
                ListTile(
                  leading: CircleAvatar(
                    backgroundColor: t.amount > 0 ? context.color.successLight : context.color.grayComponent,
                    child: PhosphorIcon(t.amount > 0 ? PhosphorIconsBold.arrowDownLeft : PhosphorIconsBold.arrowUpRight,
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
