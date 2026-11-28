import 'package:cleer/ui/business/tools/tool_screens_a.dart';
import 'package:cleer/ui/business/tools/tool_screens_b.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'details_test.dart' show guestOverrides;
import 'harness.dart';

void main() {
  for (final (name, screen) in <(String, Widget)>[
    ('i_warn', const BuyerWarningsToolScreen()),
    ('i_stock', const StockToolScreen()),
    ('i_job', const JobToolScreen()),
    ('i_deliver', const DeliverToolScreen()),
    ('i_crypto', const CryptoToolScreen()),
    ('i_plans', const PlansToolScreen()),
    ('i_track', const TrackToolScreen()),
  ]) {
    testWidgets('initial state of $name', (tester) async {
      await pumpScreen(tester, screen, size: const Size(390, 1000), overrides: guestOverrides);
      await snap(tester, name);
      expect(tester.takeException(), isNull);
    });
  }
}
