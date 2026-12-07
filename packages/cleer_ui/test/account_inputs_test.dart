import 'package:cleer_ui/utils/formatters/nigerian_phone_formatter.dart';
import 'package:cleer_ui/widgets/buttons/app_back_button.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

String _typed(String text) => NigerianPhoneFormatter()
    .formatEditUpdate(TextEditingValue.empty, TextEditingValue(text: text))
    .text;

void main() {
  test('a pasted or autofilled number with the country code becomes the local number', () {
    for (final pasted in ['+2348031234567', '2348031234567', '+234 803 123 4567', '002348031234567', '+23408031234567']) {
      expect(_typed(pasted), '803 123 4567', reason: pasted);
    }
  });

  test('numbers typed the usual way are unchanged', () {
    expect(_typed('08031234567'), '803 123 4567');
    expect(_typed('8031234567'), '803 123 4567');
    expect(_typed('0803'), '803');
    expect(_typed('234'), '234');
  });

  testWidgets('the back arrow on a page with nothing behind it goes to the start instead of throwing', (tester) async {
    final router = GoRouter(
      initialLocation: '/login',
      routes: [
        GoRoute(path: '/', builder: (_, _) => const Text('start')),
        GoRoute(path: '/login', builder: (_, _) => const Scaffold(body: AppBackButton())),
      ],
    );
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    await tester.tap(find.byType(AppBackButton));
    await tester.pumpAndSettle();
    expect(tester.takeException(), isNull);
    expect(find.text('start'), findsOneWidget);
  });

  testWidgets('the back arrow still goes back when there is a page behind it', (tester) async {
    final router = GoRouter(
      routes: [
        GoRoute(path: '/', builder: (_, _) => const Text('start')),
        GoRoute(path: '/login', builder: (_, _) => const Scaffold(body: AppBackButton())),
      ],
    );
    await tester.pumpWidget(MaterialApp.router(routerConfig: router));
    router.push('/login');
    await tester.pumpAndSettle();
    await tester.tap(find.byType(AppBackButton));
    await tester.pumpAndSettle();
    expect(find.text('start'), findsOneWidget);
    expect(router.routerDelegate.currentConfiguration.matches.length, 1);
  });
}
