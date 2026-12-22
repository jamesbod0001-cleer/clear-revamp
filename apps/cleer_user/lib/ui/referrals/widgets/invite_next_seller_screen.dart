import 'package:cleer/domain/providers/referral/referral_provider.dart';
import 'package:cleer/ui/core/format/naira.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/core/widgets/request_failure_view.dart';
import 'package:cleer/ui/core/widgets/share_text.dart' as share_text;
import 'package:cleer_core/config/cleer_rules.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// How many people signed up with this person's code: joined, qualified or paid (the Refer & earn screen counts the same).
int joinedFromInvites(List<Referral> referrals) =>
    referrals.where((r) => const {ReferralStatus.joined, ReferralStatus.qualified, ReferralStatus.paid}.contains(r.status)).length;

/// Prototype v2 `invnext`, after a deal is done: invite the next seller, with a ready-made message and how many people
/// joined from this person's invites. The reward is the app's referral rule (CleerRules.referral*), not the prototype's.
class InviteNextSellerScreen extends ConsumerWidget {
  const InviteNextSellerScreen({super.key, this.released});

  /// "₦48,000 released to Ada O." when opened from a finished deal.
  final String? released;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(referralSummaryProvider);
    return Scaffold(
      backgroundColor: AppColors.surfaceMuted,
      appBar: AppBar(backgroundColor: AppColors.surfaceMuted, title: Text(tr.dhxInvTitle)),
      body: SafeArea(child: async.when(
        loading: () => const Center(child: CircularProgressIndicator(color: AppColors.brandDeep)),
        error: (e, _) => RequestFailureView(error: e, onRetry: () => ref.invalidate(referralSummaryProvider)),
        data: (s) {
          final message = tr.dhxInvMessage(s.code, s.link);
          final joined = joinedFromInvites(s.referrals);
          void toast(String t) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(t)));
          return ListView(padding: const EdgeInsets.all(20), children: [
            if (released != null) ...[
              Row(children: [
                const PhosphorIcon(PhosphorIconsFill.checkCircle, size: 28, color: AppColors.success),
                const Gap(10),
                Expanded(child: Text(released!, style: context.typo.titleMedium)),
              ]),
              const Gap(20),
            ],
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(color: context.color.white, borderRadius: BorderRadius.circular(18), border: Border.all(color: AppColors.border)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(tr.dhxInvHead, style: context.typo.titleMedium),
                const Gap(6),
                Text(tr.dhxInvRule(naira(CleerRules.referralReward), naira(CleerRules.referralFriendDiscount), naira(CleerRules.referralMinTransaction)),
                    key: const Key('inv-rule'), style: context.typo.bodySmall.copyWith(color: AppColors.grey600, height: 1.4)),
                const Gap(14),
                Row(children: [
                  Expanded(child: FilledButton.icon(
                    key: const Key('inv-send'),
                    onPressed: () => share_text.shareText(context, message),
                    icon: const PhosphorIcon(PhosphorIconsBold.shareNetwork, size: 16),
                    label: Text(tr.dhxInvSend),
                  )),
                  const Gap(10),
                  Expanded(child: OutlinedButton.icon(
                    key: const Key('inv-copy'),
                    onPressed: () async {
                      await Clipboard.setData(ClipboardData(text: s.link));
                      if (context.mounted) toast(tr.linkCopied);
                    },
                    icon: const PhosphorIcon(PhosphorIconsBold.copy, size: 16),
                    label: Text(tr.dhxInvCopy),
                  )),
                ]),
              ]),
            ),
            const Gap(14),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(color: AppColors.brandTint, borderRadius: BorderRadius.circular(18)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(tr.dhxInvMessageHead, style: context.typo.labelMedium.copyWith(color: AppColors.grey600)),
                const Gap(6),
                Text('“$message”', key: const Key('inv-message'), style: context.typo.bodyMedium.copyWith(height: 1.45)),
              ]),
            ),
            const Gap(14),
            Container(
              key: const Key('inv-joined'),
              padding: const EdgeInsets.all(14),
              decoration: BoxDecoration(color: context.color.white, borderRadius: BorderRadius.circular(18), border: Border.all(color: AppColors.border)),
              child: Row(children: [
                const PhosphorIcon(PhosphorIconsFill.usersThree, size: 20, color: AppColors.brandDeep),
                const Gap(10),
                Expanded(child: Text(tr.dhxInvJoined(joined), style: context.typo.bodyMedium.copyWith(fontWeight: FontWeight.w600))),
              ]),
            ),
          ]);
        },
      )),
    );
  }
}
