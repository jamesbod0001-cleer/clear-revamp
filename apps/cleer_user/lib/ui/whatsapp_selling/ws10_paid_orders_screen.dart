import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/common/flow_page.dart';
import 'package:cleer/ui/core/format/naira.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/whatsapp_selling/ws11_routes.dart';
import 'package:cleer/ui/whatsapp_selling/ws7_desk_data.dart';
import 'package:cleer/ui/whatsapp_selling/ws7_desk_widgets.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:cleer_ui/themes/theme_utils.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:flutter/material.dart';
import 'package:gap/gap.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// ws10 · Orders: paid orders that came from WhatsApp, each opening its deal.
class WsPaidOrdersScreen extends ConsumerWidget {
  const WsPaidOrdersScreen({super.key});

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final async = ref.watch(wsOrdersProvider);
    return FlowPage(
      title: tr.ws7xOrdersTitle,
      showLanguage: false,
      onBack: wsBack(context, wsMorePath),
      children: [
        KitNote(text: tr.ws7xOrdersSub),
        const Gap(14),
        ...async.when(
          loading: () => [wsLoading()],
          error: (e, _) => [wsFailed(e, () => ref.invalidate(wsOrdersProvider))],
          data: (orders) => orders.isEmpty
              ? [WsEmpty(icon: PhosphorIconsFill.package, title: tr.ws7xOrdersEmpty, body: tr.ws7xOrdersEmptySub)]
              : [for (final o in orders) _OrderCard(order: o)],
        ),
      ],
    );
  }
}

/// The deal's state, in the words the app uses for deals.
(String, KitTone) wsOrderStatus(String status) => switch (status) {
      'FUNDED' => (tr.ws7xStatusPaid, KitTone.good),
      'IN_PROGRESS' => (tr.ws7xStatusInProgress, KitTone.good),
      'READY_FOR_RELEASE' => (tr.ws7xStatusDelivered, KitTone.info),
      'PROCESSING_RELEASE' => (tr.ws7xStatusReleasing, KitTone.info),
      'RELEASED' => (tr.ws7xStatusDone, KitTone.neutral),
      'DISPUTED' => (tr.ws7xStatusProblem, KitTone.bad),
      _ => (tr.ws7xStatusPaid, KitTone.good),
    };

/// Where the parcel is, from the delivery's state.
String wsDeliveryState(String? delivery) => switch (delivery) {
      null || '' => tr.ws7xDeliveryNone,
      'CREATED' => tr.ws7xDeliveryWaiting,
      'BOOKED' => tr.ws7xDeliveryBooked,
      'PICKED_UP' || 'IN_TRANSIT' || 'AT_PARK' || 'OUT_FOR_DELIVERY' => tr.ws7xDeliveryOnTheWay,
      'DELIVERED' || 'CONFIRMED' => tr.ws7xDeliveryDelivered,
      'ISSUE' || 'FAILED' => tr.ws7xDeliveryIssue,
      'CANCELLED' => tr.ws7xDeliveryCancelled,
      'RETURNING' || 'RETURNED' => tr.ws7xDeliveryReturning,
      _ => tr.ws7xDeliveryNone,
    };

class _OrderCard extends StatelessWidget {
  const _OrderCard({required this.order});
  final WsOrder order;
  @override
  Widget build(BuildContext context) {
    final (status, tone) = wsOrderStatus(order.status);
    return Padding(
      padding: const EdgeInsets.only(bottom: 12),
      child: KitCard(
        key: Key('ws10-order-${order.id}'),
        onTap: () => AgreementDetailsRoute(id: order.id).push<void>(context),
        child: Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          const KitIconBox(PhosphorIconsBold.package, size: 38),
          const Gap(12),
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(order.item, style: context.typo.labelMedium.copyWith(fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.grey1000)),
              const Gap(2),
              Text(tr.ws7xOrderLine(order.shortCode, order.buyer), style: context.typo.bodySmall.copyWith(color: AppColors.grey600)),
              const Gap(8),
              Wrap(spacing: 6, runSpacing: 6, children: [
                KitPill(status, tone: tone),
                KitPill(wsDeliveryState(order.delivery), tone: KitTone.neutral, icon: PhosphorIconsBold.truck),
              ]),
            ]),
          ),
          const Gap(8),
          Text(naira(order.amount), style: context.typo.labelMedium.copyWith(fontSize: 15, fontWeight: FontWeight.w700, color: AppColors.success)),
        ]),
      ),
    );
  }
}
