import 'package:cleer/domain/providers/v6/v6_providers.dart' show banksProvider;
import 'package:cleer/ui/agreements/bank_account/bank_account_deal_screen.dart';
import 'package:cleer_api/cleer_api.dart' show growthRepositoryProvider;
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_core/data/nigerian_banks.dart' show NgBank;
import 'package:cleer_ui/widgets/buttons/primary_button.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:result_dart/result_dart.dart';

import 'screenshots/harness.dart';

class _Lookup extends Fake implements GrowthRepository {
  @override
  Future<ResultDart<Object, DataFailure>> action(String action, [Map<String, dynamic> payload = const {}]) async =>
      Success({'ownAccount': false, 'accountName': 'ADA OBI', 'alert': 'NONE'});
}

void main() {
  testWidgets('changing the account number drops the looked-up name and blocks Continue', (tester) async {
    await pumpScreen(tester, const BankAccountDealScreen(), overrides: [
      growthRepositoryProvider.overrideWithValue(_Lookup()),
      banksProvider.overrideWith((ref) async => const [NgBank('GTBank', 'Guaranty Trust Bank', 'Commercial', '058')]),
    ]);
    await tester.pumpAndSettle();
    final fields = find.byType(TextField);
    await tester.enterText(fields.at(0), '5000');
    await tester.enterText(fields.at(1), '0123456789');
    await tester.tap(find.text('Select Bank'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Guaranty Trust Bank'));
    await tester.pumpAndSettle();
    await tester.tap(find.text('Select a bank to look up the account name.'));
    await tester.pumpAndSettle();

    bool canContinue() => tester.widget<PrimaryButton>(find.byType(PrimaryButton)).onPressed != null;
    expect(find.text('ADA OBI'), findsOneWidget);
    expect(canContinue(), isTrue);

    // Below the smallest deal allowed (the shared rule), Continue is off and the minimum is shown.
    await tester.enterText(fields.at(0), '500');
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('bankDealMinimum')), findsOneWidget);
    expect(find.text('Minimum ₦1,500'), findsOneWidget);
    expect(canContinue(), isFalse);
    await tester.enterText(fields.at(0), '1500');
    await tester.pumpAndSettle();
    expect(find.byKey(const Key('bankDealMinimum')), findsNothing);
    expect(canContinue(), isTrue);

    await tester.enterText(fields.at(1), '0123456780');
    await tester.pumpAndSettle();
    expect(find.text('ADA OBI'), findsNothing);
    expect(canContinue(), isFalse);
  });

  testWidgets('opened from the create steps, it keeps the amount already typed', (tester) async {
    await pumpScreen(tester, const BankAccountDealScreen(initialAmount: '5000'), overrides: [
      growthRepositoryProvider.overrideWithValue(_Lookup()),
      banksProvider.overrideWith((ref) async => const [NgBank('GTBank', 'Guaranty Trust Bank', 'Commercial', '058')]),
    ]);
    await tester.pumpAndSettle();
    expect(find.widgetWithText(TextField, '5000'), findsOneWidget);
  });
}
