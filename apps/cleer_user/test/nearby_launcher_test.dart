import 'package:cleer/ui/core/localization/generated/app_localizations.dart';
import 'package:cleer/ui/core/navigation/app_navigation_shell.dart';
import 'package:cleer_ui/themes/theme.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

GoRouter _router(String initialLocation) => GoRouter(
  initialLocation: initialLocation,
  routes: [
    StatefulShellRoute.indexedStack(
      builder: (_, _, shell) => AppNavigationShell(
        navigationShell: shell,
        destinations: const [
          NavigationDestination(icon: Icon(Icons.home), label: 'Home'),
          NavigationDestination(icon: Icon(Icons.list), label: 'Agreements'),
          NavigationDestination(icon: Icon(Icons.person), label: 'Profile'),
        ],
      ),
      branches: ['home', 'agreements', 'profile']
          .map(
            (path) => StatefulShellBranch(
              routes: [
                GoRoute(
                  path: '/$path',
                  builder: (_, _) => const SizedBox.expand(),
                ),
              ],
            ),
          )
          .toList(),
    ),
  ],
);

Future<GoRouter> _pump(WidgetTester tester, String initialLocation) async {
  tester.view.physicalSize = const Size(390, 844);
  tester.view.devicePixelRatio = 1;
  addTearDown(tester.view.reset);
  final router = _router(initialLocation);
  addTearDown(router.dispose);
  await tester.pumpWidget(
    ProviderScope(
      child: MaterialApp.router(
        theme: AppTheme.lightTheme,
        localizationsDelegates: AppLocalizations.localizationsDelegates,
        supportedLocales: AppLocalizations.supportedLocales,
        routerConfig: router,
      ),
    ),
  );
  await tester.pumpAndSettle();
  return router;
}

void main() {
  for (final path in ['/home', '/agreements', '/profile']) {
    testWidgets('no floating Nearby launcher on $path', (tester) async {
      await _pump(tester, path);
      expect(find.text('Nearby'), findsNothing);
      // Ava is a slim tab on the right edge now, placed once above the whole app (app.dart), not a button per tab.
      expect(find.byWidgetPredicate((widget) => widget is FloatingActionButton && widget.heroTag == 'ava'), findsNothing);
      expect(tester.takeException(), isNull);
    });
  }
}
