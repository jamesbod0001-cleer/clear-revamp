import 'package:cleer/ui/agreements/extensions/agreement_ui_extensions.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'deal_fixes_test.dart' show deal;
import 'screenshots/harness.dart';

// The status pill (deal page header, deals list) says what is being waited for, not just "Pending".
void main() {
  testWidgets('before payment the pill names what the deal is waiting for', (tester) async {
    late BuildContext context;
    await pumpScreen(tester, Builder(builder: (c) {
      context = c;
      return const SizedBox();
    }));
    String pill(Agreement a, {String? me}) => a.getStatusText(context, me: me);

    expect(pill(deal(status: AgreementStatus.awaitingFunding)), 'Waiting for payment');
    // The buyer made it: the seller has to accept. The seller made it: the buyer does.
    final buyerMade = deal(status: AgreementStatus.awaitingRecipient, iAmBuyer: true, iMadeIt: true);
    final sellerMade = deal(status: AgreementStatus.awaitingRecipient, iAmBuyer: false, iMadeIt: true);
    expect(pill(buyerMade, me: 'guest'), 'Waiting for seller');
    expect(pill(sellerMade, me: 'guest'), 'Waiting for buyer');
    expect(pill(buyerMade), 'Waiting for seller');
    // The person who has to accept is told it is them.
    expect(pill(deal(status: AgreementStatus.awaitingRecipient, iAmBuyer: false, iMadeIt: false), me: 'guest'), 'Waiting for you');
    expect(pill(deal(status: AgreementStatus.funded)), 'Held by Cleer');
    expect(pill(deal(status: AgreementStatus.inProgress)), 'Held by Cleer');
  });
}
