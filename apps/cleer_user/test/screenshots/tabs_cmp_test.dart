import 'package:cleer/ui/agreements/agreements/widgets/agreements_screen.dart';
import 'package:cleer/ui/profile/profile/widgets/profile_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'details_test.dart' show guestOverrides;
import 'harness.dart';

void main() {
  for (final (name, screen) in <(String, Widget)>[('tab_profile', const ProfileScreen()), ('tab_agreements', const AgreementsScreen())]) {
    testWidgets('snapshot $name', (tester) async {
      await pumpScreen(tester, screen, size: const Size(390, 1500), overrides: guestOverrides);
      await tester.pump(const Duration(seconds: 1));
      await snap(tester, name);
      expect(tester.takeException(), isNull);
    });
  }
}
