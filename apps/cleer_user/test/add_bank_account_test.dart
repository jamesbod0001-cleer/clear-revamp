import 'package:cleer/ui/profile/payout_destination/widgets/add_bank_account_bottom_sheet.dart';
import 'package:cleer/ui/profile/payout_destination/view_model/payout_destination_view_model.dart';
import 'package:cleer/domain/providers/flutterwave/flutterwave_provider.dart';
import 'package:cleer/domain/providers/network/network_provider.dart';
import 'package:cleer/domain/providers/security_lock_provider.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:command_it/command_it.dart';
import 'package:flutter/material.dart';
import 'package:flutter_test/flutter_test.dart';
import 'screenshots/harness.dart';

/// The bank-change question, failing as it does when the server can't be reached.
class _Unreachable extends Fake implements SecurityLockActions {
  int asked = 0;
  @override
  Future<SecurityLock?> guardBankChange() async {
    asked++;
    throw const DataFailure.unknown(code: 'UNAVAILABLE', message: 'The service is not available.');
  }
}

/// Records what "Add account" would save.
class _Saving extends PayoutDestinationViewModel {
  final saved = <PayoutDestination>[];
  @override
  void build() {
    resolveAccountForPayoutDestinationCommand = Command.createAsync<ResolveAccountParams, String>((p) async => 'TEST CUSTOMER', initialValue: '');
    createPayoutDestinationCommand = Command.createAsync<PayoutDestination, PayoutDestination?>((p) async {
      saved.add(p);
      return p;
    }, initialValue: null);
    deletePayoutDestinationCommand = Command.createAsync<RemovePayoutAccountParams, PayoutDestination?>((p) async => p.account, initialValue: null);
  }
}

class _VM extends PayoutDestinationViewModel {
  @override
  void build() {
    resolveAccountForPayoutDestinationCommand =
        Command.createAsync<ResolveAccountParams, String>(
          (p) async => 'TEST CUSTOMER',
          initialValue: '',
        );
    createPayoutDestinationCommand =
        Command.createAsync<PayoutDestination, PayoutDestination?>(
          (p) async =>
              throw StateError('Bank provider temporarily unavailable'),
          initialValue: null,
          errorFilter: const LocalErrorFilter(),
        );
    deletePayoutDestinationCommand =
        Command.createAsync<RemovePayoutAccountParams, PayoutDestination?>(
          (p) async => p.account,
          initialValue: null,
        );
  }
}

void main() {
  testWidgets(
    'resolved bank enables Add account in testing and input changes invalidate the old result',
    (tester) async {
      await pumpScreen(
        tester,
        const Scaffold(
          body: SingleChildScrollView(
            child: Padding(
              padding: EdgeInsets.all(16),
              child: AddBankAccountBottomSheet(),
            ),
          ),
        ),
        size: const Size(500, 1100),
        overrides: [
          payoutDestinationViewModelProvider.overrideWith(_VM.new),
          getBanksProvider(CountryCode.NG).overrideWith(
            (ref) async => const [
              Bank(id: '1', code: '058', name: 'Test Bank'),
            ],
          ),
          connectionStatusProvider.overrideWith(
            (ref) => Stream.value(AppConnectionStatus.connected),
          ),
        ],
      );
      await tester.tap(find.byType(TextField).first);
      await settle(tester);
      await tester.tap(find.text('Test Bank').first);
      await settle(tester);
      final fields = find.byType(TextField);
      await tester.enterText(fields.last, '0123456789');
      await settle(tester);
      expect(find.text('TEST CUSTOMER'), findsOneWidget);
      final button = find.byType(FilledButton).last;
      expect(tester.widget<FilledButton>(button).onPressed, isNotNull);
      await tester.tap(button);
      await settle(tester);
      expect(find.byType(AddBankAccountBottomSheet), findsOneWidget);
      expect(
        tester.widget<TextField>(fields.last).controller!.text,
        '0123456789',
      );

      await tester.enterText(fields.last, '012345678');
      await settle(tester);
      expect(tester.widget<FilledButton>(button).onPressed, isNull);
      expect(tester.takeException(), isNull);
    },
  );

  testWidgets('when the bank-change check can’t be answered, the bank is not added and the person is told', (tester) async {
    FlutterSecureStorage.setMockInitialValues({});
    final vm = _Saving();
    final actions = _Unreachable();
    await pumpScreen(
      tester,
      const Scaffold(body: SingleChildScrollView(child: Padding(padding: EdgeInsets.all(16), child: AddBankAccountBottomSheet()))),
      size: const Size(500, 1100),
      overrides: [
        payoutDestinationViewModelProvider.overrideWith(() => vm),
        securityLockActionsProvider.overrideWithValue(actions),
        getBanksProvider(CountryCode.NG).overrideWith((ref) async => const [Bank(id: '1', code: '058', name: 'Test Bank')]),
        connectionStatusProvider.overrideWith((ref) => Stream.value(AppConnectionStatus.connected)),
      ],
    );
    await tester.tap(find.byType(TextField).first);
    await settle(tester);
    await tester.tap(find.text('Test Bank').first);
    await settle(tester);
    await tester.enterText(find.byType(TextField).last, '0123456789');
    await settle(tester);
    await tester.tap(find.byType(FilledButton).last);
    await settle(tester);
    expect(actions.asked, 1);
    expect(vm.saved, isEmpty);
    expect(find.textContaining('so the bank account wasn’t added'), findsOneWidget);
  });
}
