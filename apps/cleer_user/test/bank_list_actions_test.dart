import 'dart:async';

import 'package:cleer/domain/providers/payout_destination/payout_destination_provider.dart';
import 'package:cleer/ui/profile/payout_destination/view_model/payout_destination_view_model.dart';
import 'package:cleer/ui/profile/payout_destination/widgets/payout_destination_card.dart';
import 'package:cleer/ui/profile/payout_destination/widgets/payout_destination_screen.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';

import 'screenshots/details_test.dart' show guestOverrides;
import 'screenshots/harness.dart';

final _gt = PayoutDestination(accountNumber: '0266850794', bankCode: '058', bankName: 'GTBank Plc', accountName: 'ADA OKAFOR', createdAt: DateTime(2026, 6, 1));
final _opay = PayoutDestination(accountNumber: '8140779765', bankCode: '999992', bankName: 'Opay', accountName: 'Ada Okafor', createdAt: DateTime(2026, 1, 1));
// Shown the moment it is added: the server's date has not arrived yet.
final _justAdded = PayoutDestination(accountNumber: '3333333333', bankCode: '044', bankName: 'Access Bank', accountName: 'Ada Okafor');

class _Banks extends UserPayoutDestinations {
  _Banks(this.saved);
  final List<PayoutDestination> saved;
  @override
  FutureOr<List<PayoutDestination>> build() => saved;
}

void main() {
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));

  test('a bank with no date yet sorts as newest and never crashes the list', () {
    expect(newestBankFirst([_opay, _gt]).map((d) => d.bankName), ['GTBank Plc', 'Opay']);
    expect(newestBankFirst([_opay, _justAdded, _gt]).first, _justAdded);
    expect(newestBankFirst(const []), isEmpty);
  });

  Future<List<PayoutDestination>> open(WidgetTester tester, List<PayoutDestination> saved, {Map<String, dynamic>? main}) async {
    final made = <PayoutDestination>[];
    var current = main ?? {'accountNumber': _gt.accountNumber, 'bankCode': _gt.bankCode};
    await pumpScreen(tester, const PayoutDestinationScreen(), size: const Size(390, 1400), overrides: [
      ...guestOverrides,
      userPayoutDestinationsProvider.overrideWith(() => _Banks(saved)),
      mainPayoutReadProvider.overrideWithValue(() async => current),
      mainPayoutSetProvider.overrideWithValue((account) async {
        made.add(account);
        current = {'accountNumber': account.accountNumber, 'bankCode': account.bankCode};
        return {'ok': true};
      }),
    ]);
    await settle(tester);
    return made;
  }

  testWidgets('each bank can be removed, the main one is marked, and there is no empty blue box', (tester) async {
    await open(tester, [_gt, _opay]);
    expect(find.byKey(const Key('removeBank')), findsNWidgets(2));
    expect(find.byKey(const Key('mainBank')), findsOneWidget);
    expect(find.byKey(const Key('makeMainBank')), findsOneWidget);
    expect(find.byKey(const Key('mainBankExplain')), findsOneWidget);
    // The card on the right holds only words now.
    final card = find.byType(PayoutDestinationCard).first;
    final boxes = tester.widgetList<Container>(find.descendant(of: card, matching: find.byType(Container)));
    expect(boxes.where((c) => c.child == null && c.decoration != null), isEmpty);
    expect(tester.takeException(), isNull);
  });

  testWidgets('"Make main" tells the server and moves the mark', (tester) async {
    final made = await open(tester, [_gt, _opay]);
    await tester.tap(find.byKey(const Key('makeMainBank')));
    await settle(tester);
    expect(made, [_opay]);
    final mainCard = find.ancestor(of: find.byKey(const Key('mainBank')), matching: find.byType(PayoutDestinationCard));
    expect(tester.widget<PayoutDestinationCard>(mainCard).payoutDestination, _opay);
  });

  testWidgets('with one bank there is nothing to choose: no mark, no "Make main", still removable', (tester) async {
    await open(tester, [_gt]);
    expect(find.byKey(const Key('mainBank')), findsNothing);
    expect(find.byKey(const Key('makeMainBank')), findsNothing);
    expect(find.byKey(const Key('mainBankExplain')), findsNothing);
    expect(find.byKey(const Key('removeBank')), findsOneWidget);
  });

  testWidgets('when the server cannot say which bank is main, the page still lists and removes banks', (tester) async {
    await open(tester, [_gt, _opay, _justAdded], main: const {});
    expect(find.byType(PayoutDestinationCard), findsNWidgets(3));
    expect(find.byKey(const Key('mainBank')), findsNothing);
    expect(find.byKey(const Key('makeMainBank')), findsNothing);
    expect(find.byKey(const Key('removeBank')), findsNWidgets(3));
    expect(tester.takeException(), isNull);
  });
}
