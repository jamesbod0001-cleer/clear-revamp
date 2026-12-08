import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/providers/guest/sample_buy2.dart';
import 'package:cleer/ui/core/format/naira.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/storefront/reorder/reorder_screen.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

import 'screenshots/harness.dart';

class _GuestOn extends GuestMode {
  @override
  bool build() => true;
}

void main() {
  test('the price line says how much it moved and since when', () {
    final when = DateTime(2026, 11, 8, 12);
    expect(reorderPriceLine(82000, 84000, when), tr.buy2PriceUp(naira(2000), '8 Nov'));
    expect(reorderPriceLine(82000, 80000, when), tr.buy2PriceDown(naira(2000), '8 Nov'));
    expect(reorderPriceLine(82000, 82000, when), tr.buy2PriceSame('8 Nov'));
  });

  testWidgets('the preview order: today’s price, what moved, the total, and ordering opens the same listing', (tester) async {
    String? opened;
    await pumpScreen(
      tester,
      const ReorderScreen(agreementId: 'deal-rice'),
      size: const Size(390, 1300),
      overrides: [guestModeProvider.overrideWith(_GuestOn.new)],
      extraRoutes: [GoRoute(path: '/s/:handle', builder: (_, s) {
        opened = s.uri.toString();
        return const Text('shop');
      })],
    );
    await tester.pumpAndSettle();
    expect(find.text('Rice, 50kg bag, long grain'), findsOneWidget);
    expect(find.text('Halima Foods'), findsOneWidget);
    expect(find.byKey(const Key('reorder-price-line')), findsOneWidget);
    expect(find.text(reorderPriceLine(82000, 84000, DateTime.parse(SampleBuy2.reorder()['lastAt'] as String))), findsOneWidget);
    expect(find.textContaining(naira(84000 + PaymentBreakdown.of(item: 84000).buyerFee)), findsWidgets);
    await tester.tap(find.byKey(const Key('reorder-pay')));
    await tester.pumpAndSettle();
    expect(opened, '/s/halima-foods?listing=pl-rice-1');
  });

  testWidgets('a listing that isn’t on sale any more sends the buyer to compare sellers', (tester) async {
    await pumpScreen(
      tester,
      const ReorderScreen(agreementId: 'd1'),
      size: const Size(390, 1300),
      overrides: [reorderInfoProvider('d1').overrideWith((ref) async => {...SampleBuy2.reorder(), 'available': false})],
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('reorder-unavailable')), findsOneWidget);
    expect(find.text(tr.buy2ReorderCompare), findsOneWidget);
    expect(find.text(tr.buy2ReorderPay), findsNothing);
  });

  testWidgets('the entry shows only for an order that can be repeated', (tester) async {
    await pumpScreen(
      tester,
      const Scaffold(body: Column(children: [ReorderEntry(agreementId: 'a'), ReorderEntry(agreementId: 'b')])),
      overrides: [
        reorderInfoProvider('a').overrideWith((ref) async => SampleBuy2.reorder()),
        reorderInfoProvider('b').overrideWith((ref) async => const {'reorderable': false}),
      ],
    );
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('reorder-entry')), findsOneWidget);
    expect(find.text(tr.buy2ReorderEntrySub('Halima Foods', naira(84000))), findsOneWidget);
  });
}
