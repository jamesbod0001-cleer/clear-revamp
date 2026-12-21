import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/providers/guest/sample_sell.dart';
import 'package:cleer/domain/providers/payment_link/payment_link_provider.dart';
import 'package:cleer/ui/payment_links/checkout/payment_link_checkout_screen.dart';
import 'package:cleer/ui/payment_links/pay_code/buyer_guard_screens.dart';
import 'package:cleer/ui/payment_links/pay_code/pay_code_entry_screen.dart';
import 'package:cleer/ui/payment_links/pay_code/pay_code_guard_screens.dart';
import 'package:cleer/ui/payment_links/pay_code/pay_kit_screens.dart';
import 'package:cleer/ui/payment_links/widgets/payment_link_detail_screen.dart';
import 'package:cleer/ui/payment_links/widgets/payment_links_screen.dart';
import 'package:cleer_core/cleer_core.dart' show PayCodeState;
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'screenshots/harness.dart';

class _GuestOn extends GuestMode {
  @override
  bool build() => true;
}

final _guest = [guestModeProvider.overrideWith(_GuestOn.new)];
const _tall = Size(390, 2200);

Future<void> _tap(WidgetTester tester, Finder f) async {
  await tester.ensureVisible(f);
  await tester.tap(f);
  await settle(tester);
}

void main() {
  final live = SampleSell.links[0];
  final review = SampleSell.links[1];

  testWidgets('Pay-Link-Detail shows what the link brought in, where sales came from, and opens the kit', (tester) async {
    await pumpScreen(tester, PaymentLinkDetailScreen(link: live), size: _tall, overrides: _guest);
    expect(find.text('Paid through this link'), findsOneWidget);
    expect(find.text('Being held now'), findsOneWidget);
    expect(find.text('Take new orders from this link'), findsOneWidget);
    expect(find.text('Where your sales came from · this month'), findsOneWidget);
    expect(find.textContaining('Video · code HEAD45'), findsOneWidget);
    // PayBtn-8: the new order, paid and held, with the buyer's first name and area only.
    expect(find.text('New order · paid and held'), findsOneWidget);
    expect(find.text('Ngozi, Ikeja · came from your video'), findsOneWidget);
    expect(find.text('₦45,000'), findsWidgets);
    expect(find.text('Rider · ₦2,000, already paid'), findsOneWidget);
    expect(find.byKey(const Key('detail-send-a8')), findsOneWidget);
    expect(find.text('Someone used your pictures with their own code'), findsOneWidget);
    await _tap(tester, find.byKey(const Key('detail-kit')));
    expect(find.text('Add Pay via Cleer'), findsOneWidget);
    expect(find.text('HEAD45'), findsWidgets);
    await _tap(tester, find.byKey(const Key('kit-video')));
    expect(find.text('In a video'), findsWidgets);
    expect(find.byKey(const Key('video-say')), findsOneWidget);
  });

  testWidgets('a link still being checked says so on its detail page', (tester) async {
    await pumpScreen(tester, PaymentLinkDetailScreen(link: review), size: _tall, overrides: _guest);
    expect(find.byKey(const Key('detail-pay-code-state')), findsOneWidget);
    expect(find.textContaining('Cleer is checking this pay code'), findsOneWidget);
  });

  testWidgets('the links list shows each pay code and opens the limits', (tester) async {
    await pumpScreen(tester, const PaymentLinksScreen(), size: _tall, overrides: _guest);
    expect(find.textContaining('HEAD45'), findsOneWidget);
    expect(find.textContaining('Not open yet'), findsOneWidget);
    await _tap(tester, find.byKey(const Key('links-pay-code-limits')));
    expect(find.text('Pay code limits'), findsWidgets);
  });

  testWidgets('Guard-1 lists the checks and sends a photographed item to review', (tester) async {
    await pumpScreen(tester, TurnOnPayCodeScreen(linkId: review.id), size: _tall, overrides: _guest);
    expect(find.text('Turn on Pay via Cleer'), findsOneWidget);
    expect(find.byKey(const Key('guard-check-id')), findsOneWidget);
    expect(find.byKey(const Key('guard-check-bank')), findsOneWidget);
    expect(find.byKey(const Key('guard-check-photo')), findsOneWidget);
    expect(find.byKey(const Key('guard-check-review')), findsOneWidget);
    expect(find.textContaining('TUNDE ADEYEMI'), findsOneWidget);
    await _tap(tester, find.byKey(const Key('guard-create-primary')));
    expect(find.text('Cleer is checking this pay code'), findsOneWidget);
  });

  testWidgets('Guard-2 shows today’s code to write beside the item', (tester) async {
    await pumpScreen(tester, LiveProofScreen(linkId: review.id, title: review.title), size: _tall, overrides: _guest);
    expect(find.text('Write this on paper and put it next to the item'), findsOneWidget);
    expect(find.byKey(const Key('guard-proof-code')), findsOneWidget);
    expect(find.text('No photos from your gallery, the internet or a screenshot.'), findsOneWidget);
  });

  testWidgets('Guard-3 says what Cleer looks at and goes back to the links', (tester) async {
    await pumpScreen(tester, PayCodeReviewScreen(linkId: review.id, title: review.title), size: _tall, overrides: _guest);
    expect(find.text('Cleer is checking this pay code'), findsOneWidget);
    expect(find.text('The price is in the normal range for this item'), findsOneWidget);
    expect(find.byKey(const Key('guard-review-primary')), findsOneWidget);
  });

  testWidgets('Guard-7 tells the seller their advert was copied', (tester) async {
    final status = SampleSell.payCodeStatus(live.id);
    await pumpScreen(tester, CopiedAdvertScreen(status: status, alert: status.copyAlerts.first), size: _tall, overrides: _guest);
    expect(find.text('Someone used your pictures with their own code'), findsOneWidget);
    expect(find.text('Paused · under review'), findsOneWidget);
    expect(find.textContaining('Still working'), findsOneWidget);
    expect(find.byKey(const Key('guard-copied-support')), findsOneWidget);
  });

  testWidgets('Guard-8 lists every band with its limit', (tester) async {
    await pumpScreen(tester, const PayCodeLimitsScreen(), size: _tall, overrides: _guest);
    expect(find.text('Pay code limits'), findsWidgets);
    expect(find.textContaining('New account'), findsOneWidget);
    expect(find.textContaining('At risk'), findsOneWidget);
    expect(find.text('Always, for everyone'), findsOneWidget);
    expect(find.textContaining('reports pause a code'), findsOneWidget);
  });

  testWidgets('Guard-4 asks the buyer to check the seller, then shows checkout', (tester) async {
    await pumpScreen(tester, const PaymentLinkCheckoutScreen(handle: 'tunde', slug: 'headphones'), size: _tall, overrides: _guest);
    expect(find.text('Is this the seller you saw?'), findsOneWidget);
    expect(find.textContaining('Tunde’s Gadgets'), findsWidgets);
    await _tap(tester, find.byKey(const Key('guard-buyer-yes')));
    expect(find.text('Is this the seller you saw?'), findsNothing);
    expect(find.text('Wireless headphones'), findsOneWidget);
  });

  testWidgets('Guard-5: a different name stops the buyer and lets them report', (tester) async {
    await pumpScreen(tester, const PaymentLinkCheckoutScreen(handle: 'tunde', slug: 'headphones'), size: _tall, overrides: _guest);
    await _tap(tester, find.byKey(const Key('guard-buyer-no')));
    expect(find.text('Stop. Don’t pay yet'), findsOneWidget);
    expect(find.text('You have not been charged.'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('guard-stop-saw')), 'Lagos Phone Hub');
    await _tap(tester, find.byKey(const Key('guard-stop-report')));
    expect(find.byKey(const Key('guard-stop-reported')), findsOneWidget);
  });

  testWidgets('a code still being checked shows Not open yet to buyers', (tester) async {
    await pumpScreen(tester, const PaymentLinkCheckoutScreen(handle: 'tunde', slug: 'iphone12'), size: _tall, overrides: _guest);
    expect(find.text('Not open yet'), findsWidgets);
  });

  testWidgets('Guard-6: a paused code warns against paying another way', (tester) async {
    final paused = PaymentLink(id: 'p', title: 'iPhone 12', slug: 'x', handle: 'tunde', amount: 385000, payCode: 'IPHO12', guardState: PayCodeState.paused, seller: live.seller);
    await pumpScreen(tester, PausedCodePage(link: paused), size: _tall, overrides: _guest);
    expect(find.text('This pay code is paused'), findsOneWidget);
    expect(find.textContaining('That is the scam'), findsOneWidget);
    await _tap(tester, find.byKey(const Key('guard-paused-watch')));
    expect(find.text('We’ll tell you when it’s checked'), findsOneWidget);
    expect(find.byKey(const Key('guard-paused-find')), findsOneWidget);
  });

  testWidgets('PayBtn-5: a buyer types a pay code and finds the item', (tester) async {
    await pumpScreen(tester, const PayCodeEntryScreen(), size: _tall, overrides: _guest);
    expect(find.text('Got a pay code?'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('pay-code-field')), 'head45');
    await tester.pump();
    await _tap(tester, find.byKey(const Key('pay-code-primary')));
    expect(find.text('Code found · check this is what you saw'), findsOneWidget);
    expect(find.byKey(const Key('pay-code-seller')), findsOneWidget);
  });

  testWidgets('PayBtn-5: an unknown code says it was not found', (tester) async {
    await pumpScreen(tester, const PayCodeEntryScreen(initialCode: 'ZZZZ99'), size: _tall, overrides: _guest);
    await _tap(tester, find.byKey(const Key('pay-code-primary')));
    expect(find.byKey(const Key('pay-code-missing')), findsOneWidget);
  });

  testWidgets('QR-Scan only opens real Cleer links', (tester) async {
    await pumpScreen(tester, const QrScanScreen(cameraSupported: false), size: _tall, overrides: _guest);
    expect(find.text('Scan a Cleer code'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('qr-paste')), 'https://bad.example/p/tunde/headphones');
    await tester.pump();
    expect(find.textContaining('isn’t a Cleer code'), findsOneWidget);
  });

  testWidgets('PayBtn-3: the picture can change size and show the code', (tester) async {
    await pumpScreen(tester, PayPictureScreen(link: live, payCode: 'HEAD45'), size: _tall, overrides: _guest);
    expect(find.text('Show the QR code'), findsOneWidget);
    expect(find.textContaining('HEAD45'), findsWidgets);
    await _tap(tester, find.byKey(const Key('picture-size-story')));
    expect(find.byKey(const Key('picture-save')), findsOneWidget);
  });
}
