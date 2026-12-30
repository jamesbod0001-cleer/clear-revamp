import 'package:cleer/config/app_version_gate.dart';
import 'package:flutter/material.dart';
import 'package:flutter/services.dart';
import 'package:flutter_test/flutter_test.dart';

/// On the web the loading screen shown while the app starts must not touch the browser address. A screen with its
/// own Navigator reports "/" to the browser, so a deal link (/a/<code>), a guest order link or any other link the app
/// was opened with was replaced by "/" before the real app read it, and every visitor landed on onboarding.
void main() {
  testWidgets('the start-up loading screen reports no address to the browser', (tester) async {
    final reported = <MethodCall>[];
    tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.navigation, (call) async {
      reported.add(call);
      return null;
    });
    addTearDown(() => tester.binding.defaultBinaryMessenger.setMockMethodCallHandler(SystemChannels.navigation, null));

    await tester.pumpWidget(const StartupLoadingApp());
    await tester.pump();

    expect(find.byType(CircularProgressIndicator), findsOneWidget);
    expect(find.byType(Navigator), findsNothing);
    expect(reported.map((c) => c.method), isNot(contains('routeInformationUpdated')));
  });
}
