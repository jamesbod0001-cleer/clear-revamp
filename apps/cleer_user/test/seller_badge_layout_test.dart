import 'package:cleer/ui/badge/widgets/seller_badge_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'screenshots/details_test.dart' show guestOverrides;
import 'screenshots/harness.dart';

void main() {
  testWidgets('seller badge: every format and colour fits a small phone', (tester) async {
    await pumpScreen(
      tester,
      SellerBadgeScreen(storeName: 'Tunde’s Gadgets', initials: 'TG', storeUrl: 'https://testing.cleerpayments.com/s/tunde', trust: 92, completed: 34, lostDisputes: 0, storeViews: 1284),
      size: const Size(320, 1000),
      overrides: guestOverrides,
    );
    expect(find.text('Trust 92 · 34 completed · 0 disputes'), findsWidgets);
    expect(find.text('Share to Instagram story'), findsOneWidget);
    await snap(tester, 'badge_story');
    await tester.tap(find.text('Post'));
    await settle(tester);
    // Trust-Share board: posted to WhatsApp status as a picture with the link.
    expect(find.text('Post to my WhatsApp status'), findsOneWidget);
    expect(find.text('Goes out as a picture with the link'), findsOneWidget);
    expect(find.text('Your score on the badge updates by itself. If it drops, the badge changes colour too.', skipOffstage: false), findsOneWidget);
    await tester.tap(find.bySemanticsLabel('Light'));
    await settle(tester);
    await snap(tester, 'badge_post_light');
    await tester.tap(find.text('Sticker'));
    await settle(tester);
    expect(find.text('PROTECTED BY CLEER'), findsOneWidget);
    await tester.tap(find.text('Bio'));
    await settle(tester);
    expect(find.text('With trust'), findsOneWidget);
    expect(find.text('Copy bio text'), findsOneWidget);
    await snap(tester, 'badge_bio');
    expect(tester.takeException(), isNull);
  });
}
