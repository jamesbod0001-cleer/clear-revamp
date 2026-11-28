import 'package:cleer/ui/home/home/view_model/notification_permission_view_model.dart';
import 'package:cleer/ui/home/home/widgets/home_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

import 'details_test.dart' show guestOverrides;
import 'harness.dart';

class _NoNudge extends NotificationPermissionViewModel {
  @override
  Future<bool> checkAndShowNudge() async => false;
}

void main() {
  testWidgets('home in guest mode', (tester) async {
    await pumpScreen(tester, const HomeScreen(),
        size: const Size(390, 1900),
        overrides: [...guestOverrides, notificationPermissionViewModelProvider.overrideWith(_NoNudge.new)]);
    await tester.pump(const Duration(milliseconds: 500));
    await snap(tester, 'home');
    expect(find.text('Buying at home from abroad?'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
}
