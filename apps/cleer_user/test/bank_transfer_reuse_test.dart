import 'dart:async';

import 'package:cleer/domain/providers/agreement/agreement_provider.dart';
import 'package:cleer/domain/providers/flutterwave/flutterwave_provider.dart';
import 'package:cleer/domain/providers/guest/sample_data.dart';
import 'package:cleer/domain/use_cases/agreement/agreement_use_case.dart';
import 'package:cleer/domain/use_cases/flutterwave/flutterwave_use_case.dart';
import 'package:cleer/domain/use_cases/transaction/transaction_use_case.dart';
import 'package:cleer/ui/payment_orchestrator/state/payment_orchestrator_state.dart';
import 'package:cleer/ui/payment_orchestrator/view_model/payment_orchestrator_view_model.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_core/models/charge/charge.dart';
import 'package:cleer_core/models/virtual_account/virtual_account.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:fpdart/fpdart.dart' show Option, Some;
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:result_dart/result_dart.dart';

final deal = SampleData.ongoingAgreements.first.copyWith(
  status: AgreementStatus.awaitingFunding,
);

class _Agreement extends AgreementUseCase {
  @override
  void build() {}
  @override
  Future<ResultDart<Agreement, DataFailure>> getAgreement(String id) async =>
      Success(deal);
}

class _LiveAgreement extends AgreementDetails {
  @override
  FutureOr<Agreement> build(String id) => deal;
}

class _Payments extends FlutterwaveUseCase {
  int issued = 0;
  @override
  void build() {}
  @override
  Future<ResultDart<VirtualAccount, DataFailure>> initiatePayWithBankTransfer(
    Agreement agreement,
  ) async {
    issued++;
    return Success(
      VirtualAccount(
        id: 'van-$issued',
        accountNumber: '000000000$issued',
        bankName: 'Test bank',
        accountType: VirtualAccountType.dynamic,
        amount: agreement.amount,
        reference: 'ref-$issued',
        note: '',
        expiresAt: DateTime(2099),
        createdAt: DateTime(2026),
      ),
    );
  }

  @override
  Future<ResultDart<List<Charge>, DataFailure>> listCharges(
    ListChargesParams params,
  ) async => const Success([]);
}

class _Transactions extends TransactionUseCase {
  @override
  void build() {}
  @override
  Future<ResultDart<Option<Transaction>, DataFailure>>
  getTransactionByFlutterwaveId(String id) async => Success(
    Some(
      Transaction(
        id: 'tx-test',
        paymentMethodType: PaymentMethodType.bankTransfer,
        reference: 'ref-1',
        flutterwaveId: id,
        amount: deal.amount,
      ),
    ),
  );
  @override
  Future<ResultDart<Transaction, DataFailure>> updateTransaction(
    Transaction transaction,
  ) async => Success(transaction);
}

void main() {
  testWidgets(
    'a slow bank transfer keeps the account already issued instead of creating a second one',
    (tester) async {
      final payments = _Payments();
      final c = ProviderContainer(
        overrides: [
          agreementUseCaseProvider.overrideWith(_Agreement.new),
          flutterwaveUseCaseProvider.overrideWith(() => payments),
          transactionUseCaseProvider.overrideWith(_Transactions.new),
          flutterwaveSavedPaymentMethodsProvider.overrideWith(
            (ref) async => [],
          ),
          agreementDetailsProvider(deal.id!).overrideWith(_LiveAgreement.new),
        ],
      );
      addTearDown(c.dispose);
      final p = paymentOrchestratorViewModelProvider(deal.id!);
      final sub = c.listen(p, (_, _) {});
      addTearDown(sub.close);
      await c.read(p.future);
      final vm = c.read(p.notifier);
      Future<void> issue() async {
        final done = vm.generateVirtualAccount.runAsync();
        for (var i = 0; i < 5; i++) {
          await tester.pump(const Duration(milliseconds: 100));
        }
        await done;
      }

      vm.goTo(PaymentOrchestratorStep.payWithBankTransfer);
      await issue();
      expect(c.read(p).value!.ongoingVirtualAccount!.id, 'van-1');
      expect(vm.bankTransferNotSeenYet, isFalse);

      final checking = vm.verifyTransaction();
      for (var i = 0; i < 31; i++) {
        await tester.pump(const Duration(seconds: 3));
      }
      await checking;
      expect(
        c.read(p).value!.currentStep,
        PaymentOrchestratorStep.payWithBankTransfer,
      );
      expect(vm.bankTransferNotSeenYet, isTrue);

      // The step asks for an account each time it appears.
      await issue();
      expect(payments.issued, 1);
      expect(c.read(p).value!.ongoingVirtualAccount!.accountNumber, '0000000001');

      // Choosing another method is the only thing that lets a new account be issued.
      await vm.changePaymentMethod().catchError((_) {});
      expect(vm.bankTransferNotSeenYet, isFalse);
      vm.goTo(PaymentOrchestratorStep.payWithBankTransfer);
      await issue();
      expect(payments.issued, 2);
    },
    timeout: const Timeout(Duration(seconds: 60)),
  );
}
