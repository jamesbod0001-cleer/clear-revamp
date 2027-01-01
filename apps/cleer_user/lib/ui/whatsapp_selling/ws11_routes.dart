import 'package:cleer/ui/whatsapp_selling/ws10_paid_orders_screen.dart' deferred as ws_orders;
import 'package:cleer/ui/whatsapp/sell/sell_on_whatsapp.dart' deferred as wa_sell;
import 'package:cleer/ui/core/widgets/deferred_screen.dart';
import 'package:cleer/ui/whatsapp_selling/ws12_alerts_screen.dart' deferred as ws_alerts;
import 'package:cleer/ui/whatsapp_selling/ws7_offers_screen.dart' deferred as ws_offers;
import 'package:cleer/ui/whatsapp_selling/ws8_inbox_screen.dart' deferred as ws_inbox;
import 'package:cleer/ui/whatsapp_selling/ws9_chat_takeover_screen.dart' deferred as ws_chat;
import 'package:go_router/go_router.dart';

// Each screen is its own file on the web, fetched when first opened, so a buyer's first visit doesn't carry the
// seller desk (see DeferredScreen).

/// Where the WhatsApp seller desk lives (prototype v2 ws7–ws12). Plain routes, so the seller home can link to them
/// with `context.push(wsOffersPath)` and so on.
const wsOffersPath = '/whatsapp-selling/offers';
const wsInboxPath = '/whatsapp-selling/inbox';
String wsChatPath(String threadId) => '$wsInboxPath/$threadId';
const wsOrdersPath = '/whatsapp-selling/orders';
const wsMorePath = '/whatsapp-selling/more';
const wsAlertsPath = '/whatsapp-selling/alerts';

/// The seller home and set-up (ws0, ws4, ws5) in ui/whatsapp/sell, so every screen of the area has a path.
const wsHomePath = '/whatsapp-selling';
const wsProductsPath = '/whatsapp-selling/products';
const wsSettingsPath = '/whatsapp-selling/settings';

final wsDeskRoutes = <RouteBase>[
  GoRoute(path: wsOffersPath, builder: (_, _) => DeferredScreen(load: ws_offers.loadLibrary, builder: () => ws_offers.WsOffersScreen())),
  GoRoute(path: wsInboxPath, builder: (_, _) => DeferredScreen(load: ws_inbox.loadLibrary, builder: () => ws_inbox.WsInboxScreen())),
  GoRoute(path: '$wsInboxPath/:threadId', builder: (_, s) => DeferredScreen(load: ws_chat.loadLibrary, builder: () => ws_chat.WsChatTakeoverScreen(threadId: s.pathParameters['threadId'] ?? ''))),
  GoRoute(path: wsOrdersPath, builder: (_, _) => DeferredScreen(load: ws_orders.loadLibrary, builder: () => ws_orders.WsPaidOrdersScreen())),
  GoRoute(path: wsMorePath, builder: (_, _) => DeferredScreen(load: wa_sell.loadLibrary, builder: () => wa_sell.WaMoreScreen())),
  GoRoute(path: wsHomePath, builder: (_, _) => DeferredScreen(load: wa_sell.loadLibrary, builder: () => wa_sell.SellOnWhatsAppScreen())),
  GoRoute(path: wsProductsPath, builder: (_, _) => DeferredScreen(load: wa_sell.loadLibrary, builder: () => wa_sell.WaProductsCheckScreen(setup: false))),
  GoRoute(path: wsSettingsPath, builder: (_, _) => DeferredScreen(load: wa_sell.loadLibrary, builder: () => wa_sell.WaAvaSettingsScreen())),
  GoRoute(path: wsAlertsPath, builder: (_, _) => DeferredScreen(load: ws_alerts.loadLibrary, builder: () => ws_alerts.WsAlertsScreen())),
];
