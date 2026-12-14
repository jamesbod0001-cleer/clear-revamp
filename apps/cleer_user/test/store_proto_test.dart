import 'package:cleer/ui/storefront/proto/store_proto_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'screenshots/details_test.dart' show guestOverrides;
import 'screenshots/harness.dart';

Future<void> _tap(WidgetTester tester, String text) async {
  final f = find.text(text).first;
  await tester.ensureVisible(f);
  await tester.pump();
  await tester.tap(f);
  await tester.pump();
}

void main() {
  testWidgets('owner shop: header, stats, grid and filters', (tester) async {
    await pumpScreen(tester, const StoreProtoScreen(), size: const Size(390, 2300), overrides: guestOverrides);
    for (final t in ['Tunde’s Gadgets', 'cleerpayments.com/tunde', 'ID verified', 'Trust 92', 'This week', 'Add product', 'iPhone 15 Pro Max · 256GB', '−10% · 23h left', 'Out of stock · hidden']) {
      expect(find.text(t), findsWidgets, reason: t);
    }
    await snap(tester, 'store_owner_shop');
    await _tap(tester, 'Laptops');
    expect(find.text('HP EliteBook 840 G8'), findsOneWidget);
    expect(find.text('AirPods Pro (2nd gen)'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  testWidgets('buyer view hides owner tools and sold-out items', (tester) async {
    await pumpScreen(tester, const StoreProtoScreen(), size: const Size(390, 2300), overrides: guestOverrides);
    await _tap(tester, 'Buyer view');
    expect(find.text('Add product'), findsNothing);
    expect(find.text('Grow'), findsNothing);
    expect(find.text('20W fast charger + cable'), findsNothing);
    expect(find.text('Buy safely'), findsNWidgets(5));
    expect(find.text('Pay any amount'), findsOneWidget);
    await snap(tester, 'store_buyer');
  });

  testWidgets('new seller sees the three requirements, with no wait for completed deals; paused seller sees why', (tester) async {
    await pumpScreen(tester, const StoreProtoScreen(), size: const Size(390, 1600), overrides: guestOverrides);
    await _tap(tester, 'New seller');
    expect(find.text('Open your shop today'), findsOneWidget);
    expect(find.text('5+ completed transactions'), findsNothing);
    expect(find.text('Trust score 60 or higher'), findsNothing);
    expect(find.text('2 of 3'), findsOneWidget);
    await snap(tester, 'store_locked');
    await _tap(tester, 'Paused');
    expect(find.textContaining('Storefront paused.'), findsOneWidget);
  });

  testWidgets('reviews and about tabs', (tester) async {
    await pumpScreen(tester, const StoreProtoScreen(), size: const Size(390, 1600), overrides: guestOverrides);
    await _tap(tester, 'Reviews');
    expect(find.text('28 reviews'), findsOneWidget);
    expect(find.text('Chidi O.'), findsOneWidget);
    await snap(tester, 'store_reviews');
    await _tap(tester, 'About');
    expect(find.text('Computer Village, Ikeja'), findsOneWidget);
    await snap(tester, 'store_about');
  });

  testWidgets('grow: every section works on the sample shop', (tester) async {
    await pumpScreen(tester, const StoreProtoScreen(), size: const Size(390, 2600), overrides: guestOverrides);
    await _tap(tester, 'Grow');
    expect(find.text('Your sales funnel'), findsOneWidget);
    expect(find.text('Quick wins'), findsOneWidget);
    await snap(tester, 'store_grow_insights');
    await _tap(tester, 'Turn on');
    expect(find.text('✓ Done'), findsOneWidget);

    await _tap(tester, 'Warm leads');
    expect(find.text('Chidi O. · ₦1,150,000'), findsOneWidget);
    await snap(tester, 'store_grow_leads0');
    await _tap(tester, 'Nudge on WhatsApp');
    expect(find.text('Nudged'), findsNWidgets(2));
    await snap(tester, 'store_grow_leads');

    await _tap(tester, 'Share');
    expect(find.text('Share kit'), findsOneWidget);
    expect(find.text('WhatsApp catalogue'), findsOneWidget);
    await snap(tester, 'store_grow_share');

    await _tap(tester, 'Offers');
    await snap(tester, 'store_grow_offers0');
    expect(find.text('End price drop now'), findsOneWidget);
    expect(find.text('₦882,000'), findsOneWidget);
    await _tap(tester, 'End price drop now');
    expect(find.text('Start 10% off for 24h'), findsOneWidget);
    expect(find.text('Bundles'), findsOneWidget);
    expect(find.text('TUNDE5K · ₦5,000 off'), findsOneWidget);
    await snap(tester, 'store_grow_offers');

    await _tap(tester, 'Pay small-small');
    await snap(tester, 'store_grow_deposit0');
    expect(find.text('₦345,000'), findsOneWidget);
    expect(find.text('₦805,000'), findsOneWidget);
    await _tap(tester, '50%');
    expect(find.text('₦575,000'), findsNWidgets(2));
    await snap(tester, 'store_grow_deposit');

    await _tap(tester, 'Listings');
    await snap(tester, 'store_grow_listings0');
    expect(find.text('Restock & notify 12'), findsOneWidget);
    await _tap(tester, 'Restock & notify 12');
    expect(find.text('5 in stock'), findsNWidgets(2));
    await _tap(tester, 'Answer publicly');
    expect(find.text('Answered'), findsOneWidget);
    await snap(tester, 'store_grow_listings');

    await _tap(tester, 'Boost');
    await snap(tester, 'store_grow_boost0');
    expect(find.text('₦1,500 · ₦500/day'), findsOneWidget);
    await _tap(tester, 'Boost for ₦1,500 from wallet');
    expect(find.text('iPhone 15 Pro Max is boosted'), findsOneWidget);
    await snap(tester, 'store_grow_boost');
    await _tap(tester, 'Trust 64');
    expect(find.text('Boost unlocks at trust 70'), findsOneWidget);
    await tester.pump(const Duration(seconds: 5));
    expect(tester.takeException(), isNull);
  });
}
