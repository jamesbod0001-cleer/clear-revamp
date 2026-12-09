import 'package:cleer/ui/chat/widgets/chat_link_guard.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/payment_problems/payment_problem_screens.dart' show FakeAlertWarning;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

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
  });
}
