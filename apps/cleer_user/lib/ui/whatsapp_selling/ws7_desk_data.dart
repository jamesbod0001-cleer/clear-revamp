import 'dart:math' as math;

import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart' show runGrowth;
import 'package:cleer_api/cleer_api.dart' show growthRepositoryProvider;
import 'package:cleer_core/cleer_core.dart' show GrowthRepository;
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// The seller's WhatsApp desk (prototype v2 ws7–ws10), read through growthAction 'waSellerDesk'. The server answers
/// for the signed-in seller only (amplify/functions/shared/wa-bot/shop-desk.ts); buyers come as a first name and an
/// initial, never a number.
Future<Map<String, dynamic>> wsDesk(GrowthRepository repo, String op, [Map<String, dynamic> payload = const {}]) async =>
    Map<String, dynamic>.from(await runGrowth(repo, 'waSellerDesk', {'op': op, ...payload}) as Map);

List<Map<String, dynamic>> _rows(Map<String, dynamic> r, String key) =>
    (r[key] as List? ?? const []).map((e) => Map<String, dynamic>.from(e as Map)).toList();
DateTime? _date(Object? v) => DateTime.tryParse(v as String? ?? '')?.toLocal();
num _num(Object? v) => v is num ? v : num.tryParse('$v') ?? 0;

/// A buyer's price offer waiting for the seller (below their lowest price, or none set).
class WsOffer {
  const WsOffer({required this.ref, required this.title, required this.price, required this.listPrice, required this.buyer, this.floor, this.expiresAt});
  final String ref, title, buyer;
  final num price, listPrice;
  final num? floor;
  final DateTime? expiresAt;
  factory WsOffer.fromJson(Map<String, dynamic> m) => WsOffer(
        ref: m['ref'] as String? ?? '',
        title: m['title'] as String? ?? '',
        price: _num(m['price']),
        listPrice: _num(m['listPrice']),
        floor: m['floor'] is num ? m['floor'] as num : null,
        buyer: m['buyer'] as String? ?? '',
        expiresAt: _date(m['expiresAt']),
      );
}

/// What the server said about an answer: ACCEPTED, COUNTERED, DECLINED, NOT_OPEN, BAD_PRICE or NOT_MADE.
class WsAnswer {
  const WsAnswer(this.ok, this.code, this.text);
  final bool ok;
  final String code, text;
}

/// One buyer chat in the inbox.
class WsChatSummary {
  const WsChatSummary({required this.threadId, required this.buyer, required this.last, required this.mine, this.lastWho, this.at});
  final String threadId, buyer, last;
  final String? lastWho;
  final bool mine;
  final DateTime? at;
  factory WsChatSummary.fromJson(Map<String, dynamic> m) => WsChatSummary(
        threadId: m['threadId'] as String? ?? '',
        buyer: m['buyer'] as String? ?? '',
        last: m['last'] as String? ?? '',
        lastWho: m['lastWho'] as String?,
        mine: m['mine'] == true,
        at: _date(m['at']),
      );
}

/// One line of a chat: the buyer, Ava, or the seller.
class WsLine {
  const WsLine(this.who, this.text, this.at);
  final String who, text;
  final DateTime? at;
}

class WsChat {
  const WsChat({required this.threadId, required this.buyer, required this.lines, required this.mine});
  final String threadId, buyer;
  final List<WsLine> lines;
  final bool mine;
  factory WsChat.fromJson(Map<String, dynamic> m) => WsChat(
        threadId: m['threadId'] as String? ?? '',
        buyer: m['buyer'] as String? ?? '',
        mine: m['mine'] == true,
        lines: _rows(m, 'messages').map((l) => WsLine(l['who'] as String? ?? 'buyer', l['text'] as String? ?? '', _date(l['at']))).toList(),
      );
}

/// A paid order that came from WhatsApp.
class WsOrder {
  const WsOrder({required this.id, required this.shortCode, required this.item, required this.amount, required this.status, required this.buyer, this.delivery, this.at});
  final String id, shortCode, item, status, buyer;
  final num amount;
  final String? delivery;
  final DateTime? at;
  factory WsOrder.fromJson(Map<String, dynamic> m) => WsOrder(
        id: m['id'] as String? ?? '',
        shortCode: m['shortCode'] as String? ?? '',
        item: m['item'] as String? ?? '',
        amount: _num(m['amount']),
        status: m['status'] as String? ?? '',
        buyer: m['buyer'] as String? ?? '',
        delivery: m['delivery'] as String?,
        at: _date(m['at']),
      );
}

final wsOffersProvider = FutureProvider.autoDispose<List<WsOffer>>((ref) async {
  if (ref.watch(guestModeProvider)) return const [];
  return _rows(await wsDesk(ref.watch(growthRepositoryProvider), 'offers'), 'offers').map(WsOffer.fromJson).toList();
});

final wsChatsProvider = FutureProvider.autoDispose<List<WsChatSummary>>((ref) async {
  if (ref.watch(guestModeProvider)) return const [];
  return _rows(await wsDesk(ref.watch(growthRepositoryProvider), 'chats'), 'chats').map(WsChatSummary.fromJson).toList();
});

final wsChatProvider = FutureProvider.autoDispose.family<WsChat, String>((ref, threadId) async =>
    WsChat.fromJson(await wsDesk(ref.watch(growthRepositoryProvider), 'chat', {'threadId': threadId})));

final wsOrdersProvider = FutureProvider.autoDispose<List<WsOrder>>((ref) async {
  if (ref.watch(guestModeProvider)) return const [];
  return _rows(await wsDesk(ref.watch(growthRepositoryProvider), 'orders'), 'orders').map(WsOrder.fromJson).toList();
});

/// Answers an offer: 'accept', 'counter' (with [price]) or 'decline'.
Future<WsAnswer> wsAnswerOffer(GrowthRepository repo, String ref, String verb, {num? price}) async {
  final r = await wsDesk(repo, 'answerOffer', {'ref': ref, 'verb': verb, 'price': ?price});
  return WsAnswer(r['ok'] == true, r['code'] as String? ?? '', (r['text'] as String? ?? '').replaceAll('*', ''));
}

/// A fresh id for one message, so a retried send is never delivered twice.
String wsRequestId() {
  final r = math.Random.secure();
  return List.generate(24, (_) => r.nextInt(16).toRadixString(16)).join();
}
