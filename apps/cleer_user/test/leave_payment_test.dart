// "View deal" on the payment page: when payment was opened on top of the deal, the payment page has to close.
import 'package:cleer/ui/payment_orchestrator/widgets/payment_orchestrator_view.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:go_router/go_router.dart';

void main() {
  Widget payPage() => Builder(builder: (c) => Scaffold(body: Column(children: [
        const Text('PAY PAGE'),
        TextButton(onPressed: () => leavePayment(c, '/deal'), child: const Text('View deal')),
        TextButton(onPressed: () => leavePayment(c, '/home'), child: const Text('Home')),
      ])));

  GoRouter router() => GoRouter(initialLocation: '/deal', routes: [
        GoRoute(path: '/home', builder: (_, _) => const Scaffold(body: Text('HOME PAGE'))),
        GoRoute(path: '/pay', builder: (_, _) => payPage()),
        GoRoute(
          path: '/deal',
          builder: (c, _) => Scaffold(body: Column(children: [
            const Text('DEAL PAGE'),
            TextButton(
              onPressed: () => Navigator.of(c).push(MaterialPageRoute<void>(fullscreenDialog: true, settings: const RouteSettings(name: payOverDealRouteName), builder: (_) => payPage())),
              child: const Text('Pay'),
            ),
          ])),
        ),
      ]);

  testWidgets('opened over the deal, View deal closes the payment page and shows the deal', (tester) async {
    await tester.pumpWidget(MaterialApp.router(routerConfig: router()));
    await tester.tap(find.text('Pay'));
    await tester.pumpAndSettle();
    expect(find.text('PAY PAGE'), findsOneWidget);
    await tester.tap(find.text('View deal'));
    await tester.pumpAndSettle();
    expect(find.text('PAY PAGE'), findsNothing);
    expect(find.text('DEAL PAGE'), findsOneWidget);
  });

  testWidgets('opened over the deal, Home leaves no payment page behind', (tester) async {
    final r = router();
    await tester.pumpWidget(MaterialApp.router(routerConfig: r));
    await tester.tap(find.text('Pay'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Home'));
    await tester.pumpAndSettle();
    expect(find.text('HOME PAGE'), findsOneWidget);
    r.go('/deal');
    await tester.pumpAndSettle();
    expect(find.text('PAY PAGE'), findsNothing);
  });

  testWidgets('as its own page (accept or create flow), View deal just goes to the deal', (tester) async {
    final r = router();
    await tester.pumpWidget(MaterialApp.router(routerConfig: r));
    r.go('/pay');
    await tester.pumpAndSettle();
    await tester.tap(find.text('View deal'));
    await tester.pumpAndSettle();
    expect(find.text('DEAL PAGE'), findsOneWidget);
    expect(find.text('PAY PAGE'), findsNothing);
  });
}
