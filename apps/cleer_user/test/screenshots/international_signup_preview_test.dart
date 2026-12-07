import 'package:cleer/ui/auth/login/view_model/login_view_model.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:cleer/ui/auth/login/widgets/login_screen.dart';
import 'package:cleer/ui/auth/abroad/abroad_signup_screens.dart';
import 'package:cleer/ui/auth/create_account/widgets/create_account_screen.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'harness.dart';
import 'signup_test.dart' show signedOutOverrides;

void main() {
  testWidgets('country picker updates the login identifier and email remains available', (tester) async {
    await pumpScreen(tester, const LoginScreen(), overrides: signedOutOverrides, size: const Size(390, 1000));
    await tester.enterText(find.byType(TextField).first, '4695550123');
    await tester.tap(find.text('NG +234'));
    await settle(tester);
    await tester.enterText(find.byType(TextField).last, 'United States');
    await settle(tester);
    await tester.tap(find.text('United States').last);
    await settle(tester);
    final container = ProviderScope.containerOf(tester.element(find.byType(LoginScreen)));
    expect(container.read(loginViewModelProvider).value!.loginFormData.phoneNumber, '+14695550123');
    expect(find.text('US +1'), findsOneWidget);
    await tester.enterText(find.byType(TextField).first, 'you@example.com');
    await settle(tester);
    expect(container.read(loginViewModelProvider).value!.isEmailMode, isTrue);
    expect(container.read(loginViewModelProvider).value!.loginFormData.email, 'you@example.com');
    expect(find.text('US +1'), findsNothing);
  });
  testWidgets('login desktop international preview', (tester) async {
    await pumpScreen(tester, const LoginScreen(), overrides: signedOutOverrides, size: const Size(1280, 1000));
    await snap(tester, 'login-international-desktop');
  });
  testWidgets('login mobile international preview', (tester) async {
    await pumpScreen(tester, const LoginScreen(), overrides: signedOutOverrides, size: const Size(390, 1000));
    await snap(tester, 'login-international-mobile');
  });
  testWidgets('abroad details desktop preview', (tester) async {
    await pumpScreen(tester, AbroadDetailsScreen(onContinue: () {}, onUseNigerianNumber: () {}), overrides: signedOutOverrides, size: const Size(1280, 1200));
    expect(find.byTooltip('United Kingdom'), findsOneWidget);
    expect(find.text('+44'), findsOneWidget);
    await snap(tester, 'abroad-details-desktop');
  });
  testWidgets('abroad details mobile preview', (tester) async {
    await pumpScreen(tester, AbroadDetailsScreen(onContinue: () {}, onUseNigerianNumber: () {}), overrides: signedOutOverrides, size: const Size(390, 1100));
    await snap(tester, 'abroad-details-mobile');
  });
  testWidgets('international signup entry desktop preview', (tester) async {
    await pumpScreen(tester, const CreateAccountScreen(), overrides: signedOutOverrides, size: const Size(1280, 900));
    await snap(tester, 'international-signup-desktop');
  });
  testWidgets('international signup entry mobile preview', (tester) async {
    await pumpScreen(tester, const CreateAccountScreen(), overrides: signedOutOverrides, size: const Size(390, 900));
    await snap(tester, 'international-signup-mobile');
  });
}
