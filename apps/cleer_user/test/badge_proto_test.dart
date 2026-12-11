import 'package:cleer/ui/badge/widgets/badge_proto_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'screenshots/details_test.dart' show guestOverrides;
import 'screenshots/harness.dart';

void main() {
  for (final width in [320.0, 390.0]) {
    testWidgets('seller badge: all four formats at $width', (tester) async {
      await pumpScreen(tester, const BadgeProtoScreen(), size: Size(width, 1500), overrides: guestOverrides);
      expect(find.text('BUY WITH CONFIDENCE'), findsOneWidget);
      expect(find.text('Share to Instagram story'), findsOneWidget);
      expect(find.text('Trust 92 · 34 completed · 0 disputes'), findsOneWidget);
      if (width == 390) await snap(tester, 'badge_story');
      await tester.tap(find.text('Show trust score'));
      await tester.pump(const Duration(milliseconds: 200));
      expect(find.text('Trust 92 · 34 completed · 0 disputes'), findsNothing);
      await tester.tap(find.text('Post'));
      await tester.pump();
      expect(find.text('Your money is safe until your order arrives.'), findsOneWidget);
      expect(find.text('Share post'), findsOneWidget);
      await tester.tap(find.text('Sticker'));
      await tester.pump();
      expect(find.text('MONEY HELD SAFELY'), findsOneWidget);
      await tester.tap(find.text('Bio'));
      await tester.pump();
      expect(find.text('Copy bio text'), findsOneWidget);
      expect(find.text('Colour'), findsNothing);
      if (width == 390) await snap(tester, 'badge_bio');
      expect(tester.takeException(), isNull);
    });
  }
}
