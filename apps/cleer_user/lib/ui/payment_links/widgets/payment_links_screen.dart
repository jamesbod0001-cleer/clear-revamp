import 'package:cleer/domain/providers/payment_link/payment_link_provider.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/payment_links/widgets/create_payment_link_sheet.dart';
import 'package:cleer/ui/preview/guest_gate.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:intl/intl.dart';
import 'package:phosphor_flutter/phosphor_flutter.dart';

/// Route: PaymentLinksRoute (/profile/payment_links)
class PaymentLinksScreen extends ConsumerWidget {
  const PaymentLinksScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final links = ref.watch(userPaymentLinksProvider).value ?? const [];
    final n = NumberFormat.compact();
    return Scaffold(
      backgroundColor: const Color(0xFFF6F7F9),
      appBar: AppBar(title: const Text('Payment links'), backgroundColor: const Color(0xFFF6F7F9)),
      body: ListView(padding: const EdgeInsets.fromLTRB(16, 8, 16, 32), children: [
        Container(
          padding: const EdgeInsets.all(18),
          decoration: BoxDecoration(color: context.color.secondary, borderRadius: BorderRadius.circular(22)),
          child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
            Row(children: [
              _Stat('${links.length}', 'Active links'),
              _Stat(n.format(links.fold<int>(0, (t, l) => t + l.views)), 'Views'),
              _Stat('${links.fold<int>(0, (t, l) => t + l.paidCount)}', 'Paid'),
            ]),
            const Gap(14),
            Text('Buyers pay through your link. The money goes into escrow and is released to you when they confirm delivery.',
                style: context.typo.bodySmall.copyWith(color: context.color.blue200)),
            const Gap(14),
            SizedBox(
              width: double.infinity,
              child: FilledButton.icon(
                onPressed: () => guestGuard(context, ref, () => CreatePaymentLinkSheet.show(context)),
                icon: PhosphorIcon(PhosphorIcons.plus(PhosphorIconsStyle.bold)),
                label: const Text('Create payment link'),
              ),
            ),
          ]),
        ),
        const Gap(20),
        Text('Your links', style: context.typo.titleMedium),
        const Gap(12),
        for (final l in links) ...[
          Material(
            color: context.color.white,
            shape: RoundedRectangleBorder(borderRadius: BorderRadius.circular(18), side: BorderSide(color: context.color.outline)),
            child: ListTile(
              onTap: () => PaymentLinkDetailRoute(linkId: l.id, $extra: l).push(context),
              contentPadding: const EdgeInsets.symmetric(horizontal: 14, vertical: 6),
              leading: CircleAvatar(backgroundColor: context.color.infoLight, child: PhosphorIcon(PhosphorIcons.linkSimple(PhosphorIconsStyle.duotone), color: context.color.secondary)),
              title: Text(l.title, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.typo.titleSmall),
              subtitle: Text('${l.views} views · ${l.paidCount} paid', style: context.typo.bodySmall),
              trailing: Text(l.amount == null ? 'Open' : '₦${NumberFormat('#,##0').format(l.amount)}', style: context.typo.titleSmall),
            ),
          ),
          const Gap(10),
        ],
      ]),
    );
  }
}

class _Stat extends StatelessWidget {
  const _Stat(this.v, this.k);
  final String v;
  final String k;
  @override
  Widget build(BuildContext context) => Expanded(
        child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Text(v, style: context.typo.titleLarge.copyWith(color: context.color.background)),
          Text(k, style: context.typo.bodySmall.copyWith(color: context.color.blue300)),
        ]),
      );
}
