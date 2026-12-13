import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer/ui/trust/trust_screens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'screenshots/harness.dart';

/// Fees-Deadlines: every deadline the board lists, from the rules, and who pays the fee.
void main() {
  testWidgets('the page lists the abroad check time, the report-after-release window and who pays the fee', (tester) async {
    await pumpScreen(tester, const FeesDeadlinesScreen(), size: const Size(390, 2600));
    expect(find.text(tr.trustWhoPaysFeeNote), findsOneWidget);
    for (final label in [tr.trustDlAccept, tr.trustDlPay, tr.trustDlCheck, tr.trustDlAbroad, tr.trustDlDisputeReply, tr.trustDlReportAfterRelease]) {
      expect(find.text(label), findsOneWidget, reason: label);
    }
    expect(find.text(tr.trustDays(3)), findsAtLeastNWidgets(2), reason: 'shipped abroad and Cleer’s decision: 72 hours each, shown as 3 days');
    expect(find.text(tr.trustHours(2)), findsAtLeastNWidgets(2), reason: 'perishables and the pause after a release');
  });
}
