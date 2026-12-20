import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/ui/badge/widgets/trust_share_screen.dart';
import 'package:cleer/ui/business/tools/real_tools.dart';
import 'package:cleer/ui/fees/fee_plan_screen.dart';
import 'package:cleer/ui/storefront/widgets/store_location_screen.dart';
import 'package:cleer_api/cleer_api.dart' show StorefrontRepository, storefrontRepositoryProvider;
import 'package:cleer_core/cleer_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:result_dart/result_dart.dart';
import 'screenshots/harness.dart';

class _GuestOn extends GuestMode {
  @override
  bool build() => true;
}

final _guest = [guestModeProvider.overrideWith(_GuestOn.new)];
const _tall = Size(390, 2200);

class _Shop extends Fake implements StorefrontRepository {
  _Shop(this.reply);
  ResultDart<Map<String, dynamic>, DataFailure> Function(String action) reply;
  @override
  Future<ResultDart<Map<String, dynamic>, DataFailure>> action(String action, [Map<String, dynamic> payload = const {}]) async => reply(action);
}

void main() {
  testWidgets('Fee-1-Plan shows the fee charged today, from the rules', (tester) async {
    await pumpScreen(tester, const FeePlanScreen(), size: _tall, overrides: _guest);
    expect(find.text('Your first deal'), findsOneWidget);
    expect(find.text('Free'), findsOneWidget);
    expect(find.text('Everything else'), findsOneWidget);
    expect(find.text('2.5% + ₦150'), findsOneWidget);
    expect(find.text('Never more than ₦5,000 on one deal'), findsOneWidget);
    expect(find.text('Bank charge'), findsOneWidget);
    expect(find.text('What the fee pays for'), findsOneWidget);
  });

  testWidgets('Fee-1-Plan draws the proposed plan from the same data', (tester) async {
    await pumpScreen(tester, const FeePlanScreen(plan: CleerRules.simpleFeePlanProposal), size: _tall, overrides: _guest);
    expect(find.text('Your first 5 deals'), findsOneWidget);
    expect(find.text('Small deals, under ₦5,000'), findsOneWidget);
    expect(find.text('Never more than ₦5,000 on one deal'), findsOneWidget);
    expect(find.text('1.5%'), findsOneWidget);
    expect(find.text('Free'), findsNWidgets(3));
  });

  testWidgets('Biz-Customers lists who came back and who went quiet, and leads to Bring buyers back', (tester) async {
    await pumpScreen(tester, const RealCustomersScreen(), size: _tall, overrides: [
      storefrontRepositoryProvider.overrideWithValue(_Shop((action) => switch (action) {
            'warmLeads' => const Success({'leads': []}),
            'storefrontSalesFunnel' => const Success({'checkouts': 4, 'funded': 3, 'awaitingPayment': 1}),
            _ => const Success({
                'buyers': 31, 'repeatBuyers': 8, 'quietBuyers': 6,
                'repeat': [{'name': 'Amaka O.', 'orders': 3, 'lastAt': '2026-12-02T10:00:00Z', 'spent': 118000}],
                'quiet': [{'name': 'Kemi B.', 'orders': 1, 'lastAt': '2026-08-28T10:00:00Z', 'spent': 45000}],
              }),
          })),
    ]);
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('customers-repeat')), findsOneWidget);
    expect(find.text('Amaka O.'), findsOneWidget);
    expect(find.text('3 orders · last on 2 Dec'), findsOneWidget);
    expect(find.text('₦118,000'), findsOneWidget);
    expect(find.text('Kemi B.'), findsOneWidget);
    expect(find.text('Last order 28 Aug'), findsOneWidget);
    expect(find.byKey(const Key('customers-bring')), findsOneWidget);
  });

  testWidgets('Store-Location sets the area, how far items show, Find and pickup', (tester) async {
    await pumpScreen(tester, const StoreLocationScreen(), size: _tall, overrides: _guest);
    expect(find.text('Computer Village, Ikeja'), findsOneWidget);
    expect(find.text('Buyers more than 5 km from your shop won’t see your items in Find.'), findsOneWidget);
    await tester.tap(find.text('All of my city'));
    await settle(tester);
    expect(find.text('Buyers anywhere in your city or state can find your items.'), findsOneWidget);
    expect(find.text('Offer pickup at my shop'), findsOneWidget);
    expect(find.text('Show my shop in Find'), findsOneWidget);
  });

  testWidgets('Trust-Share gathers every way to share the badge and copies the bio text', (tester) async {
    await pumpScreen(tester, const TrustShareScreen(storeName: 'Bimbo’s Bakes', storeUrl: 'https://example.com/s/bimbo', trust: 88), size: _tall, overrides: _guest);
    // Board Trust-Share: two sticker previews, then the four ways in one list, then the live note.
    expect(find.text('Share my badge'), findsWidgets);
    expect(find.text('Trust 88 · Excellent'), findsOneWidget);
    expect(find.text('Pay me safely with Cleer'), findsOneWidget);
    expect(find.text('Story sticker'), findsOneWidget);
    expect(find.text('Scan to check me and pay'), findsOneWidget);
    expect(find.text('Shop sticker'), findsOneWidget);
    expect(find.text('Goes out as a picture with the link'), findsOneWidget);
    expect(find.text('Copy embed code'), findsOneWidget);
    expect(find.text('With my QR code'), findsOneWidget);
    expect(find.text('Your score on the badge updates by itself. If it drops, the badge changes colour too.'), findsOneWidget);
    await tester.tap(find.byKey(const Key('share-bio')));
    await settle(tester);
    expect(find.text('Bio text copied'), findsOneWidget);
    expect(find.text('Add the link to my Instagram bio'), findsNothing);
    await tester.tap(find.byKey(const Key('share-website')));
    await settle(tester);
    expect(find.text('Embed code copied'), findsOneWidget);
  });
}
