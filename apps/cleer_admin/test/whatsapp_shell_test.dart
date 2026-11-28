import 'package:cleer_admin/data/admin_api.dart';
import 'package:cleer_admin/l10n/generated/app_localizations.dart';
import 'package:cleer_admin/ui/shell.dart';
import 'package:cleer_admin/ui/widgets/staff_mfa_gate.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

void main() {
  Future<void> pump(WidgetTester tester, double width) async {
    tester.view.physicalSize = Size(width, 844); tester.view.devicePixelRatio = 1;
    addTearDown(tester.view.reset);
    await tester.pumpWidget(ProviderScope(overrides: [
      sessionProvider.overrideWith((ref) async => const StaffSession(id: 'staff', name: 'Agent', email: 'agent@example.com', role: 'SUPPORT_AGENT', permissions: {'support.reply'})),
      staffMfaEnabledProvider.overrideWith((ref) async => true),
      staffDeviceRegistrationProvider('staff').overrideWith((ref) async {}),
    ], child: MaterialApp(localizationsDelegates: AppLocalizations.localizationsDelegates,
      supportedLocales: AppLocalizations.supportedLocales,
      home: const AdminShell(location: '/support', child: Center(child: Text('Inbox content'))))));
    await tester.pumpAndSettle();
  }
  testWidgets('phone shell uses a drawer and preserves staff navigation permissions', (tester) async {
    await pump(tester, 390);
    expect(find.byType(NavigationRail), findsNothing);
    expect(find.text('Inbox content'), findsOneWidget);
    await tester.tap(find.byIcon(Icons.menu)); await tester.pumpAndSettle();
    expect(find.byType(Drawer), findsOneWidget);
    expect(find.text('Support'), findsOneWidget);
    expect(find.text('Risk & links'), findsNothing);
    expect(tester.takeException(), isNull);
  });
  testWidgets('desktop shell retains its navigation rail', (tester) async {
    await pump(tester, 1280);
    expect(find.byType(NavigationRail), findsOneWidget);
    expect(find.byIcon(Icons.menu), findsNothing);
    expect(tester.takeException(), isNull);
  });
}
