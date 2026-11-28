import 'package:cleer_core/config/app_config.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer/ui/core/localization/tr.dart';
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
import 'package:cleer_ui/icons/cleer_icons.dart';

/// PUBLIC buyer checkout — /p/:handle/:slug (works on web + deep link, like AcceptAgreementRoute).
/// Fixed-price links go to payment. Open-amount links ask the seller to confirm first.
/// Buyers without an account are sent
/// to CreateAccountRoute(redirectTo: this location) first.
class PaymentLinkCheckoutScreen extends HookConsumerWidget {
  const PaymentLinkCheckoutScreen({super.key, required this.handle, required this.slug});
  final String handle;
  final String slug;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(publicPaymentLinkProvider(handle, slug));
    final buyerAmt = useTextEditingController();
    final purpose = useTextEditingController();
    useListenable(buyerAmt);
    useListenable(purpose);
    final busy = useState(false);
    final fmt = NumberFormat('#,##0');

    return Scaffold(
      backgroundColor: AppColors.surfaceMuted,
      appBar: AppBar(title: Text(tr.paymentLinkAppBarTitle(AppConfig.publicHost, handle, slug), style: context.typo.bodySmall), centerTitle: true),
      body: async.when(
        loading: () => const Center(child: CircularProgressIndicator()),
        error: (_, _) => Center(child: Text(tr.thisLinkIsnTAvailable)),
        data: (link) {
          if (link == null || !link.active) return Center(child: Text(tr.thisLinkIsNoLongerActive));
          final openAmount = link.amount == null;
          final serviceMonth = DateTime.tryParse('${link.retainerMonth}-01');
          final purposeText = purpose.text.trim();
          final amount = link.amount ?? (double.tryParse(buyerAmt.text.replaceAll(',', '')) ?? 0);
          // The growth action enforces the same cap before creating an agreement.
          final overOpenLinkLimit = openAmount && amount > 500000;
          final ok = amount.isFinite && amount >= 100 && !overOpenLinkLimit
              && (!openAmount || purposeText.length >= 4)
              && (!link.monthlyRetainer || serviceMonth != null);
          return ListView(padding: const EdgeInsets.fromLTRB(16, 16, 16, 32), children: [
            if (link.seller != null) ...[
              Container(
                padding: const EdgeInsets.all(14),
                decoration: BoxDecoration(color: context.color.white, borderRadius: BorderRadius.circular(16), border: Border.all(color: context.color.outline)),
                child: Row(children: [
                  CircleAvatar(backgroundColor: context.color.grayComponent, child: Text(link.seller!.name.characters.first)),
                  const Gap(12),
                  Expanded(child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                    Row(children: [Flexible(child: Text(link.seller!.business ?? link.seller!.name, style: context.typo.titleSmall)), if (link.seller!.verified) ...[const Gap(4), PhosphorIcon(PhosphorIconsFill.sealCheck, size: 16, color: context.color.primary)]]),
                    Text('${link.seller!.completed} completed${link.seller!.trust != null ? tr.trust51794('${link.seller!.trust}') : ''}${link.seller!.verified ? tr.ninVerified58b98 : ''}', style: context.typo.bodySmall),
                  ])),
                ]),
              ),
              const Gap(12),
            ],
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(color: context.color.white, borderRadius: BorderRadius.circular(20), border: Border.all(color: context.color.outline)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
                Text(tr.youRePayingFor, style: context.typo.bodySmall.copyWith(color: context.color.grey600)),
                const Gap(4),
                Text(link.title, style: context.typo.titleLarge),
                if (serviceMonth != null) ...[
                  const Gap(6),
                  Text(tr.businessRetainerFor(DateFormat('MMMM yyyy').format(serviceMonth))),
                  Text(tr.businessRetainerBuyerHelp),
                ],
                const Gap(8),
                if (link.amount != null)
                  Text('₦${fmt.format(link.amount)}', style: context.typo.headlineMedium.copyWith(color: context.color.secondary))
                else ...[
                  TextField(
                    controller: buyerAmt,
                    enabled: !busy.value,
                    keyboardType: TextInputType.number,
                    inputFormatters: [FilteringTextInputFormatter.digitsOnly],
                    style: context.typo.headlineSmall,
                    decoration: InputDecoration(
                      prefixText: '₦ ',
                      hintText: tr.enterAmount,
                      errorText: overOpenLinkLimit ? tr.businessOpenLinkLimit : null,
                      errorMaxLines: 3,
                    ),
                  ),
                  const Gap(12),
                  TextField(
                    controller: purpose,
                    enabled: !busy.value,
                    maxLength: 80,
                    decoration: InputDecoration(labelText: tr.businessPaymentPurpose),
                  ),
                  Text(tr.businessConfirmAmountInfo, style: context.typo.bodySmall),
                ],
              ]),
            ),
            const Gap(16),
            Container(
              padding: const EdgeInsets.all(16),
              decoration: BoxDecoration(color: context.color.successLight, borderRadius: BorderRadius.circular(20), border: Border.all(color: context.color.green200)),
              child: Column(crossAxisAlignment: CrossAxisAlignment.start, spacing: 10, children: [
                Row(children: [
                  PhosphorIcon(PhosphorIconsFill.shieldCheck, color: context.color.green700, size: 18),
                  Gap(6),
                  Text(tr.howYouReProtected, style: context.typo.titleSmall),
                ]),
                for (final t in [
                  tr.t1YouPayIntoCleerEscrow,
                  if (link.monthlyRetainer)
                    tr.businessRetainerReleaseHelp
                  else ...[
                    tr.t2TheSellerShipsAndCan,
                    tr.t3CheckItWhenItArrives,
                  ],
                ])
                  Text(t, style: context.typo.bodySmall.copyWith(color: context.color.green850)),
              ]),
            ),
            const Gap(12),
            Text(tr.businessBuyerPaymentSafety, style: context.typo.bodySmall),
            const Gap(20),
            FilledButton.icon(
              onPressed: ok && !busy.value
                  ? () async {
                      if (busy.value) return;
                      final here = GoRouterState.of(context).uri.toString();
                      if (ref.read(userProfileProvider).value == null) { CreateAccountRoute(redirectTo: here).go(context); return; }
                      busy.value = true;
                      try {
                        if (!link.monthlyRetainer && !await ensureWithinLimit(context, ref, amount)) return;
                        if (!context.mounted) return;
                        final id = await createAgreementFromLink(
                          ref.read(growthRepositoryProvider),
                          link.id,
                          amount,
                          purpose: openAmount ? purposeText : null,
                          retainerMonth: link.retainerMonth,
                        );
                        if (context.mounted) AgreementDetailsRoute(id: id).go(context);
                      } catch (e) {
                        if (context.mounted && failureCode(e) == 'RETAINER_MONTH_CHANGED') {
                          ref.invalidate(publicPaymentLinkProvider(handle, slug));
                        }
                        if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(e))));
                      } finally {
                        if (context.mounted) busy.value = false;
                      }
                    }
                  : null,
              icon: PhosphorIcon(PhosphorIconsBold.lockSimple),
              label: Text(
                busy.value
                    ? (openAmount ? tr.businessSendingAmount : tr.businessPreparingCheckout)
                    : link.monthlyRetainer
                    ? tr.businessOpenMonth
                    : openAmount
                    ? tr.businessSendAmount
                    : ok
                    ? tr.payIntoEscrow4ec35(fmt.format(amount * 1.02))
                    : tr.enterAnAmountToPay,
              ),
            ),
            const Gap(8),
            Center(child: Text(tr.businessCheckoutMethods, style: context.typo.bodySmall.copyWith(color: context.color.grey500))),
            if (link.monthlyRetainer && ref.watch(userProfileProvider).value != null) ...[
              const Gap(16),
              _RetainerReminderToggle(linkId: link.id),
            ],
          ]);
        },
      ),
    );
  }
}


final _retainerReminderProvider = FutureProvider.autoDispose.family<bool, String>((ref, linkId) async {
  final buyer = ref.watch(userProfileProvider).value;
  if (buyer == null) return false;
  final result = await runGrowth(ref.watch(growthRepositoryProvider), 'retainerReminderStatus', {'linkId': linkId});
  return result['enabled'] == true;
});

class _RetainerReminderToggle extends HookConsumerWidget {
  const _RetainerReminderToggle({required this.linkId});
  final String linkId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final provider = _retainerReminderProvider(linkId);
    final setting = ref.watch(provider);
    final saving = useState(false);
    return setting.when(
      loading: () => const LinearProgressIndicator(),
      error: (_, _) => TextButton(
        onPressed: () => ref.invalidate(provider),
        child: Text(tr.businessRetryRetainerReminder),
      ),
      data: (enabled) => SwitchListTile(
        contentPadding: EdgeInsets.zero,
        value: enabled,
        title: Text(tr.businessRetainerReminder),
        subtitle: Text(tr.businessRetainerReminderHelp),
        onChanged: saving.value ? null : (value) async {
          if (saving.value) return;
          saving.value = true;
          try {
            await runGrowth(ref.read(growthRepositoryProvider),
              value ? 'startRetainerReminder' : 'stopRetainerReminder', {'linkId': linkId});
            if (context.mounted) ref.invalidate(provider);
          } catch (error) {
            if (context.mounted) {
              ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(error))));
            }
          } finally {
            if (context.mounted) saving.value = false;
          }
        },
      ),
    );
  }
}
