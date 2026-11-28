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
import 'package:cleer/ui/business/tools/proto_kit.dart' show pt, w6, w7, naira, say;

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
    final bank = banks == null || banks.isEmpty ? null : banks.first;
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
        ? 'Your payout bank: GTBank ••4821'
        : 'Your payout bank: ${bank.bankName} ••${bank.accountNumber.length > 4 ? bank.accountNumber.substring(bank.accountNumber.length - 4) : bank.accountNumber}';
    return ProtoPage(
      title: 'Cleer Wallet',
      subtitle: 'Coming soon',
      children: [
        Container(
          clipBehavior: Clip.antiAlias,
          decoration: BoxDecoration(color: PP.navy, borderRadius: BorderRadius.circular(22)),
          child: Stack(children: [
            Positioned(
              right: -60,
              top: -70,
              child: Container(
                width: 220,
                height: 220,
                decoration: const BoxDecoration(shape: BoxShape.circle, gradient: RadialGradient(colors: [Color(0x3360E491), Color(0x0060E491)])),
              ),
            ),
            Padding(
              padding: const EdgeInsets.symmetric(horizontal: 20, vertical: 22),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 10, vertical: 4),
                  decoration: BoxDecoration(color: const Color(0x29EBDBC7), borderRadius: BorderRadius.circular(20)),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    const PhosphorIcon(PhosphorIconsFill.clock, size: 11, color: Color(0xFFEBDBC7)),
                    const SizedBox(width: 5),
                    Text('COMING SOON', style: pt(11, w: w6, c: const Color(0xFFEBDBC7), ls: .08)),
                  ]),
                ),
                const SizedBox(height: 12),
                Text('Keep released money in Cleer and pay your next seller in one tap.', style: pt(24, w: w6, c: const Color(0xFFFAFAFA), ls: -.02, h: 1.2)),
                const SizedBox(height: 12),
                Text('We’re finalising the licence that lets us hold balances safely. Until then, released funds go straight to your payout bank, as they do today.', style: pt(13, c: PP.navyText, h: 1.5)),
              ]),
            ),
          ]),
        ),
        ProtoCard(
          border: PP.mint,
          borderWidth: 2,
          padding: const EdgeInsets.all(14),
          onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const AdvanceScreen())),
          child: Row(children: [
            Container(width: 40, height: 40, decoration: BoxDecoration(color: PP.greenBg, borderRadius: BorderRadius.circular(12)), child: const Center(child: PhosphorIcon(PhosphorIconsFill.lightning, size: 20, color: PP.greenDark))),
            const SizedBox(width: 12),
            Expanded(
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text('Available now: instant payout + advance', style: pt(14, w: w6, c: PP.ink)),
                const SizedBox(height: 2),
                Text('Silver sellers can get up to 50% of escrow money today', style: pt(12, c: PP.grey, h: 1.4)),
              ]),
            ),
            const SizedBox(width: 12),
            const PhosphorIcon(PhosphorIconsBold.caretRight, size: 12, color: Color(0xFFB3B5B3)),
          ]),
        ),
        ProtoCard(
          padding: EdgeInsets.zero,
          child: Column(children: [
            for (final (i, w) in const [
              (PhosphorIconsDuotone.lightning, 'Pay in one tap', 'Fund escrow from your balance, no card or transfer'),
              (PhosphorIconsDuotone.arrowDownLeft, 'Released money lands instantly', 'Choose to keep it in Cleer or send to your bank'),
              (PhosphorIconsDuotone.bank, 'Free instant withdrawals', 'Move money to your bank any time'),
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
          joined ? 'You’ll be notified at launch' : (status.hasError ? tr.tryAgain : 'Notify me when it launches'),
          icon: joined ? PhosphorIconsFill.checkCircle : PhosphorIconsBold.bellRinging,
          bg: joined ? PP.greenBg : PP.navy,
          fg: joined ? PP.greenDark : const Color(0xFFFAFAFA),
          onTap: status.isLoading || saving.value || joined ? null : () => guestGuard(context, ref, notify),
        ),
        Text(bankLine, textAlign: TextAlign.center, style: pt(12, c: PP.grey2)),
      ],
    );
  }
}

/// Wallet → instant payout + advance. Follows the prototype's screen and runs on its sample figures.
class AdvanceScreen extends HookWidget {
  const AdvanceScreen({super.key});
  @override
  Widget build(BuildContext context) {
    final pct = useState(30);
    const escrow = 3200000;
    final amount = escrow * pct.value / 100, fee = amount * .015;
    Widget row(String k, String v, {bool first = false, bool bold = false}) => Container(
          padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 9),
          decoration: BoxDecoration(border: first ? null : const Border(top: BorderSide(color: PP.line))),
          child: Row(children: [Expanded(child: Text(k, style: pt(13, c: PP.grey))), Text(v, style: pt(13, w: bold ? w7 : w6, c: PP.ink))]),
        );
    return Scaffold(
      backgroundColor: PP.page,
      body: SafeArea(
        child: Center(
          child: ConstrainedBox(
            constraints: const BoxConstraints(maxWidth: 600),
            child: ListView(padding: const EdgeInsets.fromLTRB(16, 6, 16, 28), children: [
              Align(
                alignment: Alignment.centerLeft,
                child: InkWell(
                  onTap: () => Navigator.of(context).maybePop(),
                  child: Padding(
                    padding: const EdgeInsets.symmetric(vertical: 6),
                    child: Row(mainAxisSize: MainAxisSize.min, children: [
                      const PhosphorIcon(PhosphorIconsBold.arrowLeft, size: 14, color: PP.blue),
                      const SizedBox(width: 6),
                      Text('Back', style: pt(14, w: w6, c: PP.blue)),
                    ]),
                  ),
                ),
              ),
              const SizedBox(height: 14),
              Row(children: [
                Expanded(child: Text('Wallet', style: pt(20, w: w6, c: PP.ink))),
                Container(
                  height: 26,
                  padding: const EdgeInsets.symmetric(horizontal: 10),
                  decoration: BoxDecoration(color: const Color(0xFFE6E9F0), borderRadius: BorderRadius.circular(13)),
                  child: Row(mainAxisSize: MainAxisSize.min, children: [
                    const PhosphorIcon(PhosphorIconsFill.medal, size: 11, color: PP.text),
                    const SizedBox(width: 4),
                    Text('Silver seller', style: pt(11, w: w6, c: PP.text)),
                  ]),
                ),
              ]),
              const SizedBox(height: 14),
              IntrinsicHeight(
                child: Row(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Expanded(
                    child: Container(
                      padding: const EdgeInsets.all(14),
                      decoration: BoxDecoration(color: PP.navy, borderRadius: BorderRadius.circular(16)),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('Available now', style: pt(12, c: PP.navyText)),
                        const SizedBox(height: 2),
                        Text('₦186,400', style: pt(22, w: w6, c: const Color(0xFFFAFAFA))),
                        const SizedBox(height: 2),
                        Text('Instant to GTBank ••4821', style: pt(11, c: PP.mint)),
                      ]),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Expanded(
                    child: ProtoCard(
                      radius: 16,
                      padding: const EdgeInsets.all(14),
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text('In escrow', style: pt(12, c: PP.grey)),
                        const SizedBox(height: 2),
                        Text('₦3,200,000', style: pt(22, w: w6, c: PP.navy)),
                        const SizedBox(height: 2),
                        Text('14 orders on the way', style: pt(11, c: PP.grey)),
                      ]),
                    ),
                  ),
                ]),
              ),
              const SizedBox(height: 14),
              ProtoCard(
                border: PP.mint,
                borderWidth: 2,
                child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                  Row(children: [
                    const PhosphorIcon(PhosphorIconsFill.lightning, size: 20, color: PP.green),
                    const SizedBox(width: 8),
                    Expanded(child: Text('Restock now with an advance', style: pt(15, w: w6, c: PP.ink))),
                  ]),
                  const SizedBox(height: 12),
                  Text('Get part of your escrow money today. We take it back automatically as those orders release.', style: pt(13, c: PP.body, h: 1.45)),
                  const SizedBox(height: 12),
                  Row(crossAxisAlignment: CrossAxisAlignment.end, children: [
                    Expanded(child: Text(naira(amount), style: pt(30, w: w6, c: PP.navy))),
                    Text('${pct.value}% of escrow', style: pt(13, w: w6, c: PP.grey)),
                  ]),
                  SliderTheme(
                    data: SliderTheme.of(context).copyWith(activeTrackColor: PP.navy, inactiveTrackColor: PP.line, thumbColor: PP.navy, overlayShape: SliderComponentShape.noOverlay, trackHeight: 4),
                    child: Padding(padding: const EdgeInsets.symmetric(vertical: 12), child: Slider(value: pct.value.toDouble(), min: 10, max: 50, divisions: 8, onChanged: (v) => pct.value = v.round())),
                  ),
                  Container(
                    decoration: BoxDecoration(color: PP.page, borderRadius: BorderRadius.circular(12)),
                    child: Column(children: [
                      row('Flat fee (1.5%)', naira(fee), first: true),
                      row('You receive now', naira(amount - fee), bold: true),
                      row('Repaid from', 'Next releases · no interest'),
                    ]),
                  ),
                  const SizedBox(height: 12),
                  ProtoButton('Get ${naira(amount - fee)} now', bg: PP.mint, fg: PP.greenInk, height: 50, radius: 12, onTap: () => say(context, '${naira(amount - fee)} sent to GTBank ••4821')),
                ]),
              ),
              const SizedBox(height: 14),
              Container(
                padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                decoration: BoxDecoration(color: PP.blueBg, borderRadius: BorderRadius.circular(12)),
                child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  const Padding(padding: EdgeInsets.only(top: 1), child: PhosphorIcon(PhosphorIconsFill.info, size: 16, color: PP.navy)),
                  const SizedBox(width: 8),
                  Expanded(child: Text('If an order is refunded, its share comes out of your future payouts. Lose 2 disputes and advances pause.', style: pt(12, c: PP.navy, h: 1.45))),
                ]),
              ),
            ]),
          ),
        ),
      ),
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
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, __) => Center(child: Text(tr.couldnTLoadYourWallet)),
        data: (w) => ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(color: context.color.secondary, borderRadius: BorderRadius.circular(22)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(tr.availableBalance, style: context.typo.bodySmall.copyWith(color: context.color.blue300)),
              const Gap(6),
              Text('₦${n.format(w.balance)}', style: context.typo.headlineLarge.copyWith(color: context.color.background)),
              const Gap(14),
              Row(children: [
                Expanded(
                  child: FilledButton.icon(
                    onPressed: w.balance <= 0 ? null : () => guestGuard(context, ref, () => ref.read(walletProvider.notifier).withdraw()),
                    icon: PhosphorIcon(PhosphorIconsBold.arrowUpRight),
                    label: Text(tr.withdraw),
                  ),
                ),
                const Gap(8),
                Expanded(
                  child: OutlinedButton.icon(
                    style: OutlinedButton.styleFrom(foregroundColor: Colors.white, side: BorderSide(color: Colors.white.withValues(alpha: .3))),
                    onPressed: () {/* TODO: show virtual account number for top-up */},
                    icon: PhosphorIcon(PhosphorIconsBold.plus),
                    label: Text(tr.addMoney),
                  ),
                ),
              ]),
              const Gap(10),
              Text(tr.instantWithdrawalToYourPayoutBank, style: context.typo.bodySmall.copyWith(color: context.color.blue400, fontSize: 11)),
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
