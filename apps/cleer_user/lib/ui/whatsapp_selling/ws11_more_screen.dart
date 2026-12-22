import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/common/flow_page.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/whatsapp_selling/ws11_routes.dart';
import 'package:cleer/ui/whatsapp_selling/ws7_desk_widgets.dart';
import 'package:cleer_ui/icons/cleer_icons.dart';
import 'package:flutter/material.dart';
import 'package:go_router/go_router.dart';

/// ws11 · More: everything else in the WhatsApp seller area. Channels and Growth from the prototype are not offered:
/// Cleer's own number is the only channel today, and growth posts live in the chat (POST and the item).
class WsMoreScreen extends StatelessWidget {
  const WsMoreScreen({super.key});

  @override
  Widget build(BuildContext context) {
    void open(String path) => context.push(path);
    return FlowPage(
      title: tr.ws7xMoreTitle,
      showLanguage: false,
      onBack: wsBack(context, wsHomePath),
      children: [
        WsItem(key: const Key('ws11-chats'), icon: PhosphorIconsBold.chatsCircle, title: tr.ws7xMoreChats, subtitle: tr.ws7xMoreChatsSub, onTap: () => open(wsInboxPath)),
        WsItem(key: const Key('ws11-offers'), icon: PhosphorIconsBold.sealQuestion, title: tr.ws7xMoreOffers, subtitle: tr.ws7xMoreOffersSub, onTap: () => open(wsOffersPath)),
        WsItem(key: const Key('ws11-products'), icon: PhosphorIconsBold.tag, title: tr.ws7xMoreProducts, subtitle: tr.ws7xMoreProductsSub, onTap: () => open(wsProductsPath)),
        WsItem(key: const Key('ws11-orders'), icon: PhosphorIconsBold.package, title: tr.ws7xMoreOrders, subtitle: tr.ws7xMoreOrdersSub, onTap: () => open(wsOrdersPath)),
        WsItem(key: const Key('ws11-settings'), icon: PhosphorIconsBold.slidersHorizontal, title: tr.ws7xMoreSettings, subtitle: tr.ws7xMoreSettingsSub, onTap: () => open(wsSettingsPath)),
        WsItem(key: const Key('ws11-alerts'), icon: PhosphorIconsBold.whatsappLogo, title: tr.ws7xMoreAlerts, subtitle: tr.ws7xMoreAlertsSub, onTap: () => open(wsAlertsPath)),
        WsItem(key: const Key('ws11-links'), icon: PhosphorIconsBold.linkSimple, title: tr.ws7xMoreLinks, subtitle: tr.ws7xMoreLinksSub, onTap: () => PaymentLinksRoute().push<void>(context)),
        WsItem(key: const Key('ws11-badge'), icon: PhosphorIconsBold.sealCheck, title: tr.ws7xMoreBadge, subtitle: tr.ws7xMoreBadgeSub, onTap: () => SellerBadgeRoute().push<void>(context)),
      ],
    );
  }
}
