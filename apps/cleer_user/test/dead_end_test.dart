import 'dart:async';

import 'package:cleer/domain/use_cases/auth/auth_use_case.dart';
import 'package:cleer/ui/auth/auth_state.dart';
import 'package:cleer/ui/core/widgets/dead_end.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

class _Auth extends AuthUseCase {
  _Auth(this.state0);
  final AuthState state0;
  @override
  FutureOr<AuthState> build() => state0;
}

Future<GoRouter> _pump(WidgetTester tester, AuthState auth) async {
  Widget page(String name) => Scaffold(body: Text(name));
  final router = GoRouter(initialLocation: NotFoundScreen.path, routes: [
    GoRoute(path: '/', builder: (_, _) => page('start of Cleer')),
    GoRoute(path: '/home', builder: (_, _) => page('home')),
    GoRoute(path: '/verify_link', builder: (_, _) => page('link checker')),
    GoRoute(path: NotFoundScreen.path, builder: (_, _) => const NotFoundScreen()),
  ]);
  await tester.pumpWidget(ProviderScope(
    overrides: [authUseCaseProvider.overrideWith(() => _Auth(auth))],
    child: MaterialApp.router(routerConfig: router),
  ));
  await tester.pumpAndSettle();
  return router;
}

void main() {
  testWidgets('a visitor on a dead-end page is offered the start of Cleer', (tester) async {
    final router = await _pump(tester, const AuthState.signedOut());
    expect(find.text('Back to Home'), findsNothing);
    await tester.tap(find.text('Go to Cleer'));
    await tester.pumpAndSettle();
    expect(router.routeInformationProvider.value.uri.path, '/');
  });

  testWidgets('someone signed in goes back to their Home, not to the sign-up screens', (tester) async {
    final router = await _pump(tester, const AuthState.signedIn(identity: null));
    expect(find.text('Go to Cleer'), findsNothing);
    await tester.tap(find.text('Back to Home'));
    await tester.pumpAndSettle();
    expect(router.routeInformationProvider.value.uri.path, '/home');
  });

  testWidgets('the not-found page offers the link checker and returning from it keeps the page', (tester) async {
    final router = await _pump(tester, const AuthState.signedOut());
    await tester.tap(find.text('Check a link'));
    await tester.pumpAndSettle();
    expect(find.text('link checker'), findsOneWidget);
    router.pop();
    await tester.pumpAndSettle();
    expect(find.text('We can’t find that page'), findsOneWidget);
  });
}
