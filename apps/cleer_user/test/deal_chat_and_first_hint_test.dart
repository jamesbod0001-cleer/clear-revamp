import 'dart:async';

import 'package:cleer/domain/providers/chat/chat_seen.dart';
import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/providers/guest/sample_data.dart';
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/ui/agreements/agreement_details/widgets/chat_tile.dart';
import 'package:cleer/ui/agreements/create_agreement/state/create_agreement_state.dart';
import 'package:cleer/ui/first_deal/first_deal_hint.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_core/models/v5/v5_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'screenshots/details_test.dart' show guestOverrides;
import 'screenshots/harness.dart';

final _at = DateTime(2026, 12, 12, 10);
ChatMessage _msg(String id, String from, int minutes, {String? body = 'Is it still available?', ChatKind kind = ChatKind.text}) =>
    ChatMessage(id: id, senderId: from, kind: kind, body: body, createdAt: _at.add(Duration(minutes: minutes)));

class _Guest extends GuestMode {
  _Guest(this.on);
  final bool on;
  @override
  bool build() => on;
}

class _Me extends UserProfile {
  @override
  FutureOr<User?> build() => SampleData.guestUser;
}

StorefrontEligibility _record(int completed) =>
    StorefrontEligibility(eligible: false, ninVerified: true, completedCount: completed, trustScore: 40, lostDisputes: 0, missing: const []);

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  group('which chat messages are new', () {
    final all = [_msg('1', 'them', 0), _msg('2', 'me', 1), _msg('3', 'them', 5), _msg('4', 'SYSTEM', 6, kind: ChatKind.warning), _msg('5', 'them', 9, body: null, kind: ChatKind.photo)];

    test('on a phone that never opened the chat, everything the other person sent is new', () {
      expect(unreadChat(all, me: 'me', seenAt: null).map((m) => m.id), ['1', '3', '5']);
    });

    test('after the chat was open, only what came later is new; my own messages and Cleer’s notes never are', () {
      expect(unreadChat(all, me: 'me', seenAt: _at.add(const Duration(minutes: 2))).map((m) => m.id), ['3', '5']);
      expect(unreadChat(all, me: 'me', seenAt: _at.add(const Duration(minutes: 9))), isEmpty);
    });

    test('when the chat was last open is kept on the phone, and never moves backwards', () async {
      final box = ProviderContainer();
      addTearDown(box.dispose);
      expect(await box.read(chatSeenProvider.future), isEmpty);
      await box.read(chatSeenProvider.notifier).mark('d1', _at);
      await box.read(chatSeenProvider.notifier).mark('d1', _at.subtract(const Duration(hours: 1)));
      expect(box.read(chatSeenProvider).value, {'d1': _at});

      // A fresh start of the app reads it back.
      final again = ProviderContainer();
      addTearDown(again.dispose);
      expect(await again.read(chatSeenProvider.future), {'d1': _at});
    });
  });

  group('the chat row on the deal page', () {
    Future<List<int>> open(WidgetTester tester, List<ChatMessage> messages) async {
      final opened = <int>[];
      await pumpScreen(tester, Scaffold(body: Column(children: [
        DealChatTile(agreementId: 'd1', otherFirstName: 'Adeola', place: ChatTilePlace.top, onOpen: () => opened.add(1)),
        const Text('the rest of the deal'),
        DealChatTile(agreementId: 'd1', otherFirstName: 'Adeola', place: ChatTilePlace.usual, onOpen: () => opened.add(2)),
      ])), overrides: [
        ...guestOverrides,
        userProfileProvider.overrideWith(_Me.new),
        dealChatMessagesProvider('d1').overrideWith((ref) async => messages),
      ]);
      await tester.pumpAndSettle();
      return opened;
    }

    final me = SampleData.guestUser.id;

    testWidgets('a message that has come in leads the page: how many, the latest one, and a count', (tester) async {
      final opened = await open(tester, [_msg('1', 'them', 0, body: 'Hello'), _msg('2', me, 1), _msg('3', 'them', 5)]);
      expect(find.byKey(const Key('chatTileNew')), findsOneWidget);
      expect(find.byKey(const Key('chatTile')), findsNothing, reason: 'shown once, at the top');
      expect(find.text('2 new messages from Adeola'), findsOneWidget);
      expect(find.text('Is it still available?'), findsOneWidget);
      expect(tester.widget<Text>(find.descendant(of: find.byKey(const Key('chatNewCount')), matching: find.byType(Text))).data, '2');
      // It sits above the rest of the page.
      expect(tester.getTopLeft(find.byKey(const Key('chatTileNew'))).dy, lessThan(tester.getTopLeft(find.text('the rest of the deal')).dy));
      await tester.tap(find.byKey(const Key('chatTileNew')));
      expect(opened, [1]);
    });

    testWidgets('one new photo reads as a photo', (tester) async {
      await open(tester, [_msg('1', 'them', 0, body: null, kind: ChatKind.photo)]);
      expect(find.text('1 new message from Adeola'), findsOneWidget);
      expect(find.text('Sent a photo'), findsOneWidget);
    });

    testWidgets('with nothing new, the row is in its usual place and says nothing about new messages', (tester) async {
      await open(tester, [_msg('1', me, 0)]);
      expect(find.byKey(const Key('chatTileNew')), findsNothing);
      expect(find.byKey(const Key('chatTile')), findsOneWidget);
      expect(find.text('Chat with Adeola'), findsOneWidget);
      expect(find.byKey(const Key('chatNewCount')), findsNothing);
      expect(tester.getTopLeft(find.byKey(const Key('chatTile'))).dy, greaterThan(tester.getTopLeft(find.text('the rest of the deal')).dy));
    });
  });

  group('the first-deal guide, inside the steps of making a deal', () {
    test('each of the three steps has its own words for a buyer and for a seller', () {
      for (final step in [CreateAgreementStep.setup, CreateAgreementStep.additionalDetails, CreateAgreementStep.review]) {
        final buyer = firstDealHint(step, buyer: true)!, seller = firstDealHint(step, buyer: false)!;
        expect(buyer.title, seller.title);
        expect(buyer.body, isNot(seller.body), reason: step.name);
      }
      expect(firstDealHint(CreateAgreementStep.review, buyer: true)!.body, contains('The seller is paid only when you confirm'));
      expect(firstDealHint(CreateAgreementStep.review, buyer: false)!.body, contains('Deliver only when the deal shows as paid'));
    });

    test('paying and the pages after it carry no hint', () {
      for (final step in [CreateAgreementStep.payment, CreateAgreementStep.fundsSecured, CreateAgreementStep.agreementCreated]) {
        expect(firstDealHint(step, buyer: true), isNull);
      }
    });

    Future<void> open(WidgetTester tester, {required int completed, bool guest = false}) => pumpScreen(
          tester,
          const Scaffold(body: FirstDealHintCard(step: CreateAgreementStep.setup, buyer: true)),
          overrides: [
            // The preview's stand-ins, with its "looking around" switch replaced by this test's own.
            guestOverrides[0], guestOverrides[2],
            guestModeProvider.overrideWith(() => _Guest(guest)),
            storefrontEligibilityProvider.overrideWith((ref) async => _record(completed)),
          ],
        );

    testWidgets('someone who has not finished a deal sees it', (tester) async {
      await open(tester, completed: 0);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('firstDealHint')), findsOneWidget);
      expect(find.text('Your first deal: say what it is'), findsOneWidget);
    });

    testWidgets('someone who has finished a deal does not, and neither does the preview', (tester) async {
      await open(tester, completed: 3);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('firstDealHint')), findsNothing);
      await tester.pumpWidget(const SizedBox.shrink());
      await open(tester, completed: 0, guest: true);
      await tester.pumpAndSettle();
      expect(find.byKey(const Key('firstDealHint')), findsNothing);
    });
  });
}
