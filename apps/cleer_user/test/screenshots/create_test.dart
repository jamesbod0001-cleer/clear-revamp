import 'package:cleer/domain/providers/guest/sample_data.dart';
import 'package:cleer/ui/agreements/create_agreement/models/agreement_type.dart';
import 'package:cleer/ui/agreements/create_agreement/widgets/create_agreement_screen.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'details_test.dart' show guestOverrides;
import 'harness.dart';

void main() {
  testWidgets('create send', (tester) async {
    await pumpScreen(tester, const CreateAgreementScreen(type: AgreementType.send), overrides: guestOverrides);
    await snap(tester, 'cr1');
    for (final k in ['2', '5', '0', '0', '0', '0']) {
      final f = find.text(k);
      if (f.evaluate().isNotEmpty) await tester.tap(f.first);
    }
    await settle(tester);
    await snap(tester, 'cr1b');
    final cont = find.text('Continue');
    if (cont.evaluate().isNotEmpty) {
      await tester.tap(cont.first);
      await settle(tester);
      await snap(tester, 'cr2');
    }
    debugPrint(SampleData.guestUser.id);
  });
}
