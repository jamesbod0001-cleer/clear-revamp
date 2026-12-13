import 'package:cleer/domain/providers/guest/sample_data.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/ui/payment_orchestrator/state/payment_orchestrator_state.dart';
import 'package:cleer/ui/payment_orchestrator/view_model/payment_orchestrator_view_model.dart';
import 'package:cleer/ui/payment_orchestrator/widgets/payment_orchestrator_view.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_core/models/virtual_account/virtual_account.dart';
import 'package:command_it/command_it.dart';
import 'package:flutter/material.dart';
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:flutter_test/flutter_test.dart';
import 'screenshots/harness.dart';

final deal = SampleData.ongoingAgreements.first.copyWith(
  status: AgreementStatus.awaitingFunding,
);

class _Checkout extends PaymentOrchestratorViewModel {
  _Checkout(this.step, {this.notSeen = false});
  final PaymentOrchestratorStep step;
  final bool notSeen;
  int checks = 0, changes = 0, cancels = 0;

  @override
  Future<PaymentOrchestratorState> build(String agreementId) async {
    generateVirtualAccount = Command.createAsyncNoParamNoResult(() async {});
    return PaymentOrchestratorState(
      agreement: deal,
      currentStep: step,
      ongoingVirtualAccount: VirtualAccount(
        id: 'van-test',
        accountNumber: '0000000001',
        bankName: 'Test bank',
        accountType: VirtualAccountType.dynamic,
        amount: deal.amount,
        reference: 'test-only',
        note: '',
        expiresAt: DateTime(2099),
        createdAt: DateTime(2026),
      ),
    );
  }

  @override
  bool get bankTransferNotSeenYet => notSeen;
  @override
  Future<void> verifyTransaction() async => checks++;
  @override
  Future<void> changePaymentMethod() async => changes++;
  @override
  Future<void> handleRejectionFromPaymentFlow() async => cancels++;
}

Future<_Checkout> _open(
  WidgetTester tester,
  PaymentOrchestratorStep step, {
  bool notSeen = false,
}) async {
  final vm = _Checkout(step, notSeen: notSeen);
  await pumpScreen(
    tester,
    PaymentOrchestratorView(agreement: deal),
    size: const Size(390, 1500),
    overrides: [
      paymentOrchestratorViewModelProvider(deal.id!).overrideWith(() => vm),
      paymentConfigurationProvider.overrideWith(
        (ref) async => {
          'paymentEnvironment': 'sandbox',
          'paymentMethods': ['BANK_TRANSFER', 'USSD'],
        },
      ),
    ],
  );
  await tester.pump();
  return vm;
}

void main() {
  // A phone with nothing switched on: "Ask again before money moves" is read from the phone's own storage.
  setUp(() => FlutterSecureStorage.setMockInitialValues({}));
  testWidgets('waiting for confirmation offers a way to check again, leave or change method', (tester) async {
    final vm = await _open(tester, PaymentOrchestratorStep.waitingForConfirmation);
    expect(find.textContaining('Don’t pay again'), findsOneWidget);
    expect(find.text('View deal'), findsOneWidget);
    await tester.ensureVisible(find.text('Check again'));
    await tester.tap(find.text('Check again'));
    expect(vm.checks, 1);
    await tester.ensureVisible(find.text('Change payment method'));
    await tester.tap(find.text('Change payment method'));
    expect(vm.changes, 1);
  });

  testWidgets('a failed payment offers no cancel of its own; cancelling is done on the deal screen', (tester) async {
    final vm = await _open(tester, PaymentOrchestratorStep.paymentNotSecured);
    expect(find.text('Cancel agreement'), findsNothing);
    expect(vm.cancels, 0);
  });

  testWidgets('a transfer not seen yet keeps the same account and says not to pay again', (tester) async {
    final vm = await _open(tester, PaymentOrchestratorStep.payWithBankTransfer, notSeen: true);
    expect(find.byKey(const ValueKey('bankTransferNotSeenYet')), findsOneWidget);
    expect(find.text('0000000001'), findsOneWidget);
    expect(find.text('I’ve sent the money'), findsNothing);
    await tester.ensureVisible(find.text('Check again'));
    await tester.tap(find.text('Check again'));
    expect(vm.checks, 1);
  });
}
