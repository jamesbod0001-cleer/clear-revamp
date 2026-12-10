import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/ui/security/blocked/blocked_people.dart';
import 'package:cleer/ui/chat/widgets/chat_link_guard.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/payment_problems/payment_problem_screens.dart' show FakeAlertWarning;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:result_dart/result_dart.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_api/cleer_api.dart';
import 'package:cleer/ui/chat/widgets/agreement_chat_screen.dart' show ScamWarningCard;

import 'screenshots/harness.dart';

void main() {
  testWidgets('links that don’t go to Cleer are hidden and their host named; Cleer links stay', (tester) async {
    await pumpScreen(tester, const SizedBox());
    expect(isCleerLink('https://cleerpayments.com/pay/7KQ2M'), isTrue);
    expect(isCleerLink('https://app.cleerpayments.com/s/halima'), isTrue);
    // cleer.ng is not a Cleer address: a link to it is hidden like any other outside link.
    expect(isCleerLink('https://app.cleer.ng/s/halima'), isFalse);
    expect(isCleerLink('https://cleer.ng/p/tunde'), isFalse);
    expect(isCleerLink('https://cleer-payments.com.ng/login'), isFalse);
    expect(isCleerLink('https://cleerpayments.com@evil.io/x'), isFalse);
    expect(isCleerLink('https://cleerpayments.com.evil.io/x'), isFalse);

    final (text, hosts) = hideOutsideLinks('Pay here: https://cleer-payments.com.ng/verify?id=1. Or www.badsite.io, not https://cleerpayments.com/pay/7KQ2M');
    expect(text, 'Pay here: ${tr.buyLinkHiddenInline}. Or ${tr.buyLinkHiddenInline}, not https://cleerpayments.com/pay/7KQ2M');
    expect(hosts, ['cleer-payments.com.ng', 'www.badsite.io']);
    expect(hideOutsideLinks('No links here').$2, isEmpty);
  });

  testWidgets('the hidden-link note says where it went and offers the link checker', (tester) async {
    await pumpScreen(tester, const Scaffold(body: HiddenLinkNote(hosts: ['cleer-payments.com.ng'])));
    expect(find.text(tr.buyLinkHidden), findsOneWidget);
    expect(find.text(tr.buyLinkLooksLike('cleer-payments.com.ng')), findsOneWidget);
    expect(find.text(tr.buyCheckLink), findsOneWidget);
    // A page dressed up as Cleer gets the board's words.
    expect(find.text('Link hidden: it doesn’t go to Cleer'), findsOneWidget);
    expect(find.text('We hid a link in this chat'), findsOneWidget);
    expect(find.text('It looks like a Cleer page but isn’t. Pages like this are made to steal your password or card.'), findsOneWidget);
    expect(find.text('Looks like cleer-payments.com.ng'), findsOneWidget);
    expect(find.text('Real Cleer links end in cleerpayments.com.'), findsOneWidget);
  });

  testWidgets('any other outside link is hidden too, without being called a copy of Cleer', (tester) async {
    await pumpScreen(tester, const Scaffold(body: HiddenLinkNote(hosts: ['www.badsite.io'])));
    expect(find.text('We hid a link in this chat'), findsOneWidget);
    expect(find.text('It goes to www.badsite.io'), findsOneWidget);
    expect(find.text('Pages like this can be made to look like Cleer to steal a password or card.'), findsOneWidget);
    expect(find.textContaining('It looks like a Cleer page'), findsNothing);
    expect(looksLikeCleer('CLEER-payments.com.ng'), isTrue);
    expect(looksLikeCleer('www.badsite.io'), isFalse);
  });

  testWidgets('the seller is told a bank alert is not proof', (tester) async {
    await pumpScreen(tester, const Scaffold(body: FakeAlertWarning()));
    expect(find.text(tr.buyFakeAlertTitle), findsOneWidget);
    expect(find.textContaining(tr.buyFakeAlertNotProofBody, findRichText: true), findsOneWidget);
    expect(find.byKey(const Key('fake-alert-report')), findsNothing, reason: 'no deal, nothing to report');
  });

  testWidgets('Scam-Fake-Alert: the seller can report a fake alert once, and is told to keep the item', (tester) async {
    final kyc = _Kyc();
    await pumpScreen(tester, const Scaffold(body: FakeAlertWarning(agreementId: 'a1')),
        overrides: [kycRepositoryProvider.overrideWithValue(kyc), guestModeProvider.overrideWith(_GuestOff.new)]);
    await tester.tap(find.byKey(const Key('fake-alert-report')));
    await settle(tester);
    expect(kyc.asked.single, 'reportChat {agreementId: a1, reason: FAKE_ALERT}');
    expect(find.byKey(const Key('fake-alert-reported')), findsOneWidget);
    expect(find.byKey(const Key('fake-alert-report')), findsNothing);
  });

  test('phone and account numbers in the other person’s message are hidden', () {
    expect(hideNumbers('Just transfer to my OPay 08123456789 directly'), 'Just transfer to my OPay [number hidden] directly');
    expect(hideNumbers('Acct 0123 456 789 GTB'), 'Acct [number hidden] GTB');
    expect(hideNumbers('Call +234 803 123 4567 when you reach'), 'Call [number hidden] when you reach');
    expect(hideNumbers('I will bring 2 bags on the 12th'), 'I will bring 2 bags on the 12th');
  });

  testWidgets('a fake member of staff: the buyer can report them or keep the money held; the sender is offered nothing', (tester) async {
    final kyc = _Kyc();
    final warning = ChatMessage(id: 'w1', senderId: 'SYSTEM', kind: ChatKind.warning, createdAt: DateTime(2026, 12, 9, 10),
        body: 'This is not Cleer. Real Cleer staff only reply in Help & support, never in a deal chat, and never ask for a release, PIN or code.',
        flagReason: 'FAKE_STAFF', aboutUserId: 'adaeze');
    await pumpScreen(tester, Scaffold(body: ScamWarningCard(message: warning, agreementId: 'a1', forMe: true)), overrides: [kycRepositoryProvider.overrideWithValue(kyc)]);
    expect(find.text('This is not Cleer'), findsOneWidget);
    expect(find.text('Real Cleer staff only reply in Help & support, never in a deal chat, and never ask for a release, PIN or code.'), findsOneWidget);
    expect(find.text('Report and block'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('scam-report')));
    await tester.pumpAndSettle();
    expect(kyc.asked, ['blockPerson {agreementId: a1, reason: FAKE_STAFF, userId: adaeze}']);
    expect(find.text('Reported and blocked. They can\'t message you or start a new deal with you. A person at Cleer will look at this chat.'), findsOneWidget);

    await tester.pumpWidget(const SizedBox.shrink());
    await pumpScreen(tester, Scaffold(body: ScamWarningCard(message: warning, agreementId: 'a1', forMe: false)), overrides: [kycRepositoryProvider.overrideWithValue(kyc)]);
    expect(find.byKey(const ValueKey('scam-report')), findsNothing, reason: 'the person the warning is about');
  });

  testWidgets('paying outside Cleer: the board’s words, and the buyer can report the seller', (tester) async {
    final warning = ChatMessage(id: 'w2', senderId: 'SYSTEM', kind: ChatKind.warning, createdAt: DateTime(2026, 12, 9, 10), body: 'x', flagReason: 'PAY_DIRECT', aboutUserId: 'adaeze');
    await pumpScreen(tester, Scaffold(body: ScamWarningCard(message: warning, agreementId: 'a1', forMe: true)), overrides: [kycRepositoryProvider.overrideWithValue(_Kyc())]);
    expect(find.text('Paying outside Cleer isn’t protected'), findsOneWidget);
    expect(find.text('Only money paid through Cleer is protected. Never transfer to a personal account for a Cleer deal.'), findsOneWidget);
    expect(find.text('We also remove phone numbers and account details from deal chats.'), findsOneWidget);
    expect(find.text('Report this seller'), findsOneWidget);
    expect(find.text('Pay safely through Cleer'), findsOneWidget);
  });

  testWidgets('Blocked people: the list, and unblock', (tester) async {
    final kyc = _Kyc()..blocks.add({'userId': 'adaeze', 'name': 'Adaeze Okafor', 'at': '2026-12-09T10:00:00Z'});
    await pumpScreen(tester, const BlockedPeopleScreen(), overrides: [kycRepositoryProvider.overrideWithValue(kyc), guestModeProvider.overrideWith(_GuestOff.new)]);
    expect(find.text('Blocked people'), findsOneWidget);
    expect(find.text('Adaeze Okafor'), findsOneWidget);
    expect(find.text('Blocked 9 Dec 2026'), findsOneWidget);
    await tester.tap(find.byKey(const Key('unblock-adaeze')));
    await tester.pumpAndSettle();
    expect(kyc.asked.last, 'myBlocks {}');
    expect(kyc.asked, contains('unblockPerson {userId: adaeze}'));
    expect(find.text('Adaeze Okafor is unblocked.'), findsOneWidget);
    expect(find.text("You haven't blocked anyone."), findsOneWidget);
  });
}

class _Kyc extends Fake implements KycRepository {
  final asked = <String>[];
  final blocks = <Map<String, dynamic>>[];
  @override
  Future<ResultDart<Map<String, dynamic>, DataFailure>> accountAction(String action, [Map<String, dynamic> payload = const {}]) async {
    asked.add('$action $payload');
    if (action == 'myBlocks') return Success({'blocks': blocks});
    if (action == 'unblockPerson') blocks.removeWhere((b) => b['userId'] == payload['userId']);
    return const Success({'ok': true, 'reported': true});
  }
}

class _GuestOff extends GuestMode {
  @override
  bool build() => false;
}
