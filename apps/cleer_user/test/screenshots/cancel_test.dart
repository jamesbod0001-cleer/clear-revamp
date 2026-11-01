import 'package:cleer/domain/providers/guest/sample_data.dart';
import 'package:cleer/ui/cancel/cancel_widgets.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'details_test.dart' show guestOverrides;
import 'harness.dart';

void main() {
  for (final id in ['a2', 'a3', 'a1']) {
    testWidgets('cancel $id', (tester) async {
      final a = SampleData.ongoingAgreements.firstWhere((x) => x.id == id);
      await pumpScreen(tester, Scaffold(body: ListView(padding: const EdgeInsets.all(16), children: [AgreementCancelSection(agreement: a)])),
          overrides: guestOverrides);
      await snap(tester, 'cx_$id');
    });
  }
}
