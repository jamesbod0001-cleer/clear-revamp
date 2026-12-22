import 'package:cleer/ui/agreements/create_agreement/models/create_agreement_prefill.dart';
import 'package:cleer/ui/home/home/widgets/home_returning.dart' show payAgainPeople;
import 'package:cleer/ui/support/widgets/ava_button.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';

void main() {
  test('Ava’s tab is on every signed-in page, including money pages; only her own chat and the locked app go without', () {
    for (final path in ['/home', '/profile', '/profile/storefront', '/agreements/details/x/delivery', '/profile/account_security',
        '/profile/payout_destination', '/agreements/details/x', '/agreements/create', '/kyc']) {
      expect(showFloatingAppActions(Uri.parse(path)), isTrue, reason: path);
    }
    for (final path in ['/profile/help_support', '/onboarding', '/splash', '/unlock', '/quick_unlock']) {
      expect(showFloatingAppActions(Uri.parse(path)), isFalse, reason: path);
    }
  });

  test('the tab stays on screen wherever it is dragged', () {
    expect(clampHandle(handleStartFromBottom, 800), handleStartFromBottom);
    expect(clampHandle(-50, 800), handleMinFromBottom);
    expect(clampHandle(5000, 800), 800 - handleTopGap);
    // It fits in a page's 16 px side margin, so it covers no words or buttons.
    expect(touchWidth, lessThanOrEqualTo(18));
    expect(handleWidth, lessThan(touchWidth + 0.01));
  });

  testWidgets('an open sheet or dialog is counted, so Ava steps aside for it', (tester) async {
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

  testWidgets('a full page with its own buttons no longer hides Ava: the slim tab sits in its margin', (tester) async {
    openPopups.value = 0;
    final key = GlobalKey<NavigatorState>();
    await tester.pumpWidget(MaterialApp(navigatorKey: key, navigatorObservers: [PopupCountObserver()], home: const Scaffold(body: Text('deal'))));
    final done = pushOverAppActions<void>(key.currentState!, MaterialPageRoute<void>(fullscreenDialog: true, builder: (_) => const Scaffold(body: Text('pay'))));
    await tester.pumpAndSettle();
    expect(find.text('pay'), findsOneWidget);
    expect(openPopups.value, 0);
    key.currentState!.pop();
    await tester.pumpAndSettle();
    await done;
    expect(openPopups.value, 0);
  });

  test('Pay again: names and initials from the server, at most three, nothing malformed', () {
    final people = payAgainPeople({
      'people': [
        {'agreementId': 'd1', 'name': 'Bisi', 'initials': 'BL'},
        {'agreementId': 'd2', 'name': '  ', 'initials': 'XX'},
        {'agreementId': 7, 'name': 'Bad'},
        {'agreementId': 'd3', 'name': 'Ngozi', 'initials': 'NE'},
        {'agreementId': 'd4', 'name': 'Adaobi'},
        {'agreementId': 'd5', 'name': 'Emeka', 'initials': 'EO'},
      ],
    });
    expect(people.map((p) => p.agreementId), ['d1', 'd3', 'd4']);
    expect(people[2].initials, '');
    expect(payAgainPeople(null), isEmpty);
    expect(payAgainPeople({'people': 'x'}), isEmpty);
  });

  test('a Pay again link carries a deal id and a short name, never anything else', () {
    expect(const CreateAgreementPrefill(repeatOf: 'd1', repeatName: ' Bisi ', repeatInitials: 'bl').cleanRepeat, (id: 'd1', name: 'Bisi', initials: 'BL'));
    expect(const CreateAgreementPrefill(repeatOf: 'd1', repeatName: 'Bisi').cleanRepeat?.initials, 'B');
    expect(const CreateAgreementPrefill(repeatOf: '../x', repeatName: 'Bisi').cleanRepeat, isNull);
    expect(const CreateAgreementPrefill(repeatOf: 'd1', repeatName: '').cleanRepeat, isNull);
    expect(const CreateAgreementPrefill(repeatOf: 'd1', repeatName: 'Bisi', repeatInitials: '<b>xyz').cleanRepeat?.initials, 'BX');
  });
}
