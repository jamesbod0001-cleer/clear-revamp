import 'package:cleer/ui/agents/agent_screens.dart';
import 'package:cleer/ui/core/widgets/share_text.dart' as share_text;
import 'package:cleer_core/config/cleer_rules.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:cleer/ui/core/widgets/request_failure_view.dart';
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
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:url_launcher/url_launcher.dart';
import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/common/proto_page.dart';
import 'package:cleer/ui/business/tools/proto_kit.dart' show pt, w6;

/// Refer & earn. Route: ReferralsRoute (/profile/referrals). pubspec: share_plus.
/// Refer & earn. Route: ReferralsRoute (/profile/referrals). Laid out like the prototype's Refer screen.
class ReferralsScreen extends HookConsumerWidget {
  const ReferralsScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final withdrawing = useState(false);
    final async = ref.watch(referralSummaryProvider);
    final n = NumberFormat('#,##0');
    void toast(String m) => ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(m)));
    return async.when(
      loading: () => ProtoPage(title: tr.refTitle, subtitle: tr.refSubtitle, children: const [Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator(color: AppColors.brandDeep)))]),
      error: (e, _) => ProtoPage(title: tr.refTitle, subtitle: tr.refSubtitle, children: [RequestFailureView(error: e, onRetry: () => ref.invalidate(referralSummaryProvider))]),
      data: (s) {
        // Everyone who signed up with the code, whether or not their first deal has qualified or paid out yet.
        final joined = s.referrals.where((r) => const {ReferralStatus.joined, ReferralStatus.qualified, ReferralStatus.paid}.contains(r.status)).length;
        final shareText = tr.tradeSafelyOnCleerYourMoney('${s.code}', '${s.link}');
        Future<void> withdraw() async {
          if (withdrawing.value) return;
          withdrawing.value = true;
          try {
            final msg = await withdrawReferralEarnings(ref.read(growthRepositoryProvider));
            ref.invalidate(referralSummaryProvider);
            if (context.mounted) toast(msg);
          } catch (e) {
            if (context.mounted) toast(failureText(e));
          } finally {
            if (context.mounted) withdrawing.value = false;
          }
        }

        final shares = <(String, IconData, Color, Color, VoidCallback)>[
          ('WhatsApp', PhosphorIconsFill.whatsappLogo, PP.greenBg, PP.greenDark, () => launchUrl(Uri.https('wa.me', '/', {'text': shareText}), mode: LaunchMode.externalApplication)),
          ('Instagram', PhosphorIconsFill.instagramLogo, PP.redBg, PP.red, () async {
            await Clipboard.setData(ClipboardData(text: s.link));
            if (context.mounted) toast(tr.linkCopied);
          }),
          ('X', PhosphorIconsFill.xLogo, PP.soft, PP.ink, () => launchUrl(Uri.https('twitter.com', '/intent/tweet', {'text': shareText}), mode: LaunchMode.externalApplication)),
          (tr.refShareMore, PhosphorIconsBold.shareNetwork, PP.blueBg, PP.navy, () => share_text.shareText(context, shareText)),
        ];
        return ProtoPage(
          title: tr.refTitle,
          subtitle: tr.refSubtitle,
          gap: 20,
          onRefresh: () async {
            ref.invalidate(referralSummaryProvider);
            await ref.read(referralSummaryProvider.future);
          },
          children: [
            Container(
              padding: const EdgeInsets.all(20),
              decoration: HeroCard.decoration(radius: 22),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(tr.refYouveEarned, style: pt(13, w: w6, c: AppColors.onHeroSoft)),
                const SizedBox(height: 6),
                Text('₦${n.format(s.earned)}', style: pt(40, w: w6, c: AppColors.onHero, ls: -.03, h: 1)),
                const SizedBox(height: 6),
                Text(tr.refJoinedPending(joined, '₦${n.format(s.pending)}'), key: const ValueKey('ref-joined'), style: pt(13, c: AppColors.onHeroSoft)),
                // What reaches the bank: the balance less the bank's transfer charge.
                if (s.earned >= CleerRules.referralFriendDiscount) ...[
                  const SizedBox(height: 6),
                  Text(tr.youReceiveAfterABankTransfer('${n.format(s.earned - CleerRules.payoutSendCost(s.earned))}', '${n.format(CleerRules.payoutSendCost(s.earned))}'),
                      key: const ValueKey('ref-receive'), style: pt(12, c: AppColors.onHeroSoft)),
                ],
                const SizedBox(height: 14),
                Row(children: [
                  Expanded(
                    child: ProtoButton(
                      withdrawing.value ? tr.refProcessing : tr.refWithdrawToBank,
                      bg: PP.navy,
                      fg: Colors.white,
                      height: 46,
                      onTap: withdrawing.value || s.earned < CleerRules.referralFriendDiscount ? null : () => guestGuard(context, ref, withdraw),
                    ),
                  ),
                  const SizedBox(width: 8),
                  Material(
                    color: AppColors.onHeroTile,
                    borderRadius: BorderRadius.circular(14),
                    clipBehavior: Clip.antiAlias,
                    child: InkWell(
                      onTap: () => _howItWorks(context),
                      child: Container(height: 46, padding: const EdgeInsets.symmetric(horizontal: 14), alignment: Alignment.center, child: Text(tr.refHowItWorks, style: pt(14, w: w6, c: AppColors.onHero))),
                    ),
                  ),
                ]),
              ]),
            ),
            ProtoCard(
              child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
                Text(tr.referGiveGet, style: pt(15, w: w6, c: PP.ink)),
                const SizedBox(height: 12),
                Text(tr.friendsGet500OffTheirFirst, style: pt(13, c: PP.body, h: 1.5)),
                const SizedBox(height: 6),
                Text(tr.referFairPlayNote, style: pt(12, c: PP.body, h: 1.5)),
                const SizedBox(height: 12),
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 12, vertical: 10),
                  decoration: BoxDecoration(color: PP.soft, borderRadius: BorderRadius.circular(12)),
                  child: Row(children: [
                    Expanded(
                      child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                        Text(tr.refYourCode, style: pt(11, c: PP.grey)),
                        const SizedBox(height: 1),
                        Text('${s.code}', maxLines: 1, overflow: TextOverflow.ellipsis, style: pt(17, c: PP.ink, ls: .06).copyWith(fontFamily: 'monospace')),
                      ]),
                    ),
                    const SizedBox(width: 10),
                    Material(
                      color: PP.mint,
                      borderRadius: BorderRadius.circular(17),
                      clipBehavior: Clip.antiAlias,
                      child: InkWell(
                        onTap: () async {
                          await Clipboard.setData(ClipboardData(text: '${s.code}'));
                          if (context.mounted) toast(tr.refCodeCopied);
                        },
                        child: Container(
                          height: 34,
                          padding: const EdgeInsets.symmetric(horizontal: 14),
                          child: Row(mainAxisSize: MainAxisSize.min, children: [
                            const PhosphorIcon(PhosphorIconsBold.copy, size: 14, color: PP.navy),
                            const SizedBox(width: 6),
                            Text(tr.refCopy, style: pt(13, w: w6, c: PP.navy)),
                          ]),
                        ),
                      ),
                    ),
                  ]),
                ),
                const SizedBox(height: 12),
                Row(children: [
                  for (final (i, e) in shares.indexed) ...[
                    if (i > 0) const SizedBox(width: 8),
                    Expanded(
                      child: InkWell(
                        borderRadius: BorderRadius.circular(14),
                        onTap: () => guestGuard(context, ref, e.$5),
                        child: Column(children: [
                          Container(width: 48, height: 48, decoration: BoxDecoration(color: e.$3, borderRadius: BorderRadius.circular(14)), child: Center(child: PhosphorIcon(e.$2, size: 22, color: e.$4))),
                          const SizedBox(height: 6),
                          Text(e.$1, style: pt(11, w: FontWeight.w500, c: PP.text)),
                        ]),
                      ),
                    ),
                  ],
                ]),
              ]),
            ),
            Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
              Padding(
                padding: const EdgeInsets.symmetric(horizontal: 2),
                child: Row(children: [
                  Expanded(child: Text(tr.refYourReferrals, style: pt(15, w: w6, c: PP.ink))),
                  Text(tr.refPeopleCount(s.referrals.length), style: pt(13, c: PP.grey)),
                ]),
              ),
              const SizedBox(height: 12),
              if (s.referrals.isEmpty)
                ProtoCard(child: Text(tr.refNoneYet, textAlign: TextAlign.center, style: pt(13, c: PP.grey)))
              else
                ProtoCard(
                  padding: EdgeInsets.zero,
                  child: Column(children: [
                    for (final (i, r) in s.referrals.indexed)
                      Builder(builder: (_) {
                        final (tag, bg, fg) = switch (r.status) {
                          ReferralStatus.paid => (tr.earned1000, PP.greenBg, PP.greenDark),
                          ReferralStatus.invited => (tr.invited, PP.soft, PP.text),
                          ReferralStatus.rejected => (tr.refNotEligible, PP.soft, PP.text),
                          _ => (tr.pending, AppColors.amberTint, AppColors.amberText),
                        };
                        final sub = switch (r.status) {
                          ReferralStatus.invited => tr.inviteSentNotJoined,
                          ReferralStatus.joined => tr.joinedFirstTransactionPending,
                          ReferralStatus.rejected => tr.refNotEligibleBody,
                          _ => tr.completedTransaction('${n.format(r.qualifyingAmount ?? 0)}'),
                        };
                        final parts = r.name.trim().split(RegExp(r'\s+')).where((x) => x.isNotEmpty).toList();
                        final ini = parts.isEmpty ? '?' : parts.take(2).map((x) => x.characters.first.toUpperCase()).join();
                        return Container(
                          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
                          decoration: BoxDecoration(border: i == 0 ? null : const Border(top: BorderSide(color: PP.hair))),
                          child: Row(children: [
                            Container(width: 38, height: 38, alignment: Alignment.center, decoration: const BoxDecoration(color: PP.soft, shape: BoxShape.circle), child: Text(ini, style: pt(13, w: w6, c: PP.text))),
                            const SizedBox(width: 12),
                            Expanded(
                              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                                Text(r.name, style: pt(14, w: FontWeight.w500, c: PP.ink)),
                                const SizedBox(height: 1),
                                Text(sub, style: pt(12, c: PP.grey)),
                              ]),
                            ),
                            const SizedBox(width: 8),
                            Container(
                              padding: const EdgeInsets.symmetric(horizontal: 9, vertical: 3),
                              decoration: BoxDecoration(color: bg, borderRadius: BorderRadius.circular(20)),
                              child: Text(tag, style: pt(12, w: w6, c: fg)),
                            ),
                          ]),
                        );
                      }),
                  ]),
                ),
            ]),
            const SizedBox(height: 12),
            KitCard(
              key: const Key('agent-entry'),
              onTap: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const AgentHomeScreen())),
              child: Row(children: [
                const KitIconBox(PhosphorIconsFill.identificationBadge),
                const SizedBox(width: 12),
                Expanded(
                  child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Text(tr.xtraAgentEntry, style: pt(14, w: w6, c: AppColors.grey1000)),
                    Text(tr.xtraAgentEntrySub, style: pt(12, c: AppColors.grey600)),
                  ]),
                ),
                const PhosphorIcon(PhosphorIconsBold.caretRight, size: 16, color: AppColors.grey600),
              ]),
            ),
          ],
        );
      },
    );
  }

  void _howItWorks(BuildContext context) => CustomBottomSheet.show(
    context: context,
    scrollable: true,
    child: Column(
      mainAxisSize: MainAxisSize.min,
      crossAxisAlignment: CrossAxisAlignment.stretch,
      children: [
        Text(tr.howReferralsWork, style: context.typo.titleLarge),
        const Gap(14),
        for (final (i, step) in [(tr.referStep1, tr.referStep1Body), (tr.referStep2, tr.referStep2Body), (tr.referStep3, tr.referStep3Body)].indexed)
          Padding(
            padding: const EdgeInsets.only(bottom: 12),
            child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(
                width: 30,
                height: 30,
                alignment: Alignment.center,
                decoration: const BoxDecoration(color: AppColors.brandTint, shape: BoxShape.circle),
                child: Text('${i + 1}', style: context.typo.labelMedium.copyWith(color: AppColors.brandDeep, fontWeight: FontWeight.w700)),
              ),
              const Gap(12),
              Expanded(
                child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                  Text(step.$1, style: context.typo.labelMedium.copyWith(color: AppColors.grey1000, fontWeight: FontWeight.w600)),
                  Text(step.$2, style: context.typo.bodySmall.copyWith(color: AppColors.grey600, height: 1.4)),
                ]),
              ),
            ]),
          ),
        KitBanner(tone: KitTone.neutral, text: tr.paidToYourPayoutBankSelf),
        const Gap(12),
        KitPrimaryButton(label: tr.referGotIt, navy: true, onPressed: () => Navigator.pop(context)),
        const Gap(12),
      ],
    ),
  );
}
