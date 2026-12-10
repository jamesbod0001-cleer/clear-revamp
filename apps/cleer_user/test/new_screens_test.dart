import 'package:cleer/domain/providers/payment_link/payment_link_provider.dart';
import 'package:cleer/ui/payment_links/widgets/pay_via_cleer_guide.dart';
import 'package:cleer/ui/security/scam_shield/scam_shield_screen.dart';
import 'package:cleer/ui/storefront/widgets/seller_card_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'screenshots/details_test.dart' show guestOverrides;
import 'screenshots/harness.dart';

void main() {
  testWidgets('scam shield: check a sample, payment alerts and real protections', (tester) async {
    await pumpScreen(tester, const ScamShieldScreen(), size: const Size(390, 1500), overrides: guestOverrides);
    expect(find.text('Scam shield'), findsOneWidget);
    await tester.tap(find.text('Reported account'));
    await tester.pump();
    await tester.tap(find.text('Check reports'));
    await tester.pumpAndSettle();
    expect(find.text('7 scam reports'), findsOneWidget);
    expect(find.text('Add my report'), findsOneWidget);
    await snap(tester, 'shield_check');
    await tester.tap(find.text('Payment alerts'));
    await tester.pumpAndSettle();
    expect(find.text('Ignore the alert. Check Cleer.'), findsOneWidget);
    expect(find.text('Funds secured'), findsOneWidget);
    expect(find.text('Not paid'), findsOneWidget);
    await snap(tester, 'shield_alert');
    await tester.tap(find.text('Your protection'));
    await tester.pumpAndSettle();
    expect(find.text('Payouts only to accounts in your name'), findsOneWidget);
    expect(find.text('Always on'), findsNWidgets(5));
    expect(find.text('Cleer will never'), findsOneWidget);
    expect(find.textContaining('SIM'), findsNothing, reason: 'only protections that exist are listed');
    await snap(tester, 'shield_prot');
    expect(tester.takeException(), isNull);
  });

  testWidgets('the free checker page shows only the checker', (tester) async {
    await pumpScreen(tester, const ScamShieldScreen(publicChecker: true), size: const Size(390, 900), overrides: guestOverrides);
    expect(find.text('Check reports'), findsOneWidget);
    expect(find.text('Payment alerts'), findsNothing);
    expect(find.text('Your protection'), findsNothing);
  });

  testWidgets('seller card shows figures from finished deals and the copycat warning', (tester) async {
    await pumpScreen(tester, const SellerCardScreen(), size: const Size(390, 844), overrides: guestOverrides);
    for (final t in ['Your seller card', 'Adaeze Styles', 'ID verified', '214', 'deals done', '0.9%', 'disputed', '2 days', 'avg. delivery', 'Add to Instagram bio', 'Share on WhatsApp status']) {
      expect(find.text(t), findsOneWidget, reason: t);
    }
    expect(find.textContaining('Not a Cleer seller', findRichText: true), findsOneWidget);
    await snap(tester, 'seller_card');
    expect(tester.takeException(), isNull);
  });

  testWidgets('Pay via Cleer guide gives the button code and each place to use it', (tester) async {
    const link = PaymentLink(id: 'l', handle: 'tunde8k2', slug: 'phone-ab12', title: 'iPhone 13', amount: 380000);
    await pumpScreen(tester, const PayViaCleerGuideScreen(link: link), size: const Size(390, 2400), overrides: guestOverrides);
    expect(find.text('Add Pay via Cleer'), findsOneWidget);
    expect(find.textContaining('class="cleer-pay"'), findsOneWidget);
    expect(find.textContaining('/button.js'), findsOneWidget);
    for (final t in ['1. Your website or online store', '2. Where code isn’t allowed', '3. Instagram, TikTok and X bio', '4. WhatsApp', '5. Facebook and Instagram ads', '6. Flyers, packaging and your shop counter']) {
      expect(find.text(t), findsOneWidget, reason: t);
    }
    await snap(tester, 'pay_guide');
    expect(tester.takeException(), isNull);
  });

  testWidgets('PayBtn-2: the seller picks mint, navy or small and the code follows', (tester) async {
    const link = PaymentLink(id: 'l', handle: 'tunde8k2', slug: 'phone-ab12', title: 'iPhone 13', amount: 380000);
    await pumpScreen(tester, const PayViaCleerGuideScreen(link: link), size: const Size(390, 2400), overrides: guestOverrides);
    for (final t in ['Mint button', 'Navy button', 'Small']) {
      expect(find.text(t), findsOneWidget, reason: t);
    }
    expect(find.textContaining('data-theme="mint"'), findsOneWidget);
    await tester.tap(find.text('Navy button'));
    await tester.pumpAndSettle();
    expect(find.textContaining('data-theme'), findsNothing);
    await tester.tap(find.text('Small'));
    await tester.pumpAndSettle();
    expect(find.textContaining('data-size="small"'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  test('the button code only ever points at the link, with the style the script knows', () {
    const url = 'https://cleerpayments.com/p/tunde/headphones';
    expect(payButtonEmbed(url), contains('class="cleer-pay" data-theme="mint"'));
    expect(payButtonEmbed(url, style: PayButtonStyle.navy), contains('class="cleer-pay">'));
    expect(payButtonEmbed(url, style: PayButtonStyle.small), contains('data-size="small"'));
    for (final st in PayButtonStyle.values) {
      expect(payButtonEmbed(url, style: st), startsWith('<a href="$url"'));
    }
  });
}
