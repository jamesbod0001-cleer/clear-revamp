import 'package:cleer/routing/routes.dart';
import 'package:cleer/ui/action_alerts/extensions/action_alerts_ui_extensions.dart';
import 'package:cleer/ui/action_alerts/models/action_alert.dart';
import 'package:cleer/ui/agreements/agreements/state/agreements_state.dart';
import 'package:cleer/ui/agreements/agreements/view_model/agreements_view_model.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'screenshots/harness.dart';

void main() {
  testWidgets('active disputes alert opens the disputed agreements filter', (tester) async {
    late ProviderContainer container;
    await pumpScreen(tester, Scaffold(body: Builder(builder: (context) {
      container = ProviderScope.containerOf(context, listen: false);
      final properties = ActiveDisputesAlert(count: 2, severity: AlertSeverity.critical, priority: 1).getUIProperties(context);
      return TextButton(onPressed: properties.onTap, child: const Text('Open alert'));
    })), extraRoutes: [GoRoute(path: AgreementsRoute().location, builder: (_, _) => const Scaffold(body: Text('Disputed agreements')))]);
    container.read(agreementsViewModelProvider.notifier).setTabIndex(1);
    await tester.tap(find.text('Open alert'));
    await tester.pumpAndSettle();
    expect(find.text('Disputed agreements'), findsOneWidget);
    final state = container.read(agreementsViewModelProvider);
    expect(state.selectedTabIndex, 0);
    expect(state.ongoingFilter, OngoingAgreementFilter.disputed);
  });

  testWidgets('identity alert opens verification', (tester) async {
    await pumpScreen(tester, Scaffold(body: Builder(builder: (context) {
      final properties = VerifyNinAlert(severity: AlertSeverity.warning, priority: 1).getUIProperties(context);
      return TextButton(onPressed: properties.onTap, child: const Text('Open alert'));
    })), extraRoutes: [GoRoute(path: VerifyIdentityRoute().location, builder: (_, _) => const Scaffold(body: Text('Verify identity')))]);
    await tester.tap(find.text('Open alert'));
    await tester.pumpAndSettle();
    expect(find.text('Verify identity'), findsOneWidget);
  });
}
