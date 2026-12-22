import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/agreements/create_agreement/models/agreement_type.dart';
import 'package:cleer/ui/agreements/create_agreement/models/create_agreement_prefill.dart';
import 'package:cleer/ui/agreements/create_agreement/widgets/create_agreement_screen.dart';
import 'package:cleer/ui/agreements/extensions/agreement_ui_extensions.dart';
// Loaded when first opened, as the router does, so Home doesn't carry the business tools.
import 'package:cleer/ui/business/widgets/business_tools_screen.dart' deferred as tools;
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/preview/guest_gate.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Prototype v2 Home additions: the win-back card, "Pay again" and "Your AI agents".

/// How long without a deal before Home says "We've missed you". The same 30 days the server calls an account quiet
/// (shared/identity-integrity.ts, shared/overview-insights.ts).
const winBackQuietDays = 30;

/// Someone who has finished deals before, has none open now, and whose newest one is older than [winBackQuietDays].
bool winBackDue({required bool isNewUser, required List<Agreement> open, required List<Agreement> finished, required DateTime now}) {
  if (isNewUser || open.isNotEmpty || finished.isEmpty) return false;
  final newest = finished.map((a) => a.createdAt).whereType<DateTime>().fold<DateTime?>(null, (m, d) => m == null || d.isAfter(m) ? d : m);
  return newest != null && now.difference(newest).inDays >= winBackQuietDays;
}

/// "Not now" on the win-back card: gone for the rest of this session.
class WinBackDismissed extends Notifier<bool> {
  @override
  bool build() => false;
  void dismiss() => state = true;
}

final winBackDismissedProvider = NotifierProvider<WinBackDismissed, bool>(WinBackDismissed.new);

/// "We've missed you" with a way back in. No offer: Cleer runs no fee-free promos (owner, Dec 2026).
class HomeWinBackCard extends ConsumerWidget {
  const HomeWinBackCard({super.key, required this.firstName});
  final String? firstName;

  @override
  Widget build(BuildContext context, WidgetRef ref) => Container(
        key: const Key('home-winback'),
        padding: const EdgeInsets.all(14),
        decoration: BoxDecoration(color: context.color.white, borderRadius: BorderRadius.circular(18), border: Border.all(color: AppColors.border)),
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Row(children: [
            Container(
              width: 40, height: 40,
              decoration: BoxDecoration(color: AppColors.successLight, borderRadius: BorderRadius.circular(12)),
              child: const Center(child: PhosphorIcon(PhosphorIconsFill.handHeart, size: 20, color: AppColors.success)),
            ),
            const Gap(12),
            Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(firstName == null ? tr.promoMissedYou : tr.promoMissedYouName(firstName!),
                  style: context.typo.bodyMedium.copyWith(fontSize: 15, fontWeight: FontWeight.w600, color: AppColors.grey1000)),
              const Gap(2),
              Text(tr.dhxMissedBody, style: context.typo.bodySmall.copyWith(fontSize: 12, height: 1.35, color: AppColors.grey600)),
            ])),
          ]),
          const Gap(12),
          Row(children: [
            FilledButton(
              key: const Key('home-winback-start'),
              onPressed: () => guestGuard(context, ref, () => CreateAgreementRoute(type: AgreementType.send).push(context)),
              child: Text(tr.dhxMissedStart),
            ),
            const Gap(8),
            TextButton(
              key: const Key('home-winback-dismiss'),
              onPressed: () => ref.read(winBackDismissedProvider.notifier).dismiss(),
              child: Text(tr.dhxMissedNotNow),
            ),
          ]),
        ]),
      );
}

/// "Ada O." from "Ada Okafor": how Home names someone else.
String shortPersonName(String full) {
  final parts = full.trim().split(RegExp(r'\s+')).where((p) => p.isNotEmpty).toList();
  if (parts.isEmpty) return full.trim();
  return parts.length == 1 ? parts.first : '${parts.first} ${parts.last[0].toUpperCase()}.';
}

/// The last sellers [me] paid in a deal that finished cleanly (released), newest first, one each, at most [max].
/// Never a cancelled, refunded or disputed deal, and only deals where [me] was the buyer.
List<Agreement> payAgainCandidates(List<Agreement> finished, String me, {int max = 3}) {
  final mine = [
    for (final a in finished)
      if (a.id != null && a.status == AgreementStatus.released && (a.senderId ?? a.sender?.id) == me && (a.recipientId ?? a.recipient?.id) != null) a,
  ]..sort((x, y) => (y.createdAt ?? DateTime(1970)).compareTo(x.createdAt ?? DateTime(1970)));
  final seen = <String>{}, out = <Agreement>[];
  for (final a in mine) {
    if (!seen.add((a.recipientId ?? a.recipient?.id)!)) continue;
    out.add(a);
    if (out.length == max) break;
  }
  return out;
}

/// "Pay again": one tap starts a new deal with a seller [me] paid before. Their number never reaches the phone: the
/// server locks the new link to it (shared/pay-again.ts).
class HomePayAgain extends ConsumerWidget {
  const HomePayAgain({super.key, required this.finished, required this.me});
  final List<Agreement> finished;
  final User me;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final people = payAgainCandidates(finished, me.id);
    if (people.isEmpty) return const SizedBox.shrink();
    const tints = [(AppColors.brandTint, AppColors.brandDeep), (AppColors.successLight, AppColors.success), (AppColors.surfaceSoft, AppColors.secondary)];
    return Column(key: const Key('home-pay-again'), crossAxisAlignment: CrossAxisAlignment.start, children: [
      Text(tr.dhxPayAgain, style: context.typo.bodyMedium.copyWith(fontSize: 15, fontWeight: FontWeight.w600, color: AppColors.grey1000)),
      const Gap(10),
      Row(children: [
        for (final (i, a) in people.indexed) ...[
          if (i > 0) const Gap(10),
          Builder(builder: (context) {
            final name = shortPersonName(a.counterpartyName(me));
            final (bg, fg) = tints[i % tints.length];
            return InkWell(
              key: ValueKey('payAgain:${a.id}'),
              borderRadius: BorderRadius.circular(14),
              onTap: () => guestGuard(context, ref, () => Navigator.of(context).push(MaterialPageRoute<void>(
                  builder: (_) => CreateAgreementScreen(type: AgreementType.send, prefill: CreateAgreementPrefill(againOf: a.id, againName: name))))),
              child: SizedBox(
                width: 76,
                child: Column(children: [
                  CircleAvatar(radius: 24, backgroundColor: bg,
                      child: Text(name.isEmpty ? '·' : name[0].toUpperCase(), style: context.typo.bodyMedium.copyWith(fontWeight: FontWeight.w700, color: fg))),
                  const Gap(6),
                  Text(name, maxLines: 1, overflow: TextOverflow.ellipsis, textAlign: TextAlign.center,
                      style: context.typo.labelSmall.copyWith(fontSize: 12, fontWeight: FontWeight.w600, color: AppColors.grey1000)),
                ]),
              ),
            );
          }),
        ],
      ]),
    ]);
  }
}

/// "Your AI agents" under More: what each does, leading to what exists today and saying "Coming soon" for the rest.
class HomeAgents extends ConsumerWidget {
  const HomeAgents({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    Widget row(String key, PhosphorIconData icon, String title, String sub, VoidCallback? onTap) => InkWell(
          key: ValueKey('home-agent-$key'),
          onTap: onTap,
          child: Padding(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 12),
            child: Row(children: [
              Container(
                width: 36, height: 36,
                decoration: BoxDecoration(color: AppColors.brandTint, borderRadius: BorderRadius.circular(10)),
                child: Center(child: PhosphorIcon(icon, size: 18, color: AppColors.brandDeep)),
              ),
              const Gap(12),
              Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(title, style: context.typo.bodyMedium.copyWith(fontSize: 14, fontWeight: FontWeight.w600, color: AppColors.grey1000)),
                const Gap(2),
                Text(sub, style: context.typo.bodySmall.copyWith(fontSize: 12, height: 1.3, color: AppColors.grey600)),
              ])),
              const Gap(8),
              if (onTap == null)
                Container(
                  padding: const EdgeInsets.symmetric(horizontal: 8, vertical: 3),
                  decoration: BoxDecoration(color: AppColors.amberTint, borderRadius: BorderRadius.circular(8)),
                  child: Text(tr.dhxComingSoon, style: context.typo.labelSmall.copyWith(fontSize: 11, fontWeight: FontWeight.w600, color: AppColors.amberText)),
                )
              else
                const PhosphorIcon(PhosphorIconsBold.caretRight, size: 14, color: AppColors.secondary),
            ]),
          ),
        );
    Future<void> tool(String key) async {
      await tools.loadLibrary();
      if (context.mounted) tools.openBusinessTool(context, key);
    }

    final rows = [
      // Ava answering a seller's buyers on WhatsApp isn't built (the WhatsApp line today is the customer's own chat).
      row('sales', PhosphorIconsFill.whatsappLogo, tr.dhxAgentSales, tr.dhxAgentSalesSub, null),
      row('helper', PhosphorIconsFill.chatCircleDots, tr.dhxAgentHelper, tr.dhxAgentHelperSub, () => HelpSupportRoute().push(context)),
      row('growth', PhosphorIconsBold.chartLineUp, tr.dhxAgentGrowth, tr.dhxAgentGrowthSub, () => guestGuard(context, ref, () => tool('promote'))),
      row('autopilot', PhosphorIconsBold.robot, tr.dhxAgentAuto, tr.dhxAgentAutoSub, () => guestGuard(context, ref, () => tool('auto'))),
    ];
    return Column(key: const Key('home-agents'), crossAxisAlignment: CrossAxisAlignment.stretch, children: [
      Row(children: [
        const PhosphorIcon(PhosphorIconsFill.sparkle, size: 16, color: AppColors.brandDeep),
        const Gap(6),
        Text(tr.dhxAgentsTitle, style: context.typo.bodyMedium.copyWith(fontSize: 15, fontWeight: FontWeight.w600, color: AppColors.grey1000)),
      ]),
      const Gap(10),
      DecoratedBox(
        decoration: BoxDecoration(color: context.color.white, borderRadius: BorderRadius.circular(18), border: Border.all(color: AppColors.border)),
        child: Column(children: [
          for (final (i, r) in rows.indexed) ...[
            if (i > 0) const Divider(height: 1, thickness: 1, color: AppColors.surfaceSoft),
            r,
          ],
        ]),
      ),
    ]);
  }
}
