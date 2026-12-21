import 'package:cleer/domain/providers/guest/sample_data.dart';
import 'package:cleer/ui/agreements/agreement_details/widgets/release_funds_bottom_sheet.dart';
import 'package:cleer/ui/cancel/cancel_widgets.dart';
import 'package:cleer/ui/profile/profile/widgets/profile_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'screenshots/details_test.dart' show guestOverrides;
import 'screenshots/harness.dart';

/// "Look around" (guest preview) as in the prototype: the guest is a new preview account, and every money action asks
/// them to sign up instead of reaching a real release or payment that would only fail.
void main() {
  testWidgets('guest Profile is a new preview account', (tester) async {
    await pumpScreen(tester, const ProfileScreen(), size: const Size(390, 3000), overrides: guestOverrides);
    await tester.pump(const Duration(seconds: 1));
    // No trust score yet: the ring says New, never the sample 92.
    expect(find.text('New'), findsWidgets);
    expect(find.text('92'), findsNothing);
    // None of the sample deals are counted as the guest's own.
    expect(find.text('₦48k'), findsNothing);
    // A sample payout bank, linked.
    expect(find.text('Bank linked'), findsOneWidget);
    expect(find.text('No payout bank'), findsNothing);
    expect(find.text('GTBank ••••4821'), findsOneWidget);
    await openProfileGroups(tester);
    expect(find.text('Sign up to manage devices'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });

  testWidgets('Profile is laid out like the prototype: My storefront, Selling, then folded groups', (tester) async {
    await pumpScreen(tester, const ProfileScreen(), size: const Size(390, 3000), overrides: guestOverrides);
    await tester.pump(const Duration(seconds: 1));
    expect(find.byKey(const ValueKey('profile-my-storefront')), findsOneWidget);
    expect(find.text('My storefront'), findsOneWidget);
    expect(find.text('Selling'), findsOneWidget);
    expect(find.text('Sell on WhatsApp'), findsOneWidget);
    expect(find.text('Business tools'), findsOneWidget);
    expect(find.text('Autopilot'), findsOneWidget);
    // Selling on Cleer is free (CEO, 20 Dec 2026): folded, then the promises and the free tools.
    expect(find.text('Selling on Cleer is free'), findsOneWidget);
    expect(find.text('Free selling tools'), findsNothing);
    await tester.ensureVisible(find.byKey(const ValueKey('profile-sell-free')));
    await tester.tap(find.byKey(const ValueKey('profile-sell-free')));
    await tester.pump();
    expect(find.text('You’re paid the moment your buyer gives you the code.'), findsOneWidget);
    expect(find.text('No fake alerts. Cleer only says paid when the bank has confirmed the money.'), findsOneWidget);
    expect(find.text('Free selling tools'), findsOneWidget);
    expect(find.text('Ready-made posts for your WhatsApp Status'), findsOneWidget);
    await tester.tap(find.byKey(const ValueKey('profile-sell-free')));
    await tester.pump();
    // The banner that sat above the name card is gone: Business tools is under Selling.
    expect(find.text('Business tools · Autopilot'), findsNothing);
    double top(Finder f) => tester.getTopLeft(f).dy;
    expect(top(find.text('Selling')), greaterThan(top(find.text('GTBank ••••4821'))));
    // Folded, with how many items each holds; the rows show only when opened.
    expect(find.text('Grow with Cleer'), findsOneWidget);
    expect(find.descendant(of: find.byKey(const ValueKey('profile-group-0')), matching: find.text('4 items')), findsOneWidget);
    expect(find.text('Refer & earn'), findsNothing);
    await snap(tester, 'profile_proto_layout');
    await openProfileGroups(tester);
    expect(find.text('Refer & earn'), findsOneWidget);
    expect(find.text('Start a deal on WhatsApp'), findsOneWidget);
    // Not on the profile page (CEO): they live on Home, the storefront and Bring buyers back.
    expect(find.text('Seller badge'), findsNothing);
    expect(find.text('Payment links'), findsNothing);
    expect(tester.takeException(), isNull);
  });

  final deal = SampleData.ongoingAgreements.first;
  for (final (name, open) in <(String, Future<void> Function(BuildContext))>[
    ('Release', (c) => ReleaseFundsBottomSheet.show(c, agreement: deal)),
    ('Pay', (c) => openPayIntoEscrow(c, deal)),
  ]) {
    testWidgets('$name in preview asks the guest to sign up', (tester) async {
      await pumpScreen(
        tester,
        Builder(builder: (c) => Scaffold(body: Center(child: FilledButton(onPressed: () => open(c), child: Text('open $name'))))),
        overrides: guestOverrides,
      );
      await tester.tap(find.text('open $name'));
      await settle(tester);
      expect(find.text('Create a free account to do this'), findsOneWidget);
      expect(find.text('Release money'), findsNothing);
      expect(find.text('Pay for this deal'), findsNothing);
    });
  }
}
