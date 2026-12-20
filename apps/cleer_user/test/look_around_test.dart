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
    expect(find.text('Sign up to manage devices'), findsOneWidget);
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
