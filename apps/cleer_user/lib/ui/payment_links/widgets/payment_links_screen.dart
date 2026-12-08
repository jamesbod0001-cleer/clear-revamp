import 'package:cleer/ui/core/widgets/request_failure_view.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/domain/providers/payment_link/payment_link_provider.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/payment_links/widgets/create_payment_link_sheet.dart';
import 'package:cleer/ui/preview/guest_gate.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:flutter/material.dart';
import 'package:cleer/ui/payment_links/pay_code/pay_code_guard_screens.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';

/// Route: PaymentLinksRoute (/profile/payment_links)
class PaymentLinksScreen extends ConsumerWidget {
  const PaymentLinksScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final result = ref.watch(userPaymentLinksProvider);
    if (result.hasError || (result.isLoading && !result.hasValue)) {
      return Scaffold(
        appBar: AppBar(title: Text(tr.paymentLinks)),
        body: result.hasError
            ? RequestFailureView(
                error: result.error!,
                onRetry: () => ref.invalidate(userPaymentLinksProvider),
              )
            : const Center(child: CircularProgressIndicator(color: AppColors.brandDeep)),
      );
    }
    final links = result.value ?? const [];
    final n = NumberFormat.compact();
    return Scaffold(
      backgroundColor: AppColors.surfaceMuted,
      appBar: AppBar(
        title: Text(tr.paymentLinks),
        backgroundColor: AppColors.surfaceMuted,
      ),
      body: ListView(
        padding: const EdgeInsets.fromLTRB(16, 8, 16, 32),
        children: [
          Container(
            padding: const EdgeInsets.all(18),
            decoration: HeroCard.decoration(radius: 22),
            child: OnMint(child: Column(
              crossAxisAlignment: CrossAxisAlignment.start,
              children: [
                Row(
                  children: [
                    _Stat(
                      '${links.where((link) => link.active).length}',
                      tr.activeLinks,
                    ),
                    _Stat(
                      n.format(links.fold<int>(0, (t, l) => t + l.views)),
                      tr.views,
                    ),
                    _Stat(
                      '${links.fold<int>(0, (t, l) => t + l.paidCount)}',
                      tr.paid,
                    ),
                  ],
                ),
                const Gap(14),
                Text(
                  tr.buyersPayThroughYourLinkThe,
                  style: context.typo.bodySmall.copyWith(
                    color: AppColors.onHeroSoft,
                  ),
                ),
                const Gap(14),
                SizedBox(
                  width: double.infinity,
                  child: FilledButton.icon(
                    onPressed: () => guestGuard(
                      context,
                      ref,
                      () => CreatePaymentLinkSheet.show(context),
                    ),
                    icon: PhosphorIcon(
                      PhosphorIconsBold.plus,
                    ),
                    label: Text(tr.createPaymentLink),
                  ),
                ),
              ],
            )),
          ),
          const Gap(20),
          Row(children: [
            Expanded(child: Text(tr.yourLinks, style: context.typo.titleMedium)),
            TextButton(
              key: const Key('links-pay-code-limits'),
              onPressed: () => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => const PayCodeLimitsScreen())),
              child: Text(tr.sellGuardLimitsHeading),
            ),
          ]),
          const Gap(12),
          if (links.isEmpty)
            Text(
              tr.payLinksEmpty,
              style: context.typo.bodyMedium.copyWith(
                color: context.color.grey600,
              ),
            ),
          for (final l in links) ...[
            Material(
              color: context.color.white,
              shape: RoundedRectangleBorder(
                borderRadius: BorderRadius.circular(18),
                side: BorderSide(color: context.color.outline),
              ),
              child: ListTile(
                onTap: () => PaymentLinkDetailRoute(
                  linkId: l.id,
                  $extra: l,
                ).push(context),
                contentPadding: const EdgeInsets.symmetric(
                  horizontal: 14,
                  vertical: 6,
                ),
                leading: CircleAvatar(
                  backgroundColor: context.color.infoLight,
                  child: PhosphorIcon(
                    PhosphorIconsDuotone.linkSimple,
                    color: context.color.secondary,
                  ),
                ),
                title: Text(
                  l.title,
                  maxLines: 1,
                  overflow: TextOverflow.ellipsis,
                  style: context.typo.titleSmall,
                ),
                subtitle: Text(
                  [
                    if (!l.active) tr.payLinkOff,
                    ?l.payCode,
                    if (l.guardState != null && !l.payCodeIsOpen) tr.sellGuardNotOpenShort,
                    if (l.monthlyRetainer) tr.businessMonthlyRetainer,
                    tr.viewsPaid('${l.views}', '${l.paidCount}'),
                  ].join(' · '),
                  style: context.typo.bodySmall,
                ),
                trailing: Text(
                  l.amount == null
                      ? tr.open
                      : '₦${NumberFormat('#,##0').format(l.amount)}',
                  style: context.typo.titleSmall,
                ),
              ),
            ),
            const Gap(10),
          ],
        ],
      ),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat(this.v, this.k);
  final String v;
  final String k;
  @override
  Widget build(BuildContext context) => Expanded(
    child: Column(
      crossAxisAlignment: CrossAxisAlignment.start,
      children: [
        Text(
          v,
          style: context.typo.titleLarge.copyWith(
            color: AppColors.onHero,
          ),
        ),
        Text(
          k,
          style: context.typo.bodySmall.copyWith(color: AppColors.onHeroSoft),
        ),
      ],
    ),
  );
}
