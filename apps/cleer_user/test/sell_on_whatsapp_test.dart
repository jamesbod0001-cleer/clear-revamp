import 'package:cleer/domain/policies/home_deal_summary.dart';
import 'package:cleer/domain/providers/agreement/agreement_provider.dart' show homeDealSummaryProvider;
import 'package:cleer/domain/providers/v5/v5_providers.dart' show myStorefrontProvider;
import 'package:cleer/domain/providers/whatsapp/whatsapp_link_provider.dart' show whatsAppStatusProvider;
import 'package:cleer/ui/whatsapp/sell/sell_on_whatsapp.dart';
import 'package:cleer/ui/whatsapp/sell/wa_shop_data.dart';
import 'package:cleer_api/cleer_api.dart' show storefrontRepositoryProvider;
import 'package:cleer_core/cleer_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/misc.dart' show Override;
import 'package:result_dart/result_dart.dart';

import 'screenshots/harness.dart';

/// storefront-action, answering the Sell on WhatsApp actions from [home] and recording every call.
class _Shop extends Fake implements StorefrontRepository {
  _Shop(this.home, {this.test});
  Map<String, dynamic> home;
  final Map<String, dynamic>? test;
  final calls = <(String, Map<String, dynamic>)>[];
  /// Every call but the reads, newest last.
  Iterable<(String, Map<String, dynamic>)> get writes => calls.where((c) => c.$1 != 'waShop');
  @override
  Future<ResultDart<Map<String, dynamic>, DataFailure>> action(String action, [Map<String, dynamic> payload = const {}]) async {
    calls.add((action, payload));
    return switch (action) {
      'waShop' => Success(home),
      'waTestAva' => Success(test ?? {'reply': 'ok'}),
      'waShopSet' => Success({'avaOn': payload['avaOn'] ?? true, 'settings': {'bargain': true, 'maxDiscountPct': payload['maxDiscountPct'] ?? 10}}),
      _ => Success(<String, dynamic>{'ok': true}),
    };
  }
}

Map<String, dynamic> _home({String status = 'LIVE', bool avaOn = true, Map<String, dynamic>? offer, Map<String, dynamic>? pack, List<Map<String, dynamic>>? items}) => {
      'shop': {'id': 'shop', 'handle': 'amakas-kicks', 'name': 'Amaka’s Kicks', 'status': status},
      'avaOn': avaOn,
      'settings': {'bargain': true, 'maxDiscountPct': 10},
      'items': items ??
          [
            {'id': 'l1', 'title': 'Classic white sneakers', 'price': 25000, 'stock': 3, 'floor': 22000},
            {'id': 'l2', 'title': 'Canvas low-tops', 'price': 18000, 'stock': null, 'floor': null},
          ],
      'offer': offer,
      'toPack': pack ?? {'count': 0, 'first': null},
    };

const _store = Storefront(id: 'shop', ownerId: 'seller', handle: 'amakas-kicks', name: 'Amaka’s Kicks', status: 'LIVE');
const _tall = Size(390, 1400);

/// The newest write was [action] with exactly [payload].
void _called(_Shop shop, String action, Map<String, dynamic> payload) {
  expect(shop.writes.last.$1, action);
  expect(shop.writes.last.$2, payload);
}

List<Override> _overrides(_Shop shop, {Storefront? store = _store, bool linked = true}) => [
      storefrontRepositoryProvider.overrideWithValue(shop),
      myStorefrontProvider.overrideWith((ref) async => store),
      whatsAppStatusProvider.overrideWith((ref) async => {'linked': linked, 'maskedNumber': '+23480•••34', 'chatNumber': '2348000000001'}),
      homeDealSummaryProvider.overrideWith((ref) async => const HomeDealSummary(comingToYou: 25000)),
    ];

void main() {
  testWidgets('Sell on WhatsApp opens the one-tap start without a live shop, the seller home with one', (tester) async {
    final shop = _Shop(_home(status: 'PAUSED'));
    await pumpScreen(tester, const SellOnWhatsAppScreen(), size: _tall,
        overrides: [..._overrides(shop, store: const Storefront(id: 'shop', ownerId: 'seller', handle: 'amakas-kicks', name: 'Amaka’s Kicks', status: 'PAUSED'))]);
    await tester.pumpAndSettle();
    expect(find.text('Let Ava sell for you'), findsOneWidget);
    expect(find.text('Continue'), findsOneWidget, reason: 'the shop exists, so the next step is checking products');
  });

  testWidgets('a live shop opens the seller home', (tester) async {
    final live = _Shop(_home());
    await pumpScreen(tester, const SellOnWhatsAppScreen(), size: _tall, overrides: _overrides(live));
    await tester.pumpAndSettle();
    expect(find.text('Ava is selling for you'), findsOneWidget);
    expect(find.byKey(const ValueKey('ws1x-next-none')), findsOneWidget);
    expect(find.text('₦25,000'), findsOneWidget, reason: 'money coming to the bank');
    expect(find.text('Share my shop link'), findsOneWidget);
  });

  testWidgets('with no shop at all, Start says to open the shop first', (tester) async {
    await pumpScreen(tester, const WaSellStartScreen(), size: _tall, overrides: _overrides(_Shop(_home()), store: null));
    await tester.pumpAndSettle();
    expect(find.text('Start'), findsOneWidget);
    expect(find.textContaining('First, open your Cleer shop'), findsOneWidget);
  });

  testWidgets('the home shows one next thing: an order to pack before an offer', (tester) async {
    final shop = _Shop(_home(pack: {'count': 1, 'first': {'id': 'a1', 'item': 'Canvas low-tops'}},
        offer: {'ref': 'ABC234', 'title': 'Classic white sneakers', 'price': 20000, 'listPrice': 25000}));
    await pumpScreen(tester, const WaSellerHomeScreen(), size: _tall, overrides: _overrides(shop));
    await tester.pumpAndSettle();
    expect(find.text('You have 1 order to pack'), findsOneWidget);
    expect(find.text('Canvas low-tops · already paid'), findsOneWidget);
    expect(find.text('Answer 1 price offer'), findsOneWidget);
  });

  testWidgets('with nothing to pack, a buyer’s offer is the next thing, answered on the offers screen', (tester) async {
    final shop = _Shop(_home(offer: {'ref': 'ABC234', 'title': 'Classic white sneakers', 'price': 20000, 'listPrice': 25000}));
    await pumpScreen(tester, const WaSellerHomeScreen(), size: _tall, overrides: _overrides(shop));
    await tester.pumpAndSettle();
    expect(find.text('A buyer is asking for a lower price'), findsOneWidget);
    expect(find.text('Offered ₦20,000 for Classic white sneakers (your price ₦25,000)'), findsOneWidget);
    expect(find.byKey(const ValueKey('ws1x-answer')), findsOneWidget);
  });

  testWidgets('Are these right?: stock and lowest price per item, saved through the shop actions, then Ava turns on', (tester) async {
    final shop = _Shop(_home(status: 'PAUSED'));
    await pumpScreen(tester, const WaProductsCheckScreen(), size: _tall, overrides: _overrides(shop));
    await tester.pumpAndSettle();
    expect(find.text('Classic white sneakers · ₦25,000'), findsOneWidget);
    expect(find.text('3 in stock · Ava will not sell below ₦22,000'), findsOneWidget);
    expect(find.text('Stock not counted · No lowest price: every lower offer comes to you'), findsOneWidget);

    await tester.tap(find.byKey(const ValueKey('ws1x-item-l1')));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Stock +'));
    await tester.pumpAndSettle();
    _called(shop, 'waSetStock', {'listingId': 'l1', 'stock': 4, 'expectedStock': 3});
    await tester.enterText(find.byKey(const ValueKey('ws1x-floor-l1')), '21000');
    await tester.tap(find.byKey(const ValueKey('ws1x-floor-save-l1')));
    await tester.pumpAndSettle();
    _called(shop, 'setListingFloor', {'listingId': 'l1', 'floor': 21000});
    await tester.pump(const Duration(seconds: 5)); // the "saved" toast floats over the footer until it goes
    await tester.pumpAndSettle();

    await tester.tap(find.byKey(const ValueKey('ws1x-turn-on')));
    await tester.pumpAndSettle();
    final names = shop.calls.map((c) => c.$1).toList();
    expect(names.sublist(names.indexOf('setStatus'), names.indexOf('setStatus') + 2), ['setStatus', 'waShopSet']);
    expect(shop.calls.firstWhere((c) => c.$1 == 'setStatus').$2, {'status': 'LIVE'});
    expect(shop.calls.firstWhere((c) => c.$1 == 'waShopSet').$2, {'avaOn': true});
    expect(find.text('Ava is selling for you'), findsOneWidget, reason: 'the share screen');
    expect(find.text('Share to WhatsApp Status'), findsOneWidget);
  });

  testWidgets('a shop with no items cannot turn Ava on yet', (tester) async {
    await pumpScreen(tester, const WaProductsCheckScreen(), size: _tall, overrides: _overrides(_Shop(_home(items: []))));
    await tester.pumpAndSettle();
    expect(find.textContaining('Your shop has no items yet'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('ws1x-turn-on')));
    await tester.pumpAndSettle();
    expect(find.text('Share to WhatsApp Status'), findsNothing);
  });

  testWidgets('the share screen shows the shop link and, without WhatsApp connected, how to connect', (tester) async {
    await pumpScreen(tester, const WaShareLinkScreen(), size: _tall, overrides: _overrides(_Shop(_home()), linked: false));
    await tester.pumpAndSettle();
    expect(find.textContaining('/s/amakas-kicks'), findsOneWidget);
    expect(find.text('Connect WhatsApp'), findsOneWidget);
    expect(waShopChatLink('2348000000001', 'Amaka’s Kicks', 'amakas-kicks'), contains('wa.me/2348000000001?text=Hi+Amaka'));
    expect(waShopChatLink(null, 'x', 'y'), isNull);
  });

  testWidgets('Ava settings: answering, bargaining, alerts and the biggest discount', (tester) async {
    final shop = _Shop(_home());
    await pumpScreen(tester, const WaAvaSettingsScreen(), size: _tall, overrides: _overrides(shop));
    await tester.pumpAndSettle();
    expect(find.text('Ava answers my chats'), findsOneWidget);
    expect(find.text('Let buyers bargain'), findsOneWidget);
    expect(find.text('Orders to pack and offers to answer go to +23480•••34.'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('ws1x-set-answers')));
    await tester.pumpAndSettle();
    _called(shop, 'waShopSet', {'avaOn': false});
    await tester.tap(find.byKey(const ValueKey('ws1x-more-settings-toggle')));
    await tester.pumpAndSettle();
    expect(find.text('Biggest discount Ava may offer'), findsOneWidget);
    await tester.tap(find.text('5%'));
    await tester.pumpAndSettle();
    _called(shop, 'waShopSet', {'maxDiscountPct': 5});
  });

  testWidgets('Test Ava: the seller writes as a buyer, and a low offer shows the lowest price held', (tester) async {
    final shop = _Shop(_home(), test: {
      'reply': 'I can’t agree that price myself. I’ve asked the seller and will reply here.',
      'note': {'kind': 'belowFloor', 'floor': 22000, 'price': 25000},
      'session': {'step': 'shop_scope', 'draft': {'handle': 'amakas-kicks', 'items': ['l1']}},
    });
    await pumpScreen(tester, const WaTestAvaScreen(), size: _tall, overrides: _overrides(shop));
    await tester.pumpAndSettle();
    expect(find.text('A private chat only you can see. Nothing is sent to customers.'), findsOneWidget);
    await tester.enterText(find.byKey(const ValueKey('ws1x-test-input')), 'Give me for 15000');
    await tester.tap(find.byKey(const ValueKey('ws1x-test-send')));
    await tester.pumpAndSettle();
    expect(shop.writes.last.$1, 'waTestAva');
    expect(shop.writes.last.$2['text'], 'Give me for 15000');
    expect(find.text('Give me for 15000'), findsOneWidget);
    expect(find.text('I can’t agree that price myself. I’ve asked the seller and will reply here.'), findsOneWidget);
    expect(find.byKey(const ValueKey('ws1x-test-passed')), findsOneWidget);
    expect(find.textContaining('below your lowest price of ₦22,000'), findsOneWidget);
    // The chat remembers what was shown, so the next message is about the same item.
    await tester.tap(find.byKey(const ValueKey('ws1x-test-ask')));
    await tester.pumpAndSettle();
    expect(shop.writes.last.$2['session'], {'step': 'shop_scope', 'draft': {'handle': 'amakas-kicks', 'items': ['l1']}});
  });

  testWidgets('More keeps Cleer on WhatsApp (the connect page) reachable', (tester) async {
    await pumpScreen(tester, const WaMoreScreen(), size: _tall, overrides: _overrides(_Shop(_home())));
    await tester.pumpAndSettle();
    expect(find.text('Cleer on WhatsApp'), findsOneWidget);
    expect(find.text('Connected · +23480•••34'), findsOneWidget);
    expect(find.text('2 products'), findsOneWidget);
    // One More menu for the whole area: the seller desk (ws7–ws12) sits beside products and settings.
    for (final k in ['chats', 'offers', 'orders', 'alerts', 'links', 'badge']) {
      expect(find.byKey(ValueKey('ws11-$k')), findsOneWidget);
    }
  });
}
