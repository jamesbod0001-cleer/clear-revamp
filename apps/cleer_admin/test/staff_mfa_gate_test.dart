import 'package:cleer_admin/ui/widgets/staff_mfa_gate.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class FakeMfa extends StaffMfaService {
  bool ready = false, reject = false;
  int confirmations = 0;
  @override Future<bool> enabled() async => ready;
  @override Future<String> begin() async => 'TEST-ONLY-SETUP-KEY';
  @override Future<void> confirm(String code) async {
    confirmations++;
    if (reject) throw StateError('Wrong code');
    ready = true;
  }
}
void main() {
  Future<void> pump(WidgetTester tester, FakeMfa service) async {
    await tester.pumpWidget(
      ProviderScope(
        overrides: [staffMfaServiceProvider.overrideWithValue(service)],
        child: const MaterialApp(
          home: StaffMfaGate(child: Scaffold(body: Text('Staff tools'))),
        ),
      ),
    );
    await tester.pumpAndSettle();
  }
  testWidgets('staff tools are withheld until authenticator enrollment succeeds', (tester) async {
    final service = FakeMfa(); await pump(tester, service);
    expect(find.text('Staff tools'), findsNothing);
    await tester.tap(find.text('Set up authenticator')); await tester.pumpAndSettle();
    expect(find.text('TEST-ONLY-SETUP-KEY'), findsOneWidget);
    await tester.enterText(find.byType(TextField), '123456');
    await tester.tap(find.text('Confirm identity')); await tester.pumpAndSettle();
    expect(service.confirmations, 1);
    expect(find.text('Staff tools'), findsOneWidget);
    expect(find.text('TEST-ONLY-SETUP-KEY'), findsNothing);
  });
  testWidgets('rejected enrollment code keeps staff tools locked and permits retry', (tester) async {
    final service = FakeMfa()..reject = true; await pump(tester, service);
    await tester.tap(find.text('Set up authenticator')); await tester.pumpAndSettle();
    await tester.enterText(find.byType(TextField), '123456');
    await tester.tap(find.text('Confirm identity')); await tester.pumpAndSettle();
    expect(find.text('Staff tools'), findsNothing);
    expect(find.text('Authenticator setup failed. Please try again.'), findsOneWidget);
    service.reject = false;
    await tester.tap(find.text('Confirm identity')); await tester.pumpAndSettle();
    expect(find.text('Staff tools'), findsOneWidget);
  });
  testWidgets('already enrolled staff proceed without generating another secret', (tester) async {
    await pump(tester, FakeMfa()..ready = true);
    expect(find.text('Staff tools'), findsOneWidget);
    expect(find.text('Set up authenticator'), findsNothing);
  });
}
