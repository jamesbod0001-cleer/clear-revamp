import 'package:cleer/domain/providers/guest/sample_data.dart';
import 'package:cleer/ui/agreements/agreement_details/widgets/agreement_details_screen.dart';
import 'package:flutter_test/flutter_test.dart';

import 'details_test.dart' show guestOverrides;
import 'harness.dart';

void main() {
  for (final id in ['a2', 'a4', 'a6', 'a7']) {
    testWidgets('details $id', (tester) async {
      final a = [...SampleData.ongoingAgreements, ...SampleData.completedAgreements].firstWhere((x) => x.id == id);
      await pumpScreen(tester, AgreementDetailsScreen(agreementId: id, initialAgreement: a), overrides: guestOverrides);
      await tester.pump(const Duration(seconds: 1));
      await snap(tester, 'det_$id');
    });
  }
}
