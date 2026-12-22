import 'package:cleer/ui/whatsapp_selling/ws10_paid_orders_screen.dart';
import 'package:cleer/ui/whatsapp/sell/sell_on_whatsapp.dart';
import 'package:cleer/ui/whatsapp_selling/ws12_alerts_screen.dart';
import 'package:cleer/ui/whatsapp_selling/ws7_offers_screen.dart';
import 'package:cleer/ui/whatsapp_selling/ws8_inbox_screen.dart';
import 'package:cleer/ui/whatsapp_selling/ws9_chat_takeover_screen.dart';
import 'package:go_router/go_router.dart';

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
  GoRoute(path: wsOffersPath, builder: (_, _) => const WsOffersScreen()),
  GoRoute(path: wsInboxPath, builder: (_, _) => const WsInboxScreen()),
  GoRoute(path: '$wsInboxPath/:threadId', builder: (_, s) => WsChatTakeoverScreen(threadId: s.pathParameters['threadId'] ?? '')),
  GoRoute(path: wsOrdersPath, builder: (_, _) => const WsPaidOrdersScreen()),
  GoRoute(path: wsMorePath, builder: (_, _) => const WaMoreScreen()),
  GoRoute(path: wsHomePath, builder: (_, _) => const SellOnWhatsAppScreen()),
  GoRoute(path: wsProductsPath, builder: (_, _) => const WaProductsCheckScreen(setup: false)),
  GoRoute(path: wsSettingsPath, builder: (_, _) => const WaAvaSettingsScreen()),
  GoRoute(path: wsAlertsPath, builder: (_, _) => const WsAlertsScreen()),
];
