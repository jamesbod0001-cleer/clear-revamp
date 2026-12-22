import 'package:cleer/domain/providers/guest/sample_data.dart';
import 'package:cleer/domain/providers/referral/referral_provider.dart';
import 'package:cleer/ui/chat/widgets/agreement_chat_screen.dart';
import 'package:cleer/ui/chat/widgets/deal_chat_parts.dart';
import 'package:cleer/ui/home/home/widgets/home_extras.dart';
import 'package:cleer/ui/referrals/widgets/invite_next_seller_screen.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'screenshots/details_test.dart' show guestOverrides;
import 'screenshots/harness.dart';

final _t0 = DateTime(2026, 12, 1, 10);
ChatMessage _m(String from, int minutes, {ChatKind kind = ChatKind.text}) =>
    ChatMessage(id: '$from$minutes', senderId: from, kind: kind, body: 'hi', createdAt: _t0.add(Duration(minutes: minutes)));

Agreement _deal(String id, {AgreementStatus status = AgreementStatus.released, String sender = 'me', String? recipient = 'ada', String? recipientName = 'Ada Okafor', int daysAgo = 40}) =>
    Agreement(id: id, shortCode: 'AAAA', amount: 9000, currency: 'NGN', disbursementType: DisbursementType.oneTime, category: AgreementCategory.physicalGoods,
        description: 'Shoes', initiatorRole: InitiatorRole.sender, status: status, senderId: sender, recipientId: recipient, recipientName: recipientName,
        participants: [sender, ?recipient], createdAt: DateTime.now().subtract(Duration(days: daysAgo)));

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  group('deal chat', () {
    test('"usually replies" needs three real replies, and is the middle of them', () {
      expect(usualReplyMinutes([_m('me', 0), _m('them', 4), _m('me', 10), _m('them', 30)], 'me'), isNull);
      // Waits of 4, 20 and 7 minutes; a second message of mine before they answer counts from the first.
      final thread = [_m('me', 0), _m('them', 4), _m('me', 10), _m('me', 12), _m('them', 30), _m('me', 40), _m('them', 47), _m('them', 48)];
      expect(usualReplyMinutes(thread, 'me'), 7);
      // Cleer's notes aren't replies.
      expect(usualReplyMinutes([_m('me', 0), _m('SYSTEM', 1, kind: ChatKind.system), _m('me', 2)], 'me'), isNull);
      expect(usualReplyText(7), 'Usually replies in 7 min');
      expect(usualReplyText(130), 'Usually replies in 2 h');
    });

    test('quick replies follow the deal and the side the person is on', () {
      final paid = _deal('d', status: AgreementStatus.funded).copyWith(canSendChat: true, chatAccepted: true);
      expect(dealChatQuickReplies(paid, 'me'), ['Has it shipped?', 'Can you send tracking?', 'Any update?']);
      expect(dealChatQuickReplies(paid, 'ada'), ['Packing it now', 'It’s on the way']);
      expect(dealChatQuickReplies(paid.copyWith(status: AgreementStatus.readyForRelease), 'me'), ['Received, checking it now', 'Thanks!']);
      expect(dealChatQuickReplies(paid.copyWith(canSendChat: false), 'me'), isEmpty, reason: 'nothing to send once the chat is closed');
    });

    test('the deal’s own steps become cards: status changes and delivery updates with their photos', () {
      StatusHistory h(String to, int m) => StatusHistory(entityId: 'd', entityType: 'AGREEMENT', context: 'CORE_STATUS', newStatus: to, createdAt: _t0.add(Duration(minutes: m)));
      final events = dealChatEvents(
        history: [h('READY_FOR_RELEASE', 90), h('FUNDED', 5), h('AWAITING_FUNDING', 1), h('IN_PROGRESS', 20),
          StatusHistory(entityId: 'x', entityType: 'DISPUTE', context: '', newStatus: 'OPEN', createdAt: _t0)],
        delivery: [
          DeliveryEvent(id: 'e1', type: 'PACKING_PHOTO', source: 'SELLER_APP', occurredAt: _t0.add(const Duration(minutes: 30)), mediaKeys: const ['k1', 'k2']),
          DeliveryEvent(id: 'e2', type: 'LOCATION', source: 'RIDER_WEB', occurredAt: _t0.add(const Duration(minutes: 40))),
        ],
        amount: 1150000,
      );
      expect(events.map((e) => e.text), ['Deal accepted', 'Money secured · ₦1,150,000', 'Packing photos', 'Marked delivered · buyer checking']);
      expect(events[2].photoKeys, ['k1', 'k2']);
    });

    testWidgets('the chat opens on the deal strip; the call button shows only when the server says calls work', (tester) async {
      await pumpScreen(tester, const AgreementChatScreen(agreementId: 'a1'), overrides: guestOverrides);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('dealStrip')), findsOneWidget);
      expect(find.text('iPhone 15 Pro Max, 256GB'), findsOneWidget);
      expect(find.byKey(const Key('dealCall')), findsNothing, reason: 'preview and providers that can’t connect calls show no button');
    });

    testWidgets('with calls available, tapping call explains it first: Cleer rings you, numbers stay hidden, recorded', (tester) async {
      await pumpScreen(tester, const AgreementChatScreen(agreementId: 'a1'), overrides: [
        ...guestOverrides,
        dealCallAvailableProvider('a1').overrideWith((ref) async => true),
      ]);
      await tester.pumpAndSettle();
      await tester.tap(find.byKey(const Key('dealCall')));
      await tester.pumpAndSettle();
      expect(find.textContaining('Neither of you sees the other’s number. Calls are recorded.'), findsOneWidget);
      await tester.tap(find.text('Not now'));
      await tester.pumpAndSettle();
      expect(find.byType(AlertDialog), findsNothing);
    });
  });

  group('home', () {
    test('"We’ve missed you" only after 30 quiet days, with nothing open', () {
      final now = DateTime.now();
      final old = [_deal('o', daysAgo: 45)], recent = [_deal('r', daysAgo: 10)];
      expect(winBackDue(isNewUser: false, open: const [], finished: old, now: now), isTrue);
      expect(winBackDue(isNewUser: false, open: const [], finished: [...old, ...recent], now: now), isFalse);
      expect(winBackDue(isNewUser: false, open: recent, finished: old, now: now), isFalse);
      expect(winBackDue(isNewUser: true, open: const [], finished: const [], now: now), isFalse);
    });

    test('pay again: sellers I paid in deals that finished cleanly, newest first, one each, three at most', () {
      final list = [
        _deal('1', recipient: 'ada', daysAgo: 9),
        _deal('2', recipient: 'ada', daysAgo: 1),
        _deal('3', recipient: 'bayo', recipientName: 'Bayo Ade', daysAgo: 3),
        _deal('4', recipient: 'chi', status: AgreementStatus.cancelled, daysAgo: 2),
        _deal('5', sender: 'someone', recipient: 'me', daysAgo: 2),
        _deal('6', recipient: 'dayo', daysAgo: 5),
        _deal('7', recipient: 'efe', daysAgo: 6),
      ];
      expect(payAgainCandidates(list, 'me').map((a) => a.id), ['2', '3', '6']);
      expect(shortPersonName('Ada  Okafor'), 'Ada O.');
      expect(shortPersonName('Seller'), 'Seller');
    });

    testWidgets('your AI agents: the helper, growth and autopilot open; the WhatsApp sales agent says coming soon', (tester) async {
      await pumpScreen(tester, const Scaffold(body: SingleChildScrollView(child: HomeAgents())), overrides: guestOverrides);
      await tester.pumpAndSettle();
      expect(find.text('Your AI agents'), findsOneWidget);
      expect(find.descendant(of: find.byKey(const ValueKey('home-agent-sales')), matching: find.text('Coming soon')), findsOneWidget);
      for (final k in ['helper', 'growth', 'autopilot']) {
        expect(find.descendant(of: find.byKey(ValueKey('home-agent-$k')), matching: find.text('Coming soon')), findsNothing);
      }
    });

    testWidgets('pay again shows short names, never a number', (tester) async {
      final me = SampleData.guestUser;
      await pumpScreen(tester, Scaffold(body: HomePayAgain(finished: [_deal('1', sender: me.id), _deal('2', sender: me.id, recipient: 'b', recipientName: 'Bayo Ade', daysAgo: 2)], me: me)),
          overrides: guestOverrides);
      await tester.pumpAndSettle();
      expect(find.text('Pay again'), findsOneWidget);
      expect(find.text('Ada O.'), findsOneWidget);
      expect(find.text('Bayo A.'), findsOneWidget);
    });
  });

  group('after release', () {
    testWidgets('invite your next seller: the app’s own reward rule, a ready message, and the real count', (tester) async {
      await pumpScreen(tester, const InviteNextSellerScreen(released: '₦48,000 released to Ada O.'), overrides: [
        referralSummaryProvider.overrideWith((ref) async => const ReferralSummary(code: 'TUNDE1', earned: 0, pending: 0, referrals: [
          Referral(name: 'A', status: ReferralStatus.paid),
          Referral(name: 'B', status: ReferralStatus.joined),
          Referral(name: 'C', status: ReferralStatus.invited),
          Referral(name: 'D', status: ReferralStatus.rejected),
        ])),
      ]);
      await tester.pumpAndSettle();
      expect(find.text('₦48,000 released to Ada O.'), findsOneWidget);
      expect(find.textContaining('You get ₦1,000 and they get ₦500 when they complete a deal of ₦10,000 or more with someone other than you.'), findsOneWidget);
      expect(find.textContaining('Join with my code TUNDE1'), findsOneWidget);
      expect(find.text('2 people joined from your invites'), findsOneWidget);
    });
  });
}
