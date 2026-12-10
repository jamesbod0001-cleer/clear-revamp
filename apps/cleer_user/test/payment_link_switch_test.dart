import 'package:cleer/domain/providers/payment_link/payment_link_provider.dart';
import 'package:cleer/ui/payment_links/widgets/payment_link_detail_screen.dart';
import 'package:cleer/ui/payment_links/widgets/payment_links_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'screenshots/harness.dart';

class _Links extends UserPaymentLinks {
  _Links(this.links);
  final List<PaymentLink> links;
  final calls = <(String, bool)>[];
  @override
  Future<List<PaymentLink>> build() async => links;
  @override
  Future<void> setActive(String id, bool active) async => calls.add((id, active));
}

const _link = PaymentLink(id: 'l1', title: 'Ankara set', slug: 'ankara', handle: 'ada', amount: 15000);

void main() {
  testWidgets('an ordinary payment link can be switched off', (tester) async {
    final links = _Links([_link]);
    await pumpScreen(tester, const PaymentLinkDetailScreen(link: _link), size: const Size(390, 1800),
        overrides: [userPaymentLinksProvider.overrideWith(() => links)]);
    await tester.pump();
    expect(find.text('Take new orders from this link'), findsOneWidget);
    await tester.tap(find.byType(Switch));
    await tester.pump();
    expect(links.calls, [('l1', false)]);
    await tester.pump();
    expect(find.text('Paused · buyers see “Out of stock”'), findsOneWidget);
  });

  testWidgets('the links list says when there are none', (tester) async {
    await pumpScreen(tester, const PaymentLinksScreen(), size: const Size(390, 1800),
        overrides: [userPaymentLinksProvider.overrideWith(() => _Links([]))]);
    await tester.pump();
    expect(find.textContaining('You have no payment links yet'), findsOneWidget);
  });

  testWidgets('the links list marks links that are off', (tester) async {
    await pumpScreen(tester, const PaymentLinksScreen(), size: const Size(390, 1800), overrides: [
      userPaymentLinksProvider.overrideWith(() => _Links([
            const PaymentLink(id: 'l2', title: 'Sold out', slug: 's', handle: 'ada', amount: 1000, active: false),
          ])),
    ]);
    await tester.pump();
    expect(find.textContaining('Off · '), findsOneWidget);
    expect(find.textContaining('You have no payment links yet'), findsNothing);
  });
}
