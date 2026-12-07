import 'package:cleer/ui/support/widgets/ava_button.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Ava stays off pages where it sat on the page\'s own buttons', () {
    for (final path in ['/profile/storefront', '/agreements/details/x/delivery', '/profile/account_security', '/profile/manage_notifications', '/profile/payout_destination']) {
      expect(showFloatingAppActions(Uri.parse(path)), isFalse, reason: path);
    }
    expect(showFloatingAppActions(Uri.parse('/home')), isTrue);
    expect(showFloatingAppActions(Uri.parse('/profile')), isTrue);
  });

  testWidgets('an open sheet or dialog is counted, so Ava hides over it', (tester) async {
    openPopups.value = 0;
    final key = GlobalKey<NavigatorState>();
    await tester.pumpWidget(MaterialApp(navigatorKey: key, navigatorObservers: [PopupCountObserver()], home: const Scaffold(body: Text('page'))));
    showModalBottomSheet<void>(context: key.currentContext!, builder: (_) => const Text('sheet'));
    await tester.pumpAndSettle();
    expect(openPopups.value, 1);
    showDialog<void>(context: key.currentContext!, builder: (_) => const Text('dialog'));
    await tester.pumpAndSettle();
    expect(openPopups.value, 2);
    key.currentState!.pop();
    await tester.pumpAndSettle();
    key.currentState!.pop();
    await tester.pumpAndSettle();
    expect(openPopups.value, 0);
    key.currentState!.push(MaterialPageRoute<void>(builder: (_) => const Text('a page is not a popup')));
    await tester.pumpAndSettle();
    expect(openPopups.value, 0);
  });

  testWidgets('the pay page pushed over a deal hides Ava while it is open, and gives it back after', (tester) async {
    openPopups.value = 0;
    final key = GlobalKey<NavigatorState>();
    await tester.pumpWidget(MaterialApp(navigatorKey: key, navigatorObservers: [PopupCountObserver()], home: const Scaffold(body: Text('deal'))));
    final done = pushOverAppActions<void>(key.currentState!, MaterialPageRoute<void>(fullscreenDialog: true, builder: (_) => const Scaffold(body: Text('pay'))));
    await tester.pumpAndSettle();
    expect(find.text('pay'), findsOneWidget);
    expect(openPopups.value, 1);
    // A sheet opened on the pay page counts on top, and closing it leaves the page's own count.
    showModalBottomSheet<void>(context: key.currentContext!, builder: (_) => const Text('sheet'));
    await tester.pumpAndSettle();
    expect(openPopups.value, 2);
    key.currentState!.pop();
    await tester.pumpAndSettle();
    expect(openPopups.value, 1);
    key.currentState!.pop();
    await tester.pumpAndSettle();
    await done;
    expect(openPopups.value, 0);
  });
}
