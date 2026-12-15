import 'package:cleer/domain/providers/page_notes_store.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/ui/common/cleer_kit.dart';
import 'package:cleer/ui/storefront/widgets/my_storefront_screen.dart';
import 'package:cleer/ui/storefront/widgets/public_storefront_screen.dart';
import 'package:cleer/ui/storefront/widgets/storefront_shared.dart';
import 'package:cleer_core/models/v5/v5_models.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'details_test.dart' show guestOverrides;
import 'harness.dart';

final _soon = DateTime.now().add(const Duration(hours: 20)).toUtc().toIso8601String();
final _store = Storefront(
  id: 's1', ownerId: 'u1', handle: 'tunde', name: 'Tunde’s Gadgets', status: 'LIVE', city: 'Ikeja, Lagos', views: 1284,
  bio: 'New and UK-used phones and laptops, tested before dispatch.', deliveryInfo: 'GIG courier · pickup in Ikeja', returnsInfo: '7-day swap if not as described', hours: 'Mon–Sat · 9am–7pm',
  whatsapp: '+2348035551234',
  listings: [
    const StoreListing(id: 'l1', title: 'iPhone 15 Pro Max · 256GB', price: 1150000, category: 'physical_goods', stock: 4, soldCount: 9, collection: 'Phones', tag: 'Best seller', deliveryMethods: ['COURIER', 'MEETUP']),
    StoreListing(id: 'l2', title: 'Samsung Galaxy S24 Ultra', price: 980000, priceDropAmount: 882000, priceDropEndsAt: _soon, category: 'physical_goods', stock: 6, soldCount: 4, collection: 'Phones'),
    const StoreListing(id: 'l3', title: 'MacBook Air M2 · 13"', price: 1350000, category: 'physical_goods', stock: 2, soldCount: 3, collection: 'Laptops', tag: 'UK used'),
    const StoreListing(id: 'l4', title: '20W fast charger + cable', price: 18500, category: 'physical_goods', stock: 0, soldCount: 11, collection: 'Accessories'),
  ],
);
final _profile = SellerProfile(
  verified: true, trust: 92, completed: 34, lostDisputes: 0, reviewCount: 28, average: 4.9, distribution: const [25, 2, 1, 0, 0], memberSince: DateTime(2024, 3, 1),
  reviews: [SellerReview(stars: 5, name: 'Chidi O.', comment: 'Exactly as described, delivered next day.', tags: const ['Fast delivery'], date: DateTime(2026, 10, 20))],
);

void main() {
  testWidgets('owner storefront: tabs and grow sections render', (tester) async {
    await pumpScreen(tester, const MyStorefrontScreen(), size: const Size(390, 1700), overrides: [
      ...guestOverrides,
      myStorefrontProvider.overrideWith((ref) async => _store),
      sellerProfileProvider('tunde').overrideWith((ref) async => _profile),
      localFlagsProvider.overrideWithValue(LocalFlags(read: (_) async => null, write: (_, _) async {})),
    ]);
    await settle(tester);
    expect(find.byKey(const ValueKey('page-note-shop')), findsOneWidget);
    expect(find.byKey(const Key('setup-checklist')), findsOneWidget);
    expect(find.text('Tunde’s Gadgets'), findsOneWidget);
    expect(find.text('Trust 92'), findsOneWidget);
    expect(find.text('Silver seller'), findsOneWidget);
    expect(find.text('Only 2 left'), findsOneWidget);
    expect(find.textContaining('−10%'), findsOneWidget);
    await snap(tester, 'store_shop');
    await tester.tap(find.text('Reviews').last);
    await settle(tester);
    expect(find.text('Verified purchase via Cleer · 20 Oct 2026'), findsOneWidget);
    expect(find.text('Only buyers who finished a deal with you can leave a rating.'), findsOneWidget);
    await snap(tester, 'store_reviews');
    await tester.tap(find.text('About'));
    await settle(tester);
    expect(find.text('7-day swap if not as described'), findsOneWidget);
    // Storefront board: each tool with what it is for.
    for (final (title, sub) in [
      ('Where buyers find your shop', 'Area, distance and pickup'),
      ('Questions on your listings', 'Answer once, every buyer sees it'),
      ('Tell my customers', 'One message, they pay safely'),
      ('Pay via Cleer button', 'For your website, pictures and videos'),
      ('Seller badge', 'Show your trust score anywhere'),
      ('Wanted near you', 'Buyers asking for what you sell'),
    ]) {
      expect(find.text(title, skipOffstage: false), findsWidgets);
      expect(find.text(sub, skipOffstage: false), findsOneWidget);
    }
    await snap(tester, 'store_about');
    await tester.tap(find.text('Grow'));
    await settle(tester);
    expect(find.text('Your sales funnel'), findsOneWidget);
    await snap(tester, 'store_grow_insights');
    for (final (chip, expected, shot) in [('Share', 'Share card', 'share'), ('Offers', 'Price drop', 'offers'), ('Stock', 'Sold out · buyers can ask to be told when it’s back', 'stock'), ('Warm leads', 'Warm leads · last 14 days', 'leads'), ('Listings', 'Product videos', 'listings'), ('Boost', 'Boost on Cleer search', 'boost')]) {
      await tester.ensureVisible(find.widgetWithText(KitChip, chip).first);
      await tester.pump();
      await tester.tap(find.widgetWithText(KitChip, chip).first);
      await settle(tester);
      expect(find.text(expected), findsWidgets);
      await snap(tester, 'store_grow_$shot');
    }
    expect(tester.takeException(), isNull);
  });

  testWidgets('buyer storefront shows escrow bar, WhatsApp and tabs', (tester) async {
    await pumpScreen(tester, const PublicStorefrontScreen(handle: 'tunde'), size: const Size(390, 1500), overrides: [
      ...guestOverrides,
      publicStorefrontProvider('tunde').overrideWith((ref) async => _store),
      sellerProfileProvider('tunde').overrideWith((ref) async => _profile),
    ]);
    expect(find.textContaining('only gets paid after you confirm delivery'), findsOneWidget);
    expect(find.text('Order on WhatsApp'), findsOneWidget);
    expect(find.text('Buy safely with Cleer'), findsWidgets);
    expect(find.byKey(const ValueKey('with-cleer-logo')), findsWidgets);
    await snap(tester, 'store_buyer');
    expect(tester.takeException(), isNull);
  });
}
