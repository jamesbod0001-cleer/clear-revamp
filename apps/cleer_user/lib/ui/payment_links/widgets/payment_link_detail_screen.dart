import 'package:cleer/ui/core/widgets/dead_end.dart';
import 'package:cleer/ui/core/widgets/request_failure_view.dart';
import 'package:cleer/ui/payment_links/widgets/pay_via_cleer_guide.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart' show failureText;
import 'package:flutter_hooks/flutter_hooks.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:cleer_ui/themes/tokens/app_colors.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/domain/providers/payment_link/payment_link_provider.dart';
import 'package:cleer/routing/routes.dart';
import 'package:cleer_ui/cleer_ui.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:gap/gap.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:cleer/ui/core/widgets/share_text.dart';
import 'package:cleer/domain/providers/payment_link/pay_code_provider.dart';
import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/common/flow_page.dart';
import 'package:cleer/ui/core/format/naira.dart';
import 'package:cleer/ui/payment_links/pay_code/pay_code_common.dart';
import 'package:cleer/ui/payment_links/pay_code/pay_code_guard_screens.dart';
import 'package:cleer/ui/payment_links/pay_code/pay_kit_screens.dart';
import 'package:cleer_core/cleer_core.dart' show PayCodeState;

/// Pay-Link-Detail: one link's address, what it has brought in, the switch for new orders, and its pay code.
/// QR, share and "preview what buyers see"; the button, picture and video kit opens from "Add to your website or ad".
class PaymentLinkDetailScreen extends HookConsumerWidget {
  const PaymentLinkDetailScreen({super.key, required this.link});
  final PaymentLink link;

  String get embed => payButtonEmbed(link.url);

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final changing = useState(false);
    final active = useState(link.active);
    final status = ref.watch(payCodeStatusProvider(link.id)).value;
    void copy(String text, String msg) {
      Clipboard.setData(ClipboardData(text: text));
      ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(msg)));
    }
    void go(Widget page) => Navigator.of(context).push(MaterialPageRoute<void>(builder: (_) => page));

    final amount = link.amount == null ? tr.buyerSetsAmount : naira(link.amount!);
    final kind = link.monthlyRetainer ? tr.businessMonthlyRetainer : tr.sellDetailProduct;
    final state = status?.state ?? link.guardState;
    final sales = status?.sales;
    return FlowPage(
      title: tr.paymentLink,
      children: [
        Text(link.title, style: context.typo.headlineSmall.copyWith(fontWeight: FontWeight.w600, color: AppColors.grey1000)),
        Text('$amount · $kind', style: context.typo.bodyMedium.copyWith(color: AppColors.grey700)),
        const Gap(12),
        KitCard(
          child: Column(children: [
            Container(
              padding: const EdgeInsets.all(12),
              decoration: BoxDecoration(color: AppColors.brandTint, borderRadius: BorderRadius.circular(16)),
              child: QrImageView(data: link.url, size: 140, eyeStyle: const QrEyeStyle(color: AppColors.secondary), dataModuleStyle: const QrDataModuleStyle(color: AppColors.secondary)),
            ),
            const Gap(12),
            Row(children: [
              PhosphorIcon(PhosphorIconsBold.lockSimple, size: 16, color: context.color.green700),
              const Gap(8),
              Expanded(child: Text(link.url, maxLines: 1, overflow: TextOverflow.ellipsis, style: context.typo.bodySmall)),
              TextButton(key: const Key('detail-copy'), onPressed: () => copy(link.url, tr.linkCopied), child: Text(tr.copy)),
            ]),
          ]),
        ),
        const Gap(12),
        if (state != null && state != PayCodeState.live) ...[
          KitBanner(
            key: const Key('detail-pay-code-state'),
            tone: state == PayCodeState.paused || state == PayCodeState.rejected ? KitTone.bad : KitTone.warn,
            text: switch (state) {
              PayCodeState.review => tr.sellDetailInReview,
              PayCodeState.paused => tr.sellDetailPaused,
              PayCodeState.rejected => tr.sellDetailRejected,
              _ => tr.sellDetailNotOpen,
            },
            action: state == PayCodeState.review ? null : tr.sellDetailSeeChecks,
            onAction: () => go(TurnOnPayCodeScreen(linkId: link.id)),
          ),
          const Gap(12),
        ],
        for (final alert in status?.copyAlerts ?? const <CopyAlert>[]) ...[
          KitBanner(
            key: Key('detail-copy-alert-${alert.linkId}'),
            tone: KitTone.warn,
            title: tr.sellGuardCopiedHeading,
            text: tr.sellDetailCopyAlert('${alert.photos}'),
            action: tr.sellDetailSeeWhat,
            onAction: () => go(CopiedAdvertScreen(status: status!, alert: alert)),
          ),
          const Gap(12),
        ],
        for (final o in sales?.waiting ?? const <WaitingOrder>[]) ...[
          _NewOrderCard(order: o, title: link.title, payCode: status?.payCode),
          const Gap(12),
        ],
        KitCard(
          key: const Key('detail-figures'),
          child: Column(children: [
            FlowRow(tr.sellDetailPaidThrough, tr.sellDetailOrders(sales?.orders ?? link.paidCount)),
            FlowRow(tr.sellDetailReceived, sales == null ? '–' : naira(sales.received)),
            FlowRow(tr.sellDetailHeld, sales == null ? '–' : naira(sales.held), strong: true),
          ]),
        ),
        const Gap(4),
        KitSwitchRow(
          key: const Key('detail-active'),
          value: active.value,
          title: link.monthlyRetainer ? tr.businessRetainerLinkActive : tr.payLinkActiveTitle,
          subtitle: link.monthlyRetainer ? tr.businessRetainerSellerHelp : (active.value ? tr.payLinkActiveHelp : tr.payLinkPausedOutOfStock),
          onChanged: changing.value ? null : (value) async {
            if (changing.value) return;
            changing.value = true;
            try {
              await ref.read(userPaymentLinksProvider.notifier).setActive(link.id, value);
              if (context.mounted) active.value = value;
            } catch (error) {
              if (context.mounted) ScaffoldMessenger.of(context).showSnackBar(SnackBar(content: Text(failureText(error))));
            } finally {
              if (context.mounted) changing.value = false;
            }
          },
        ),
        const Gap(8),
        KitCard(
          key: const Key('detail-share'),
          onTap: () => shareText(context, tr.paySafelyWithCleerYourMoney(link.urlFrom(LinkChannel.status))),
          child: GuardCheckRow(title: tr.shareToWhatsappInstagram, subtitle: tr.sellDetailShareSub, tone: KitTone.info, icon: PhosphorIconsBold.shareNetwork),
        ),
        const Gap(8),
        KitCard(
          key: const Key('detail-kit'),
          onTap: () => go(PayButtonKitScreen(link: link)),
          child: GuardCheckRow(title: tr.addToYourWebsiteOrAd, subtitle: tr.sellDetailKitSub, tone: KitTone.info, icon: PhosphorIconsBold.code),
        ),
        const Gap(8),
        KitCard(
          key: const Key('detail-preview'),
          onTap: () => PaymentLinkCheckoutRoute(handle: link.handle, slug: link.slug).push(context),
          child: GuardCheckRow(title: tr.previewWhatBuyersSee, subtitle: tr.sellDetailPreviewSub, tone: KitTone.info, icon: PhosphorIconsBold.eye),
        ),
        if (sales != null && sales.byChannel.isNotEmpty) ...[
          FlowLabel(tr.sellDetailWhereFromMonth),
          KitCard(
            key: const Key('detail-channels'),
            child: Column(children: [
              for (final c in sales.byChannel)
                FlowRow('${channelName(c.channel, status?.payCode)} · ${tr.sellDetailOrders(c.orders)}', naira(c.amount)),
            ]),
          ),
          const Gap(8),
          KitNote(text: tr.sellDetailCleerCollects),
        ],
      ],
    );
  }
}

/// PayBtn-8: a new order from this link, paid and held, waiting for the seller to send it.
class _NewOrderCard extends StatelessWidget {
  const _NewOrderCard({required this.order, required this.title, this.payCode});
  final WaitingOrder order;
  final String title;
  final String? payCode;

  @override
  Widget build(BuildContext context) {
    final who = [order.buyerFirstName ?? tr.sellOrderABuyer, if ((order.area ?? '').isNotEmpty) order.area!].join(', ');
    final method = switch (order.method) {
      'RIDER' => tr.rider,
      'COURIER' => tr.courier,
      'BUS' => tr.bus,
      'MEETUP' => tr.meetup,
      'DIGITAL' => tr.digital,
      _ => null,
    };
    final chose = method == null ? null : (order.deliveryFee > 0 ? tr.sellOrderChosePaid(method, naira(order.deliveryFee)) : method);
    return KitCard(
      key: Key('detail-new-order-${order.id}'),
      child: Column(crossAxisAlignment: CrossAxisAlignment.stretch, children: [
        KitBanner(tone: KitTone.good, text: tr.sellOrderNewHeld),
        const Gap(10),
        Row(crossAxisAlignment: CrossAxisAlignment.start, children: [
          Expanded(
            child: Column(crossAxisAlignment: CrossAxisAlignment.start, children: [
              Text(title, style: context.typo.titleMedium.copyWith(fontWeight: FontWeight.w600, color: AppColors.grey1000)),
              Text('$who · ${cameFrom(order.channel, payCode)}', style: context.typo.bodySmall.copyWith(color: AppColors.grey700)),
            ]),
          ),
          // The item price: what the buyer paid less the delivery money, which goes to the rider or courier.
          Text(naira(order.amount - order.deliveryFee), style: context.typo.titleMedium.copyWith(fontWeight: FontWeight.w700, color: AppColors.grey1000)),
        ]),
        const Gap(8),
        if ((order.area ?? '').isNotEmpty) FlowRow(tr.shipDeliverTo, order.area!),
        if (chose != null) FlowRow(tr.sellOrderBuyerChose, chose),
        const Gap(10),
        KitPrimaryButton(key: Key('detail-send-${order.id}'), label: tr.buyBtnSendItem, onPressed: () => AgreementDetailsRoute(id: order.id).push(context)),
      ]),
    );
  }
}

/// How the buyer found this link, as a short phrase after their name ("came from your video").
String cameFrom(LinkChannel c, String? payCode) => switch (c) {
      LinkChannel.video => tr.sellCameVideo,
      LinkChannel.picture => tr.sellCamePicture,
      LinkChannel.website => tr.sellCameWebsite,
      LinkChannel.status => tr.sellCameStatus,
      LinkChannel.code => payCode == null ? tr.sellCameCodeOnly : tr.sellCameCode(payCode),
      LinkChannel.qr => tr.sellCameQr,
      LinkChannel.link => tr.sellCameLink,
    };

/// Where a sale came from, as the seller reads it.
String channelName(LinkChannel c, String? payCode) => switch (c) {
      LinkChannel.video => payCode == null ? tr.sellChannelVideo : tr.sellChannelVideoCode(payCode),
      LinkChannel.picture => tr.sellChannelPicture,
      LinkChannel.website => tr.sellChannelWebsite,
      LinkChannel.status => tr.sellChannelStatus,
      LinkChannel.code => tr.sellChannelCode,
      LinkChannel.qr => tr.sellChannelQr,
      LinkChannel.link => tr.sellChannelLink,
    };

/// The detail page opened by its address (a reload, a bookmark or a pasted link), where the link is not handed over in
/// memory. It waits only while the list is loading; a failed request offers a retry, and a link that isn't in this
/// account's list says so and leads back to Payment links.
class PaymentLinkDetailLoader extends ConsumerWidget {
  const PaymentLinkDetailLoader({super.key, required this.linkId});
  final String linkId;

  @override
  Widget build(BuildContext context, WidgetRef ref) {
    final result = ref.watch(userPaymentLinksProvider);
    final link = result.value?.where((l) => l.id == linkId).firstOrNull;
    if (link != null) return PaymentLinkDetailScreen(link: link);
    final Widget body;
    if (result.hasError) {
      body = RequestFailureView(error: result.error!, onRetry: () => ref.invalidate(userPaymentLinksProvider));
    } else if (!result.hasValue) {
      body = const Center(child: CircularProgressIndicator(color: AppColors.brandDeep));
    } else {
      body = Center(
        child: Padding(
          padding: const EdgeInsets.all(24),
          child: Column(mainAxisSize: MainAxisSize.min, children: [
            Text(tr.paymentLinkNotFoundTitle, textAlign: TextAlign.center, style: context.typo.titleLarge),
            const Gap(8),
            Text(tr.paymentLinkNotFoundBody, textAlign: TextAlign.center, style: context.typo.bodyMedium.copyWith(color: context.color.grey600)),
            const Gap(18),
            DeadEndAction(label: tr.backToPaymentLinks, filled: true, onPressed: () => PaymentLinksRoute().go(context)),
          ]),
        ),
      );
    }
    return Scaffold(appBar: AppBar(title: Text(tr.paymentLinks)), body: body);
  }
}
