import 'package:cleer/domain/providers/referral/referral_provider.dart';
import 'package:cleer/ui/referrals/widgets/referrals_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'screenshots/harness.dart';

void main() {
  for (final width in [320.0, 390.0, 1200.0]) {
    testWidgets('referrals stays readable at width $width', (tester) async {
      await pumpScreen(
        tester,
        const ReferralsScreen(),
        size: Size(width, 1100),
        overrides: [
          referralSummaryProvider.overrideWith(
            (ref) async => const ReferralSummary(
              code: 'CLEER12345678901234567890',
              earned: 0,
              pending: 0,
              referrals: [],
            ),
          ),
        ],
      );
      expect(
        find.text('Give ₦500, get ₦1,000'),
        findsOneWidget,
      );
      expect(find.textContaining('No referrals yet'), findsOneWidget);
      expect(tester.takeException(), isNull);
      if (width == 390) await snap(tester, 'referrals-clean-mobile');
    });
  }
}
