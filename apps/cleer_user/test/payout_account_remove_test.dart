import 'dart:async';

import 'package:cleer/domain/providers/payout_destination/payout_destination_provider.dart';
import 'package:cleer/domain/providers/guest/sample_data.dart';
import 'package:cleer/domain/providers/v7/cancel_providers.dart';
import 'package:cleer/ui/cancel/cancel_widgets.dart';
import 'package:cleer/ui/profile/payout_destination/view_model/payout_destination_view_model.dart';
import 'package:cleer/ui/profile/payout_destination/widgets/remove_bank_account_bottom_sheet.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

import 'screenshots/harness.dart';

final _old = PayoutDestination(accountNumber: '0123456789', bankCode: '044', bankName: 'Access Bank', accountName: 'Ada Okafor', createdAt: DateTime(2026, 1, 1));
final _new = PayoutDestination(accountNumber: '2222222222', bankCode: '057', bankName: 'Zenith Bank', accountName: 'Ada Okafor', createdAt: DateTime(2026, 6, 1));

class _Banks extends UserPayoutDestinations {
  @override
  FutureOr<List<PayoutDestination>> build() => [_old, _new];
}

void main() {
  // A phone with nothing switched on: "Ask again before money moves" is read from the phone's own storage.
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));
  testWidgets('Remove a payout account still used by open deals: refused with how many, then moved and removed', (tester) async {
    final calls = <(PayoutDestination, PayoutDestination?, String?)>[];
    late WidgetRef seen;
    await pumpScreen(tester, Scaffold(body: Consumer(builder: (context, ref, _) {
      seen = ref;
      return Center(child: TextButton(onPressed: () => RemoveBankAccountBottomSheet.show(context, _old), child: const Text('open')));
    })), size: const Size(390, 1200), overrides: [
      userPayoutDestinationsProvider.overrideWith(_Banks.new),
      payoutAccountRemoveProvider.overrideWithValue((account, moveTo, secret) async {
        calls.add((account, moveTo, secret));
        // The server keeps it while two unpaid deals still pay into it; with somewhere to move them, it goes.
        return moveTo == null ? {'removed': false, 'reason': 'ACCOUNT_IN_USE', 'openDeals': 2, 'amount': 45000} : {'removed': true};
      }),
    ]);
    await tester.tap(find.text('open'));
    await settle(tester);
    expect(find.text('Remove Bank Account?'), findsOneWidget);
    await tester.tap(find.text('Remove Account'));
    await settle(tester);

    expect(find.text('This account is still in use'), findsOneWidget);
    expect(find.textContaining('2 open deals worth'), findsOneWidget);
    expect(find.textContaining('move those deals to it first'), findsOneWidget);
    expect(seen.read(userPayoutDestinationsProvider).value, hasLength(2), reason: 'nothing was removed');
    await snap(tester, 'remove-account-in-use');

    await tester.tap(find.text('Move deals to another account'));
    await settle(tester);
    await tester.tap(find.text('2222222222'));
    await settle(tester);

    // Moving the deals sends their money elsewhere: the PIN (or password) is asked first, and the server checks it.
    expect(find.text('Enter your Cleer PIN to send this payout to another account. No PIN yet? Enter your password.'), findsOneWidget);
    expect(calls, hasLength(1), reason: 'nothing is moved before the PIN is given');
    await tester.enterText(find.byKey(const ValueKey('payout-move-secret')), '135790');
    await tester.tap(find.byKey(const ValueKey('payout-move-confirm')));
    await settle(tester);

    expect(calls.last.$2?.accountNumber, '2222222222');
    expect(calls.last.$3, '135790');
    expect(find.text('This account is still in use'), findsNothing, reason: 'the sheet closes once removed');
    expect(seen.read(userPayoutDestinationsProvider).value!.map((d) => d.accountNumber), ['2222222222']);
  });

  testWidgets('An account no open deal uses is removed straight away', (tester) async {
    await pumpScreen(tester, Scaffold(body: Builder(builder: (context) =>
        Center(child: TextButton(onPressed: () => RemoveBankAccountBottomSheet.show(context, _old), child: const Text('open'))))),
      overrides: [
        userPayoutDestinationsProvider.overrideWith(_Banks.new),
        payoutAccountRemoveProvider.overrideWithValue((account, moveTo, secret) async => {'removed': true}),
      ]);
    await tester.tap(find.text('open'));
    await settle(tester);
    await tester.tap(find.text('Remove Account'));
    await settle(tester);
    expect(find.text('Remove Bank Account?'), findsNothing);
  });

  testWidgets('a seller whose deal’s payout account was removed is offered “Use another account”', (tester) async {
    final deal = SampleData.ongoingAgreements.first.copyWith(id: 'd1', status: AgreementStatus.processingRelease, payoutAccountMissing: true);
    await pumpScreen(tester, Scaffold(body: SingleChildScrollView(child: AgreementCancelSection(agreement: deal))), overrides: [
      cancelOptionsProvider('d1').overrideWith((ref) async => CancelOptions({'status': 'PROCESSING_RELEASE', 'isBuyer': false, 'paid': 4500})),
    ]);
    expect(find.text('Choose where to be paid'), findsOneWidget);
    expect(find.text('Use another account'), findsOneWidget);
  });

  testWidgets('cancelling the PIN moves nothing and keeps the account', (tester) async {
    final calls = <(PayoutDestination, PayoutDestination?, String?)>[];
    await pumpScreen(tester, Scaffold(body: Builder(builder: (context) =>
        Center(child: TextButton(onPressed: () => RemoveBankAccountBottomSheet.show(context, _old), child: const Text('open'))))),
      size: const Size(390, 1200),
      overrides: [
        userPayoutDestinationsProvider.overrideWith(_Banks.new),
        payoutAccountRemoveProvider.overrideWithValue((account, moveTo, secret) async {
          calls.add((account, moveTo, secret));
          return moveTo == null ? {'removed': false, 'reason': 'ACCOUNT_IN_USE', 'openDeals': 1, 'amount': 900000} : {'removed': true};
        }),
      ]);
    await tester.tap(find.text('open'));
    await settle(tester);
    await tester.tap(find.text('Remove Account'));
    await settle(tester);
    await tester.tap(find.text('Move deals to another account'));
    await settle(tester);
    await tester.tap(find.text('2222222222'));
    await settle(tester);
    await tester.tap(find.text('Cancel'));
    await settle(tester);
    expect(calls.map((c) => c.$2), [null], reason: 'only the first try, which moved nothing');
  });
}
