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
            decoration: const BoxDecoration(color: AppColors.secondary, shape: BoxShape.circle),
            child: Text('$n', style: context.typo.labelMedium.copyWith(color: Colors.white, fontWeight: FontWeight.w700)),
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
            decoration: BoxDecoration(color: AppColors.secondary, borderRadius: BorderRadius.circular(20)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Container(
                width: 48,
                height: 48,
                decoration: BoxDecoration(color: AppColors.primary, borderRadius: BorderRadius.circular(14)),
                child: const Center(child: PhosphorIcon(PhosphorIconsFill.shieldCheck, size: 26, color: AppColors.secondary)),
              ),
              const Gap(14),
              Text(tr.trustGuaranteeHead, style: context.typo.headlineSmall.copyWith(color: Colors.white, height: 1.15)),
              Text(tr.trustGuaranteeHead2, style: context.typo.headlineSmall.copyWith(color: AppColors.primary, height: 1.15)),
              const Gap(10),
              Text(tr.trustGuaranteeCap(naira(CleerRules.guaranteeCapPerDeal)), style: context.typo.bodyMedium.copyWith(color: AppColors.blue200)),
            ]),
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
        ],
        bottom: KitPrimaryButton(label: tr.trustGuaranteeClaim, navy: true, icon: PhosphorIconsBold.chatCircleText, onPressed: () => HelpSupportRoute().push(context)),
      );
}

final cleerNumbersProvider = FutureProvider.autoDispose<Map<String, dynamic>>((ref) async {
  final r = await runPublic(ref.watch(growthRepositoryProvider), 'cleerNumbers', const {});
  if (r is! Map) throw StateError('unavailable');
  return Map<String, dynamic>.from(r);
});

/// Profile → Trust & safety → Cleer in numbers. Real totals from the backend, never placeholders.
class CleerNumbersScreen extends ConsumerWidget {
  const CleerNumbersScreen({super.key});
  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final numbers = ref.watch(cleerNumbersProvider);
    final n = NumberFormat('#,##0');
    num v(Map<String, dynamic> m, String k) => (m[k] as num?) ?? 0;
    return _page(tr.trustNumbers, [
      numbers.when(
        loading: () => const Padding(padding: EdgeInsets.all(40), child: Center(child: CircularProgressIndicator(color: AppColors.secondary))),
        error: (_, _) => KitBanner(tone: KitTone.bad, text: tr.trustNumbersUnavailable, action: tr.businessRetry, onAction: () => ref.invalidate(cleerNumbersProvider)),
        data: (m) => Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
          Container(
            padding: const EdgeInsets.all(18),
            decoration: BoxDecoration(color: AppColors.secondary, borderRadius: BorderRadius.circular(20)),
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Row(children: [
                const PhosphorIcon(PhosphorIconsFill.broadcast, size: 16, color: AppColors.primary),
                const Gap(6),
                Text(tr.trustNumbersLive, style: context.typo.labelSmall.copyWith(color: AppColors.primary, fontWeight: FontWeight.w700)),
              ]),
              const Gap(12),
              Text(n.format(v(m, 'completedDeals')), style: context.typo.headlineLarge.copyWith(color: Colors.white, fontWeight: FontWeight.w700)),
              Text(tr.trustNumbersDeals, style: context.typo.bodyMedium.copyWith(color: AppColors.blue200)),
            ]),
          ),
          const Gap(10),
          for (final (icon, label, value) in [
            (PhosphorIconsFill.bank, tr.trustNumbersPaid, naira(v(m, 'paidOut'))),
            (PhosphorIconsFill.lockSimple, tr.trustNumbersHeld, naira(v(m, 'heldNow'))),
            (PhosphorIconsFill.handshake, tr.trustNumbersOpen, n.format(v(m, 'openDeals'))),
            (PhosphorIconsFill.usersThree, tr.trustNumbersPeople, n.format(v(m, 'people'))),
            (PhosphorIconsFill.scales, tr.trustNumbersDisputes, n.format(v(m, 'openDisputes'))),
          ])
            Padding(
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
            ),
          const Gap(6),
          KitBanner(icon: PhosphorIconsFill.info, text: tr.trustNumbersHonest),
        ]),
      ),
    ]);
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
          const KitIconBox(PhosphorIconsFill.shieldStar, bg: AppColors.secondary, fg: AppColors.primary, size: 46),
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
