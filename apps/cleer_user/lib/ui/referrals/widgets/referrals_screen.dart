import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer_api/cleer_api.dart' show growthRepositoryProvider;
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/domain/providers/referral/referral_provider.dart';
import 'package:cleer/ui/preview/guest_gate.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/widgets/bottom_sheets/custom_bottom_sheet.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';
import 'package:share_plus/share_plus.dart';

/// Refer & earn. Route: ReferralsRoute (/profile/referrals). pubspec: share_plus.
/// Strings are inline for review — move to app_en.arb before merge.
class ReferralsScreen extends ConsumerWidget {
  const ReferralsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(referralSummaryProvider);
    final n = NumberFormat('#,##0');
    return Scaffold(
      backgroundColor: AppColors.surfaceMuted,
      appBar: AppBar(title: Text(tr.referEarn), backgroundColor: AppColors.surfaceMuted),
      body: async.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (e, _) => Center(child: Text(tr.couldnTLoadReferrals, style: context.typo.bodyMedium)),
        data: (s) => ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
          Container(
            padding: const EdgeInsets.all(20),
            decoration: BoxDecoration(color: context.color.primary, borderRadius: BorderRadius.circular(22)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text('Available to withdraw', style: context.typo.titleSmall.copyWith(color: context.color.green900)),
              const Gap(6),
              Text('₦${n.format(s.earned)}', style: context.typo.headlineLarge.copyWith(color: context.color.green1000)),
              Text(tr.friendsPending('${s.referrals.where((r) => r.status == ReferralStatus.joined).length}', '${n.format(s.pending)}'),
                  style: context.typo.bodySmall.copyWith(color: context.color.green900)),
              const Gap(14),
              Row(children: [
                Expanded(
                  child: FilledButton(
                    style: FilledButton.styleFrom(backgroundColor: context.color.secondary, foregroundColor: context.color.white),
                    onPressed: s.earned < 1000 ? null : () => guestGuard(context, ref, () async {
                      try {
                        final msg = await withdrawReferralEarnings(ref.read(growthRepositoryProvider));
                        ref.invalidate(referralSummaryProvider);
                        if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
                      } catch (e) {
                        if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(e))));
                      }
                    }),
                    child: Text(tr.withdrawToBank),
                  ),
                ),
                const Gap(8),
                TextButton(onPressed: () => _howItWorks(context), child: Text(tr.howItWorks)),
              ]),
            ]),
          ),
          const Gap(16),
          _CodeCard(code: s.code, link: s.link, onShare: () => guestGuard(context, ref, () => SharePlus.instance.share(
              ShareParams(text: tr.tradeSafelyOnCleerYourMoney('${s.code}', '${s.link}'))))),
          const Gap(20),
          Text(tr.yourReferrals, style: context.typo.titleMedium),
          const Gap(12),
          Material(
            color: context.color.white,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: context.color.outline)),
            child: Column(children: [
              for (final r in s.referrals)
                ListTile(
                  leading: CircleAvatar(backgroundColor: context.color.grayComponent, child: Text(r.name.characters.first)),
                  title: Text(r.name, style: context.typo.bodyMedium),
                  subtitle: Text(switch (r.status) {
                    ReferralStatus.invited => tr.inviteSentNotJoined,
                    ReferralStatus.joined => tr.joinedFirstTransactionPending,
                    _ => tr.completedTransaction('${n.format(r.qualifyingAmount ?? 0)}'),
                  }),
                  trailing: Text(switch (r.status) {
                    ReferralStatus.paid => tr.earned1000,
                    ReferralStatus.qualified => tr.pending,
                    ReferralStatus.rejected => 'Not eligible',
                    ReferralStatus.joined => tr.pending,
                    ReferralStatus.invited => tr.invited,
                  }),
                ),
            ]),
          ),
        ]),
      ),
    );
  }

  void _howItWorks(BuildContext context) => CustomBottomSheet.show(
        context: context,
        child: Column(mainAxisSize: MainAxisSize.min, crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(tr.howReferralsWork),
          Gap(12),
          Text(tr.t1ShareYourCodeOrLink),
          Gap(12),
          Text(tr.paidToYourPayoutBankSelf),
          Gap(24),
        ]),
      );
}

class _CodeCard extends StatelessWidget {
  const _CodeCard({required this.code, required this.link, required this.onShare});
  final String code;
  final String link;
  final VoidCallback onShare;

  @override
  Widget build(BuildContext context) => Container(
        padding: const EdgeInsets.all(16),
        decoration: BoxDecoration(
          color: context.color.white,
          borderRadius: BorderRadius.circular(18),
          border: Border.all(color: context.color.outline),
        ),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(tr.give500Get1000, style: context.typo.titleMedium),
          const Gap(6),
          Text(tr.friendsGet500OffTheirFirst,
              style: context.typo.bodySmall.copyWith(color: context.color.grey800)),
          const Gap(12),
          Container(
            padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
            decoration: BoxDecoration(color: context.color.grayComponent, borderRadius: BorderRadius.circular(12)),
            child: Row(children: [
              Expanded(child: Text(code, style: context.typo.titleLarge.copyWith(letterSpacing: 1.5))),
              FilledButton.icon(
                style: FilledButton.styleFrom(minimumSize: const Size(0, 36), backgroundColor: context.color.secondary, foregroundColor: Colors.white),
                onPressed: () => Clipboard.setData(ClipboardData(text: code)),
                icon: PhosphorIcon(PhosphorIcons.copy(PhosphorIconsStyle.bold), size: 16),
                label: Text(tr.copy),
              ),
            ]),
          ),
          const Gap(12),
          OutlinedButton.icon(
            onPressed: onShare,
            icon: PhosphorIcon(PhosphorIcons.shareNetwork(PhosphorIconsStyle.bold)),
            label: Text(tr.shareInviteLink),
          ),
        ]),
      );
}
