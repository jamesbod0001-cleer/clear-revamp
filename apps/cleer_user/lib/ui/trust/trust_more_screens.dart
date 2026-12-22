import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/kyc/widgets/limit_gate.dart' show naira;
import 'package:cleer/ui/preview/guest_gate.dart';
import 'package:cleer_api/cleer_api.dart' show growthRepositoryProvider;
import 'package:cleer_core/config/cleer_rules.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';

Widget _page(String title, List<Widget> children, {Widget? bottom}) => Scaffold(
      backgroundColor: AppColors.surfaceMuted,
      appBar: AppBar(title: Text(title), backgroundColor: AppColors.surfaceMuted),
      bottomNavigationBar: bottom == null
          ? null
          : SafeArea(
              child: Center(
                heightFactor: 1,
                child: ConstrainedBox(
                  constraints: const BoxConstraints(maxWidth: 600),
                  child: Padding(padding: const EdgeInsets.fromLTRB(16, 8, 16, 12), child: bottom),
                ),
              ),
            ),
      body: Center(
        child: ConstrainedBox(
          constraints: const BoxConstraints(maxWidth: 600),
          child: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: children),
        ),
      ),
    );

class _Numbered extends StatelessWidget {
  const _Numbered(this.n, this.text);
  final int n;
  final String text;
  @override
  Widget build(BuildContext context) => Padding(
        padding: const EdgeInsets.symmetric(vertical: 8),
        child: Row(children: [
          Container(
            width: 30,
            height: 30,
            alignment: Alignment.center,
            decoration: const BoxDecoration(color: AppColors.brandTint, shape: BoxShape.circle),
            child: Text('$n', style: context.typo.labelMedium.copyWith(color: AppColors.brandDeep, fontWeight: FontWeight.w700)),
          ),
          const Gap(12),
          Expanded(child: Text(text, style: context.typo.labelMedium.copyWith(color: AppColors.grey1000, fontWeight: FontWeight.w600, height: 1.35))),
        ]),
      );
}

/// Profile → Trust & safety → Cleer guarantee. The cap comes from [CleerRules.guaranteeCapPerDeal].
class GuaranteeScreen extends StatelessWidget {
  const GuaranteeScreen({super.key});
  @override
  Widget build(BuildContext context) => _page(
        tr.trustGuarantee,
        [
          Container(
            padding: const EdgeInsets.all(18),
            decoration: HeroCard.decoration(radius: 20),
            child: OnMint(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(color: AppColors.onHeroTile, borderRadius: BorderRadius.circular(14)),
                child: const Center(child: PhosphorIcon(PhosphorIconsFill.shieldCheck, size: 26, color: AppColors.onHero)),
              ),
              const Gap(14),
              Text(tr.trustGuaranteeHead, style: context.typo.headlineSmall.copyWith(color: AppColors.onHero, height: 1.15)),
              Text(tr.trustGuaranteeHead2, style: context.typo.headlineSmall.copyWith(color: AppColors.onHero, height: 1.15)),
              const Gap(10),
              Text(tr.trustGuaranteeCap(naira(CleerRules.guaranteeCapPerDeal)), style: context.typo.bodyMedium.copyWith(color: AppColors.onHeroSoft)),
            ])),
          ),
          const Gap(16),
          KitLabel(tr.trustGuaranteeSteps),
          const Gap(6),
          KitCard(
            padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
            child: Column(children: [
              _Numbered(1, tr.trustGuaranteeStep1),
              const Divider(height: 1, color: AppColors.surfaceSoft),
              _Numbered(2, tr.trustGuaranteeStep2),
              const Divider(height: 1, color: AppColors.surfaceSoft),
              _Numbered(3, tr.trustGuaranteeStep3),
            ]),
          ),
          const Gap(12),
          KitBanner(tone: KitTone.good, icon: PhosphorIconsFill.storefront, title: tr.trustGuaranteeSellers, text: tr.trustGuaranteeSellersBody),
          const Gap(12),
          Text(tr.trustGuaranteeTerms, style: context.typo.bodySmall.copyWith(color: AppColors.grey600, height: 1.45)),
          Align(
            alignment: Alignment.centerLeft,
            child: TextButton(
              key: const Key('guarantee-terms'),
              style: TextButton.styleFrom(padding: EdgeInsets.zero),
              onPressed: () => const PolicyRoute(docKey: 'tos').push<void>(context),
              child: Text(tr.ckxFullTerms),
            ),
          ),
        ],
        bottom: KitPrimaryButton(label: tr.trustGuaranteeClaim, navy: true, icon: PhosphorIconsBold.chatCircleText, onPressed: () => HelpSupportRoute().push(context)),
      );
}

final cleerNumbersProvider = FutureProvider.autoDispose<Map<String, dynamic>>((ref) async {
  final r = await runPublic(ref.watch(growthRepositoryProvider), 'cleerNumbers', const {});
  if (r is! Map) throw StateError('unavailable');
  return Map<String, dynamic>.from(r);
});

/// Profile → Trust & safety → Cleer in numbers. Real totals from the backend, never placeholders. "This month" shows
/// only what the backend counts by month (deals started, money paid in, people joined, disputes); the rest is all time.
class CleerNumbersScreen extends HookConsumerWidget {
  const CleerNumbersScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final numbers = ref.watch(cleerNumbersProvider);
    final monthTab = useState(false);
    final n = NumberFormat('#,##0');
    num v(Map<String, dynamic> m, String k) => (m[k] as num?) ?? 0;
    Widget row(IconData icon, String label, String value, {Key? key}) => Padding(
          key: key,
          padding: const EdgeInsets.only(bottom: 8),
          child: KitCard(
            padding: const EdgeInsets.all(12),
            child: Row(children: [
              KitIconBox(icon, size: 38),
              const Gap(12),
              Expanded(child: Text(label, style: context.typo.bodyMedium.copyWith(color: AppColors.grey800))),
              Text(value, style: context.typo.titleSmall.copyWith(color: AppColors.grey1000, fontWeight: FontWeight.w700)),
            ]),
          ),
        );
    Widget hero(String value, String label) => Container(
          padding: const EdgeInsets.all(18),
          decoration: HeroCard.decoration(radius: 20),
          child: OnMint(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              const PhosphorIcon(PhosphorIconsFill.broadcast, size: 16, color: AppColors.onHero),
              const Gap(6),
              Text(tr.trustNumbersLive, style: context.typo.labelSmall.copyWith(color: AppColors.onHero, fontWeight: FontWeight.w700)),
            ]),
            const Gap(12),
            Text(value, style: context.typo.headlineLarge.copyWith(color: AppColors.onHero, fontWeight: FontWeight.w700)),
            Text(label, style: context.typo.bodyMedium.copyWith(color: AppColors.onHeroSoft)),
          ])),
        );
    return _page(tr.trustNumbers, [
      numbers.when(
        loading: () => const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator(color: AppColors.brandDeep))),
        error: (_, _) => KitBanner(tone: KitTone.bad, text: tr.trustNumbersUnavailable, action: tr.businessRetry, onAction: () => ref.invalidate(cleerNumbersProvider)),
        data: (m) {
          final month = m['month'] is Map ? Map<String, dynamic>.from(m['month'] as Map) : null;
          final showMonth = monthTab.value && month != null;
          final disputes = disputeSplit(m, month: showMonth);
          return Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
            if (month != null) ...[
              KitSegments<bool>(
                key: const Key('numbers-tabs'),
                items: [(true, tr.ckxThisMonth, null), (false, tr.ckxAllTime, null)],
                value: monthTab.value,
                onChanged: (x) => monthTab.value = x,
              ),
              const Gap(12),
            ],
            if (showMonth) ...[
              hero(n.format(v(month, 'dealsStarted')), tr.ckxDealsStarted),
              const Gap(10),
              row(PhosphorIconsFill.lockSimple, tr.ckxPaidIn, naira(v(month, 'paidIn'))),
              row(PhosphorIconsFill.handshake, tr.ckxPaidDeals, n.format(v(month, 'paidDeals'))),
              row(PhosphorIconsFill.usersThree, tr.ckxNewPeople, n.format(v(month, 'newPeople'))),
            ] else ...[
              hero(n.format(v(m, 'completedDeals')), tr.trustNumbersDeals),
              const Gap(10),
              row(PhosphorIconsFill.bank, tr.trustNumbersPaid, naira(v(m, 'paidOut'))),
              row(PhosphorIconsFill.lockSimple, tr.trustNumbersHeld, naira(v(m, 'heldNow'))),
              row(PhosphorIconsFill.handshake, tr.trustNumbersOpen, n.format(v(m, 'openDeals'))),
              row(PhosphorIconsFill.usersThree, tr.trustNumbersPeople, n.format(v(m, 'people'))),
              row(PhosphorIconsFill.scales, tr.trustNumbersDisputes, n.format(v(m, 'openDisputes'))),
            ],
            if (disputes != null) ...[
              const Gap(6),
              KitLabel(tr.ckxDisputeOutcomes),
              const Gap(6),
              DisputeSplitCard(key: const Key('numbers-disputes'), split: disputes),
            ],
            const Gap(10),
            KitBanner(icon: PhosphorIconsFill.info, text: tr.trustNumbersHonest),
          ]);
        },
      ),
    ]);
  }
}

/// How disputes ended, as the backend counts them (public-lookup cleerNumbers → disputes). Null when nothing has
/// been decided in that period, so the card is left out rather than showing empty shares.
typedef DisputeSplit = ({int opened, int decided, int buyerPct, int sellerPct, int splitPct, double? medianHours, double? ratePct});

DisputeSplit? disputeSplit(Map<String, dynamic> m, {required bool month}) {
  final all = m['disputes'];
  if (all is! Map) return null;
  final d = all[month ? 'month' : 'allTime'];
  if (d is! Map || ((d['decided'] as num?) ?? 0) == 0) return null;
  final opened = ((d['opened'] as num?) ?? 0).toInt();
  final paid = month ? ((m['month'] as Map?)?['paidDeals'] as num?) : (m['paidDeals'] as num?);
  return (
    opened: opened,
    decided: (d['decided'] as num).toInt(),
    buyerPct: ((d['buyerPct'] as num?) ?? 0).toInt(),
    sellerPct: ((d['sellerPct'] as num?) ?? 0).toInt(),
    splitPct: ((d['splitPct'] as num?) ?? 0).toInt(),
    medianHours: (d['medianDecisionHours'] as num?)?.toDouble(),
    ratePct: paid == null || paid <= 0 ? null : (opened * 1000 / paid).round() / 10,
  );
}

class DisputeSplitCard extends StatelessWidget {
  const DisputeSplitCard({super.key, required this.split});
  final DisputeSplit split;
  @override
  Widget build(BuildContext context) {
    final s = split;
    Widget bar(String label, int pct, Color color) => Padding(
          padding: const EdgeInsets.only(bottom: 8),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              Expanded(child: Text(label, style: context.typo.bodySmall.copyWith(color: AppColors.grey800))),
              Text('$pct%', style: context.typo.labelMedium.copyWith(color: AppColors.grey1000, fontWeight: FontWeight.w700)),
            ]),
            const Gap(4),
            ClipRRect(
              borderRadius: BorderRadius.circular(4),
              child: LinearProgressIndicator(value: pct / 100, minHeight: 6, color: color, backgroundColor: AppColors.surfaceSoft),
            ),
          ]),
        );
    return KitCard(
      padding: const EdgeInsets.all(14),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        bar(tr.ckxForBuyer, s.buyerPct, AppColors.brandDeep),
        bar(tr.ckxForSeller, s.sellerPct, AppColors.grey600),
        bar(tr.ckxSplit, s.splitPct, AppColors.grey400),
        const Divider(height: 16, color: AppColors.surfaceSoft),
        Text(tr.ckxDisputesDecided(s.decided), style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
        if (s.ratePct != null) Text(tr.ckxDisputeRate(s.ratePct!.toString()), style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
        if (s.medianHours != null) Text(tr.ckxMedianDecision(s.medianHours!.round()), style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
      ]),
    );
  }
}

/// Profile → Trust & safety → Big deal protection. Sends a real call-back request into the support inbox.
class BigDealScreen extends HookConsumerWidget {
  const BigDealScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final kinds = [tr.trustBigDealKindLand, tr.trustBigDealKindCar, tr.trustBigDealKindStock, tr.trustBigDealKindOther];
    final kind = useState(kinds.first);
    final amount = useTextEditingController();
    final note = useTextEditingController();
    final busy = useState(false);
    final sent = useState(false);
    useListenable(amount);
    final value = double.tryParse(amount.text.replaceAll(',', '')) ?? 0;
    final ready = value >= 1000000 && !busy.value;

    Future<void> send() async {
      busy.value = true;
      try {
        await runGrowth(ref.read(growthRepositoryProvider), 'bigDealRequest', {'kind': kind.value, 'amount': value, 'note': note.text.trim()});
        if (context.mounted) sent.value = true;
      } catch (e) {
        if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(e))));
      } finally {
        if (context.mounted) busy.value = false;
      }
    }

    return _page(
      tr.trustBigDeal,
      [
        Row(children: [
          const KitIconBox(PhosphorIconsFill.shieldStar, bg: AppColors.brandTint, fg: AppColors.brandDeep, size: 46),
          const Gap(12),
          Expanded(child: Text(tr.trustBigDealHead, style: context.typo.titleMedium.copyWith(color: AppColors.grey1000))),
        ]),
        const Gap(10),
        Text(tr.trustBigDealBody, style: context.typo.bodyMedium.copyWith(color: AppColors.grey800, height: 1.45)),
        const Gap(14),
        if (sent.value) ...[
          KitBanner(tone: KitTone.good, icon: PhosphorIconsFill.checkCircle, text: tr.trustBigDealSent, action: tr.trustBigDealOpenChat, onAction: () => HelpSupportRoute().push(context)),
        ] else ...[
          KitChips(children: [for (final k in kinds) KitChip(label: k, selected: kind.value == k, onTap: () => kind.value = k)]),
          const Gap(12),
          TextField(
            controller: amount,
            keyboardType: TextInputType.number,
            inputFormatters: [FilteringTextInputFormatter.digitsOnly, LengthLimitingTextInputFormatter(12)],
            decoration: InputDecoration(labelText: tr.trustBigDealAmount, helperText: tr.trustBigDealMin),
          ),
          const Gap(12),
          TextField(controller: note, maxLines: 3, maxLength: 500, decoration: InputDecoration(labelText: tr.trustBigDealNote)),
        ],
        const Gap(8),
        KitLabel(tr.trustBigDealYouGet),
        const Gap(6),
        KitCard(
          padding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
          child: Column(children: [
            _Numbered(1, tr.trustBigDealGet1),
            const Divider(height: 1, color: AppColors.surfaceSoft),
            _Numbered(2, tr.trustBigDealGet2),
            const Divider(height: 1, color: AppColors.surfaceSoft),
            _Numbered(3, tr.trustBigDealGet3),
          ]),
        ),
      ],
      bottom: sent.value
          ? null
          : KitPrimaryButton(
              label: tr.trustBigDealButton,
              navy: true,
              busy: busy.value,
              icon: PhosphorIconsBold.phoneCall,
              onPressed: ready ? () => guestGuard(context, ref, send) : null,
            ),
    );
  }
}
