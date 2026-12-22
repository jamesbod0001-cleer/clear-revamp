import 'package:cleer/domain/providers/v5/v5_providers.dart' show failureText, myStorefrontProvider;
import 'package:cleer_api/cleer_api.dart' show storefrontRepositoryProvider;
import 'package:cleer_core/config/app_config.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// One item Ava sells, as storefront-action `waShop` gives it: the price buyers see now, how many are left (null: not
/// counted) and the seller's private lowest price (null: none, so every lower offer goes to the seller).
class WaShopItem {
  const WaShopItem({required this.id, required this.title, required this.price, this.stock, this.floor});
  final String id, title;
  final double price;
  final int? stock;
  final double? floor;
  factory WaShopItem.fromJson(Map<String, dynamic> j) => WaShopItem(
        id: '${j['id']}',
        title: '${j['title'] ?? ''}',
        price: (j['price'] as num?)?.toDouble() ?? 0,
        stock: (j['stock'] as num?)?.toInt(),
        floor: (j['floor'] as num?)?.toDouble(),
      );
}

/// The seller's Sell on WhatsApp home (prototype v2 ws0): their shop, whether Ava answers, what to do next.
class WaShopHome {
  const WaShopHome({
    this.shopId,
    this.handle,
    this.name,
    this.status,
    this.avaOn = true,
    this.bargain = true,
    this.maxDiscountPct = 10,
    this.items = const [],
    this.offer,
    this.toPackCount = 0,
    this.toPack,
  });
  final String? shopId, handle, name, status;
  final bool avaOn, bargain;
  final int maxDiscountPct;
  final List<WaShopItem> items;

  /// The latest buyer's offer waiting on the seller: (ref, item, offered, listed price).
  final ({String ref, String title, double price, double listPrice})? offer;
  final int toPackCount;

  /// The first paid order still to hand to a rider: (deal id, item).
  final ({String id, String item})? toPack;

  bool get hasShop => shopId != null;
  bool get live => status == 'LIVE';
  String get url => '${AppConfig.publicBaseUrl}/s/$handle';

  factory WaShopHome.fromJson(Map<String, dynamic> j) {
    final shop = j['shop'] as Map?;
    final settings = j['settings'] as Map? ?? const {};
    final offer = j['offer'] as Map?;
    final pack = j['toPack'] as Map? ?? const {};
    final first = pack['first'] as Map?;
    return WaShopHome(
      shopId: shop?['id'] as String?,
      handle: shop?['handle'] as String?,
      name: shop?['name'] as String?,
      status: shop?['status'] as String?,
      avaOn: j['avaOn'] != false,
      bargain: settings['bargain'] != false,
      maxDiscountPct: (settings['maxDiscountPct'] as num?)?.toInt() ?? 10,
      items: [for (final i in (j['items'] as List? ?? const [])) WaShopItem.fromJson(Map<String, dynamic>.from(i as Map))],
      offer: offer == null
          ? null
          : (ref: '${offer['ref']}', title: '${offer['title'] ?? ''}', price: (offer['price'] as num?)?.toDouble() ?? 0, listPrice: (offer['listPrice'] as num?)?.toDouble() ?? 0),
      toPackCount: (pack['count'] as num?)?.toInt() ?? 0,
      toPack: first == null ? null : (id: '${first['id']}', item: '${first['item'] ?? ''}'),
    );
  }
}

final waShopProvider = FutureProvider.autoDispose<WaShopHome>((ref) async {
  final r = await ref.watch(storefrontRepositoryProvider).action('waShop');
  return WaShopHome.fromJson(r.getOrThrow());
});

/// Runs a storefront action for these screens. Returns the answer, or throws the server's words as a [WaShopError].
Future<Map<String, dynamic>> waShopAct(WidgetRef ref, String action, [Map<String, dynamic> payload = const {}]) async {
  final r = await ref.read(storefrontRepositoryProvider).action(action, payload);
  return r.fold((ok) => ok, (f) => throw WaShopError(failureText(f)));
}

/// After a change: the home and the shop read again.
void waShopChanged(WidgetRef ref) {
  ref.invalidate(waShopProvider);
  ref.invalidate(myStorefrontProvider);
}

class WaShopError implements Exception {
  const WaShopError(this.message);
  final String message;
  @override
  String toString() => message;
}

/// The WhatsApp link that opens a chat with Cleer about this shop, the same words as the chat's own shop link
/// (shared/wa-bot/commerce-assistant.ts shopChatText), so the buyer lands with Ava in this shop.
String? waShopChatLink(String? chatNumber, String name, String handle) {
  if (chatNumber == null || !RegExp(r'^[1-9]\d{9,14}$').hasMatch(chatNumber)) return null;
  final text = 'Hi ${name.length > 40 ? name.substring(0, 40) : name} · shop $handle';
  return Uri.https('wa.me', '/$chatNumber', {'text': text}).toString();
}
