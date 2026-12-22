import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/whatsapp_selling/ws10_paid_orders_screen.dart';
import 'package:cleer/ui/whatsapp_selling/ws11_more_screen.dart';
import 'package:cleer/ui/whatsapp_selling/ws12_alerts_screen.dart';
import 'package:cleer/ui/whatsapp_selling/ws7_offers_screen.dart';
import 'package:cleer/ui/whatsapp_selling/ws8_inbox_screen.dart';
import 'package:cleer/ui/whatsapp_selling/ws9_chat_takeover_screen.dart';
import 'package:cleer_api/cleer_api.dart' show growthRepositoryProvider;
import 'package:cleer_core/cleer_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:result_dart/result_dart.dart';

import 'screenshots/harness.dart';

const thread = 'wa_aaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaaa';

/// growthAction 'waSellerDesk', answering each op from [answers].
class _Desk extends Fake implements GrowthRepository {
  _Desk(this.answers);
  final Map<String, Map<String, dynamic> Function(Map<String, dynamic>)> answers;
  final calls = <Map<String, dynamic>>[];
  @override
  Future<ResultDart<Object, DataFailure>> action(String action, [Map<String, dynamic> payload = const {}]) async {
    expect(action, 'waSellerDesk');
    calls.add(payload);
    return Success(answers[payload['op']]!(payload));
  }

  List<Map<String, dynamic>> of(String op) => calls.where((c) => c['op'] == op).toList();
}

final _offer = {
  'ref': 'K7Q2MZ', 'title': 'Classic white sneakers', 'price': 20000, 'listPrice': 25000, 'floor': 22000, 'buyer': 'Tunde A.',
  'at': '2026-12-21T09:00:00Z', 'expiresAt': DateTime.now().add(const Duration(hours: 5, minutes: 30)).toUtc().toIso8601String(),
};

void main() {
  testWidgets('ws7: an offer shows the prices and the buyer by first name; Accept asks first, then answers', (tester) async {
    var open = true;
    final desk = _Desk({
      'offers': (_) => {'offers': open ? [_offer] : []},
      'answerOffer': (_) { open = false; return {'ok': true, 'code': 'ACCEPTED', 'text': '*Deal OFFR-0001 made*', 'dealId': 'deal-1'}; },
    });
    await pumpScreen(tester, const WsOffersScreen(), overrides: [growthRepositoryProvider.overrideWithValue(desk)]);
    await tester.pumpAndSettle();
    expect(find.text('Classic white sneakers'), findsOneWidget);
    expect(find.text(tr.ws7xBuyerOffered('Tunde A.')), findsOneWidget);
    expect(find.text('₦20,000'), findsOneWidget);
    expect(find.text('₦22,000'), findsOneWidget, reason: 'the seller’s lowest price');
    expect(find.textContaining('+234'), findsNothing);

    await tester.tap(find.byKey(const Key('ws7-accept-K7Q2MZ')));
    await tester.pumpAndSettle();
    expect(desk.of('answerOffer'), isEmpty, reason: 'nothing until the seller confirms');
    await tester.tap(find.byKey(const Key('ws7-confirm')));
    await tester.pumpAndSettle();
    expect(desk.of('answerOffer').single, {'op': 'answerOffer', 'ref': 'K7Q2MZ', 'verb': 'accept'});
    expect(find.text(tr.ws7xAccepted), findsOneWidget);
    expect(find.text(tr.ws7xOffersEmpty), findsOneWidget, reason: 'the answered offer leaves the list');
  });

  testWidgets('ws7: Counter needs a price above the buyer’s; Decline asks first', (tester) async {
    final desk = _Desk({
      'offers': (_) => {'offers': [_offer]},
      'answerOffer': (p) => {'ok': true, 'code': p['verb'] == 'counter' ? 'COUNTERED' : 'DECLINED', 'text': ''},
    });
    await pumpScreen(tester, const WsOffersScreen(), overrides: [growthRepositoryProvider.overrideWithValue(desk)]);
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ws7-counter-K7Q2MZ')));
    await tester.pumpAndSettle();
    expect(find.text('22000'), findsOneWidget, reason: 'starts at the lowest price');
    await tester.enterText(find.byKey(const Key('ws7-counter-price')), '19000');
    await tester.pump();
    expect(tester.widget<FilledButton>(find.byKey(const Key('ws7-counter-send'))).onPressed, isNull);
    await tester.enterText(find.byKey(const Key('ws7-counter-price')), '23000');
    await tester.pump();
    await tester.tap(find.byKey(const Key('ws7-counter-send')));
    await tester.pumpAndSettle();
    expect(desk.of('answerOffer').single, {'op': 'answerOffer', 'ref': 'K7Q2MZ', 'verb': 'counter', 'price': 23000});
    expect(find.text(tr.ws7xCountered), findsOneWidget);

    await tester.tap(find.byKey(const Key('ws7-decline-K7Q2MZ')));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ws7-confirm')));
    await tester.pumpAndSettle();
    expect(desk.of('answerOffer').last['verb'], 'decline');
  });

  testWidgets('ws8: the inbox lists buyer chats and who is answering each', (tester) async {
    final desk = _Desk({
      'chats': (_) => {'chats': [
            {'threadId': thread, 'buyer': 'Tunde A.', 'last': 'Here are 3 that fit.', 'lastWho': 'ava', 'at': '2026-12-21T10:00:00Z', 'mine': false},
          ]},
    });
    await pumpScreen(tester, const WsInboxScreen(), overrides: [growthRepositoryProvider.overrideWithValue(desk)]);
    await tester.pumpAndSettle();
    expect(find.text(tr.ws7xChatTitle('Tunde A.')), findsOneWidget);
    expect(find.text('Here are 3 that fit.'), findsOneWidget);
    expect(find.text(tr.ws7xByAva), findsOneWidget);
  });

  testWidgets('ws9: take over, write to the buyer, hand back to Ava', (tester) async {
    var mine = false;
    final lines = <Map<String, dynamic>>[{'who': 'buyer', 'text': 'I need size 43', 'at': '2026-12-21T09:58:00Z'}];
    final desk = _Desk({
      'chat': (_) => {'threadId': thread, 'buyer': 'Tunde A.', 'messages': lines, 'mine': mine},
      'takeOver': (_) { mine = true; return {'ok': true, 'mine': true}; },
      'handBack': (_) { mine = false; return {'ok': true, 'mine': false}; },
      'send': (p) { lines.add({'who': 'seller', 'text': p['text'], 'at': '2026-12-21T10:00:00Z'}); return {'ok': true}; },
    });
    await pumpScreen(tester, const WsChatTakeoverScreen(threadId: thread), overrides: [growthRepositoryProvider.overrideWithValue(desk)]);
    await tester.pumpAndSettle();
    expect(find.text(tr.ws7xAvaHandling), findsOneWidget);
    expect(find.byKey(const Key('ws9-reply')), findsNothing, reason: 'Ava has the chat');

    await tester.tap(find.byKey(const Key('ws9-take-over')));
    await tester.pumpAndSettle();
    expect(desk.of('takeOver').single['threadId'], thread);
    expect(find.text(tr.ws7xYouHandling), findsOneWidget);

    await tester.enterText(find.byKey(const Key('ws9-reply')), 'Yes, in white.');
    await tester.pump();
    await tester.tap(find.byKey(const Key('ws9-send')));
    await tester.pumpAndSettle();
    final sent = desk.of('send').single;
    expect(sent['text'], 'Yes, in white.');
    expect(sent['requestId'], matches(RegExp(r'^[0-9a-f]{24}$')));
    expect(find.text('Yes, in white.'), findsOneWidget);

    // The note about taking over has gone from the bottom of the screen.
    await tester.pump(const Duration(seconds: 5));
    await tester.pumpAndSettle();
    await tester.tap(find.byKey(const Key('ws9-hand-back')));
    await tester.pumpAndSettle();
    expect(desk.of('handBack'), hasLength(1));
    expect(find.text(tr.ws7xAvaHandling), findsOneWidget);
  });

  testWidgets('ws10: paid WhatsApp orders with the buyer’s first name, the amount and where delivery is', (tester) async {
    final desk = _Desk({
      'orders': (_) => {'orders': [
            {'id': 'deal-1', 'shortCode': 'OFFR-0001', 'item': 'Classic white sneakers', 'amount': 23000, 'status': 'FUNDED', 'buyer': 'Tunde A.', 'delivery': 'BOOKED', 'at': '2026-12-21T09:00:00Z'},
            {'id': 'deal-2', 'shortCode': 'OFFR-0002', 'item': 'Canvas bag', 'amount': 17000, 'status': 'DISPUTED', 'buyer': 'Ngozi O.', 'delivery': null, 'at': '2026-12-20T09:00:00Z'},
          ]},
    });
    await pumpScreen(tester, const WsPaidOrdersScreen(), overrides: [growthRepositoryProvider.overrideWithValue(desk)]);
    await tester.pumpAndSettle();
    expect(find.text(tr.ws7xOrderLine('OFFR-0001', 'Tunde A.')), findsOneWidget);
    expect(find.text('₦23,000'), findsOneWidget);
    expect(find.text(tr.ws7xStatusPaid), findsOneWidget);
    expect(find.text(tr.ws7xDeliveryBooked), findsOneWidget);
    expect(find.text(tr.ws7xStatusProblem), findsOneWidget);
    expect(find.text(tr.ws7xDeliveryNone), findsOneWidget);
  });

  testWidgets('ws11 and ws12: the More menu and the alerts preview', (tester) async {
    await pumpScreen(tester, const WsMoreScreen());
    for (final k in ['chats', 'offers', 'products', 'orders', 'settings', 'alerts', 'links', 'badge']) {
      expect(find.byKey(Key('ws11-$k')), findsOneWidget);
    }
    await pumpScreen(tester, const WsAlertsScreen());
    expect(find.text(tr.ws7xAlertsExamples), findsOneWidget);
    expect(find.text(tr.ws7xAlertAva), findsOneWidget);
    expect(find.text(tr.ws7xAlertsStop), findsOneWidget);
  });
}
