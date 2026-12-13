import 'package:cleer/domain/providers/guest/guest_mode_provider.dart';
import 'package:cleer/domain/providers/v6/v6_providers.dart' show privacyPrefsProvider;
import 'package:cleer/ui/policies/policy_screens.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'screenshots/harness.dart';

class _GuestOn extends GuestMode {
  @override
  bool build() => true;
}

void main() {
  testWidgets('Data-Privacy: get a copy of my data, in the board’s words', (tester) async {
    await pumpScreen(
      tester,
      PrivacyScreen(publicName: 'Tunde A.', trustLine: 'Trust 82 · Excellent', onReadPolicy: () {}, onCloseAccount: () {}),
      size: const Size(390, 2400),
      overrides: [guestModeProvider.overrideWith(_GuestOn.new), privacyPrefsProvider.overrideWith((ref) async => <String, dynamic>{})],
    );
    await tester.pump();
    expect(find.text('Get a copy of my data'), findsOneWidget);
    expect(find.text('Download my data'), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
