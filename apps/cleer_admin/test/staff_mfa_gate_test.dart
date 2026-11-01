import 'package:amplify_flutter/amplify_flutter.dart';
import 'package:qr_flutter/qr_flutter.dart';
import 'package:cleer_admin/ui/widgets/staff_mfa_gate.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class FakeMfa extends StaffMfaService {
  bool ready = false, reject = false;
  int confirmations = 0;
  @override Future<bool> enabled() async => ready;
  @override Future<TotpSetupDetails> begin() async => const TotpSetupDetails(sharedSecret: 'JBSWY3DPEHPK3PXP', username: 'staff@example.com');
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
    expect(find.byType(QrImageView), findsOneWidget);
    expect(find.text('JBSWY3DPEHPK3PXP'), findsNothing);
    await tester.ensureVisible(find.byType(TextField));
    await tester.enterText(find.byType(TextField), '123456');
    await tester.ensureVisible(find.text('Confirm identity'));
    await tester.tap(find.text('Confirm identity')); await tester.pumpAndSettle();
    expect(service.confirmations, 1);
    expect(find.text('Staff tools'), findsOneWidget);
    expect(find.byType(QrImageView), findsNothing);
  });
  testWidgets('rejected enrollment code keeps staff tools locked and permits retry', (tester) async {
    final service = FakeMfa()..reject = true; await pump(tester, service);
    await tester.tap(find.text('Set up authenticator')); await tester.pumpAndSettle();
    await tester.ensureVisible(find.byType(TextField));
    await tester.enterText(find.byType(TextField), '123456');
    await tester.ensureVisible(find.text('Confirm identity'));
    await tester.tap(find.text('Confirm identity')); await tester.pumpAndSettle();
    expect(find.text('Staff tools'), findsNothing);
    expect(find.text('Authenticator setup failed. Please try again.'), findsOneWidget);
    service.reject = false;
    await tester.ensureVisible(find.text('Confirm identity'));
    await tester.tap(find.text('Confirm identity')); await tester.pumpAndSettle();
    expect(find.text('Staff tools'), findsOneWidget);
  });
  testWidgets('manual setup key is hidden until explicitly requested', (tester) async {
    await pump(tester, FakeMfa());
    await tester.tap(find.text('Set up authenticator')); await tester.pumpAndSettle();
    expect(find.byType(QrImageView), findsOneWidget);
    expect(find.text('JBSWY3DPEHPK3PXP'), findsNothing);
    await tester.ensureVisible(find.byType(ExpansionTile));
    await tester.tap(find.byType(ExpansionTile)); await tester.pumpAndSettle();
    expect(find.text('JBSWY3DPEHPK3PXP'), findsOneWidget);
    expect(tester.takeException(), isNull);
  });
  testWidgets('already enrolled staff proceed without generating another secret', (tester) async {
    await pump(tester, FakeMfa()..ready = true);
    expect(find.text('Staff tools'), findsOneWidget);
    expect(find.text('Set up authenticator'), findsNothing);
  });
}
