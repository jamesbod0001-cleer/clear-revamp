// Growth hub (prototype wg1–wg5): each test follows what a seller taps, against fake shop and assistant backends.
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/growth/brand_profile_screen.dart';
import 'package:cleer/ui/growth/growth_api.dart';
import 'package:cleer/ui/growth/growth_campaigns_screen.dart';
import 'package:cleer/ui/growth/growth_drafts_screen.dart';
import 'package:cleer/ui/growth/growth_hub_screen.dart';
import 'package:cleer/ui/growth/tagged_links_screen.dart';
import 'package:cleer_api/cleer_api.dart' show storefrontRepositoryProvider;
import 'package:cleer_core/cleer_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:result_dart/result_dart.dart';

import '../../screenshots/harness.dart';

class _Shop extends Fake implements StorefrontRepository {
  _Shop(this.answers);
  final Map<String, Map<String, dynamic>> answers;
  final calls = <String, Map<String, dynamic>>{};
  @override
  Future<ResultDart<Map<String, dynamic>, DataFailure>> action(String action, [Map<String, dynamic> payload = const {}]) async {
    calls[action] = payload;
    final a = answers[action];
    return a == null ? const Failure(DataFailure.unknown(code: 'NOT_FOUND', message: 'Not found')) : Success(a);
  }
}

class _Vendor extends VendorAiApi {
  _Vendor(this.answers);
  final Map<String, Map<String, dynamic>>? answers; // null: the assistant is not switched on
  final calls = <(String, Map<String, dynamic>)>[];
  @override
  Future<Map<String, dynamic>> call(String action, [Map<String, dynamic> payload = const {}]) async {
    calls.add((action, payload));
    final a = answers?[action];
    if (a == null) throw StateError('VENDOR_AI_DISABLED');
    return a;
  }
}

final _hub = <String, dynamic>{
  'results': {'days': 7, 'paidOrders': 3, 'completedOrders': 2, 'salesValue': 68000, 'refunded': 0},
  'tags': [
    {'tag': 'ig-bio', 'views': 9, 'orders': 2, 'started': 3},
    {'tag': 'tiktok', 'views': 4, 'orders': 1, 'started': 1},
  ],
  'brand': null,
  'store': {'id': 's1', 'handle': 'amakas-kicks', 'name': 'Amaka’s Kicks', 'bio': 'Sneakers in Lekki', 'status': 'LIVE'},
  'listings': [
    {'id': 'l1', 'title': 'Classic white sneakers'},
  ],
};

Map<String, dynamic> _status() => {
      'binding': {'status': 'ACTIVE'},
      'campaigns': [
        {'id': 'c1', 'kind': 'OFFER', 'status': 'DRAFT', 'preview': 'Classic white sneakers are back.', 'dueAt': '2026-12-22T09:00:00Z'},
        {'id': 'c2', 'kind': 'OFFER', 'status': 'APPROVED', 'sellerApprovedAt': '2026-12-20T09:00:00Z', 'recipientCount': 6, 'preview': 'Canvas low-tops', 'dueAt': '2026-12-21T09:00:00Z'},
      ],
    };

void main() {
  testWidgets('hub shows the last 7 days, what is waiting, and ads and referrals as later', (tester) async {
    final vendor = _Vendor({'status': _status(), 'report': {'leadActivity': {'optedInOffers': 6}}});
    await pumpScreen(tester, const GrowthHubScreen(), overrides: [
      storefrontRepositoryProvider.overrideWithValue(_Shop({'growthHub': _hub})),
      vendorAiApiProvider.overrideWithValue(vendor),
    ]);
    expect(find.text(tr.wgxResults), findsOneWidget);
    expect(find.text('13'), findsOneWidget, reason: 'opens from tagged links, summed over tags');
    expect(find.text(tr.wgxDraftsWaiting(1)), findsOneWidget);
    expect(find.text(tr.wgxOptedInCount(6)), findsOneWidget);
    expect(find.text(tr.wgxBrandStart), findsOneWidget);
    await tester.scrollUntilVisible(find.text(tr.wgxAdsTitle), 200);
    await tester.tap(find.text(tr.wgxAdsTitle));
    await tester.pump();
    expect(find.text(tr.wgxNotInPilot), findsOneWidget);
  });

  testWidgets('without the WhatsApp assistant, drafts and offers say so and do not open', (tester) async {
    await pumpScreen(tester, const GrowthHubScreen(), overrides: [
      storefrontRepositoryProvider.overrideWithValue(_Shop({'growthHub': _hub})),
      vendorAiApiProvider.overrideWithValue(_Vendor(null)),
    ]);
    expect(find.text(tr.wgxAssistantOff), findsNWidgets(2));
    await tester.tap(find.byKey(const Key('wgx-drafts')));
    await settle(tester);
    expect(find.byType(GrowthDraftsScreen), findsNothing);
  });

  testWidgets('a draft is approved or rejected by the seller; one already approved waits for Cleer', (tester) async {
    final vendor = _Vendor({'status': _status(), 'sellerApprove': {'status': 'DRAFT'}, 'cancel': {'status': 'CANCELLED'}});
    await pumpScreen(tester, const GrowthDraftsScreen(), overrides: [vendorAiApiProvider.overrideWithValue(vendor)]);
    expect(find.text('Classic white sneakers are back.'), findsOneWidget);
    expect(find.text(tr.wgxDraftWaiting), findsOneWidget);
    await tester.tap(find.byKey(const Key('wgx-approve-c1')));
    await settle(tester);
    expect(vendor.calls.where((c) => c.$1 == 'sellerApprove').single.$2, {'id': 'c1'});
    await tester.tap(find.byKey(const Key('wgx-reject-c1')));
    await settle(tester);
    expect(vendor.calls.where((c) => c.$1 == 'cancel').single.$2, {'id': 'c1'});
  });

  testWidgets('brand profile saves tone and languages for the seller', (tester) async {
    final shop = _Shop({'growthBrandSave': {'tone': 'Friendly', 'languages': ['English', 'Pidgin', 'Hausa']}});
    await pumpScreen(tester, BrandProfileScreen(hub: _hub), overrides: [storefrontRepositoryProvider.overrideWithValue(shop)]);
    expect(find.text('Amaka’s Kicks'), findsOneWidget);
    await tester.enterText(find.byKey(const Key('wgx-tone')), 'Friendly');
    await tester.tap(find.byKey(const ValueKey('wgx-lang-Hausa')));
    await tester.pump();
    await tester.ensureVisible(find.byKey(const Key('wgx-brand-save')));
    await tester.pump();
    await tester.tap(find.byKey(const Key('wgx-brand-save')));
    await settle(tester);
    expect(shop.calls['growthBrandSave'], {'tone': 'Friendly', 'languages': ['English', 'Pidgin', 'Hausa']});
  });

  testWidgets('a new offer is a draft for tomorrow 10:00 Lagos time; offers show status and recipients', (tester) async {
    final vendor = _Vendor({'status': _status(), 'report': {'leadActivity': {'optedInOffers': 6}}, 'draft': {'id': 'c3', 'status': 'DRAFT'}});
    await pumpScreen(tester, GrowthCampaignsScreen(listings: const [{'id': 'l1', 'title': 'Classic white sneakers'}], now: () => DateTime.utc(2026, 12, 21, 12)),
        overrides: [vendorAiApiProvider.overrideWithValue(vendor)]);
    expect(find.text(tr.wgxStatusDraft), findsOneWidget);
    expect(find.text(tr.wgxStatusScheduled), findsOneWidget);
    expect(find.text(tr.wgxRecipients(6)), findsOneWidget);
    await tester.tap(find.byKey(const Key('wgx-offer-draft')));
    await settle(tester);
    expect(vendor.calls.where((c) => c.$1 == 'draft').single.$2, {'kind': 'OFFER', 'listingId': 'l1', 'dueAt': '2026-12-22T09:00:00.000Z'});
  });

  testWidgets('tagged links show opens and paid orders per tag and copy the tagged link', (tester) async {
    String? copied;
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.platform, (call) async {
      if (call.method == 'Clipboard.setData') copied = (call.arguments as Map)['text'] as String;
      return null;
    });
    await pumpScreen(tester, TaggedLinksScreen(handle: 'amakas-kicks', tags: [for (final t in _hub['tags'] as List) Map<String, dynamic>.from(t as Map)]));
    expect(find.textContaining(tr.wgxTagStats(9, 2)), findsOneWidget);
    expect(find.textContaining(tr.wgxTagStats(0, 0)), findsNWidgets(2));
    expect(find.text('tiktok'), findsOneWidget, reason: 'a tag the seller made up is listed under other tags');
    await tester.tap(find.byKey(const ValueKey('wgx-tag-ig-bio')));
    await tester.pump();
    expect(copied, taggedLink('amakas-kicks', 'ig-bio'));
    expect(copied, endsWith('/s/amakas-kicks?src=ig-bio'));
    await tester.enterText(find.byKey(const Key('wgx-custom-tag')), 'bad tag!');
    await tester.pump();
    expect(find.text(tr.wgxTagInvalid), findsOneWidget);
  });

  test('share tags follow the server rule and offers go out inside sending hours', () {
    for (final ok in ['ig-bio', 'flyer2', 'a']) {
      expect(shareTagPattern.hasMatch(ok), isTrue, reason: ok);
    }
    for (final bad in ['-x', 'x-', 'A', 'a b', 'x' * 25]) {
      expect(shareTagPattern.hasMatch(bad), isFalse, reason: bad);
    }
    // 23:30 UTC is already the next day in Lagos: the offer goes the day after that, at 10:00 WAT.
    expect(nextOfferTime(DateTime.utc(2026, 12, 21, 23, 30)), DateTime.utc(2026, 12, 23, 9));
  });
}
