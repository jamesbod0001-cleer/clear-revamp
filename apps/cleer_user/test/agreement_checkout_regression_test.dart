import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/domain/providers/agreement/agreement_provider.dart';
import 'package:cleer/domain/providers/flutterwave/flutterwave_provider.dart';
import 'package:cleer_core/models/payment_method/payment_method.dart';
import 'package:cleer_core/models/transaction/transaction_enums.dart';
import 'package:cleer/domain/use_cases/transaction/transaction_use_case.dart';
import 'package:cleer_core/models/virtual_account/virtual_account.dart';
import 'package:fpdart/fpdart.dart' show Option, Some;
import 'package:cleer/ui/agreements/agreement_details/view_model/upload_package_photos_view_model.dart';
import 'package:cleer/ui/agreements/agreement_details/view_model/review_delivery_information_view_model.dart';
import 'dart:async';
import 'package:cleer/domain/providers/guest/sample_data.dart';
import 'package:cleer/domain/use_cases/agreement/agreement_use_case.dart';
import 'package:cleer/domain/use_cases/flutterwave/flutterwave_use_case.dart';
import 'package:cleer/ui/agreements/accept_agreement/state/accept_agreement_state.dart';
import 'package:cleer/ui/agreements/accept_agreement/view_model/accept_agreement_view_model.dart';
import 'package:cleer/ui/agreements/create_agreement/models/agreement_type.dart';
import 'package:cleer/ui/agreements/create_agreement/state/create_agreement_state.dart';
import 'package:cleer/ui/agreements/create_agreement/view_model/create_agreement_view_model.dart';
import 'package:cleer/ui/payment_orchestrator/state/payment_orchestrator_state.dart';
import 'package:cleer/ui/payment_orchestrator/view_model/payment_orchestrator_view_model.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_core/models/charge/charge.dart';
import 'package:flutter_test/flutter_test.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:result_dart/result_dart.dart';

final deal = SampleData.ongoingAgreements.first;

class _SignedIn extends UserProfile {
  @override
  User build() => SampleData.guestUser;
}

class _Agreement extends AgreementUseCase {
  bool reject = false;
  int updates = 0;
  @override
  void build() {}
  @override
  Future<ResultDart<Agreement, DataFailure>> initiateAgreement(
    CreateAgreementFormData formData, {
    Map<String, dynamic>? orderTerms,
    String? againOf,
  }) async => reject
      ? const Failure(DataFailure.unknown(message: 'Try again'))
      : Success(deal);
  @override
  Future<ResultDart<String, DataFailure>> joinAgreement(String code, {Map<String, dynamic>? options}) async =>
      Success(deal.id!);
  @override
  Future<ResultDart<Agreement, DataFailure>> getAgreement(String id) async =>
      Success(
        deal.copyWith(
          physicalDeliveryContext: const PhysicalDeliveryContext(
            status: PhysicalDeliveryContextStatus.awaitingPackaging,
          ),
        ),
      );
  @override
  Future<ResultDart<Agreement, DataFailure>> updateAgreement(
    Agreement agreement,
  ) async {
    updates++;
    return Success(agreement);
  }
}

class _Accept extends AcceptAgreementViewModel {
  @override
  FutureOr<AcceptAgreementState> build(String code) => AcceptAgreementState(
    agreementPreview: AgreementPreview(
      shortCode: code,
      amount: deal.amount,
      currency: deal.currency,
      disbursementType: deal.disbursementType,
      category: deal.category,
      description: deal.description,
      initiatorRole: deal.initiatorRole,
      status: deal.status,
    ),
  );
}

class _Checkout extends PaymentOrchestratorViewModel {
  @override
  FutureOr<PaymentOrchestratorState> build(String id) =>
      PaymentOrchestratorState(agreement: deal);
}

class _Payments extends FlutterwaveUseCase {
  @override
  void build() {}
  @override
  Future<ResultDart<Charge, DataFailure>> startHostedCheckout(
    Agreement agreement, {
    double? expectedTotal,
    bool foreignCard = false,
    bool saveCard = false,
  }) async =>
      const Failure(DataFailure.unknown(message: 'Temporarily unavailable'));
}

class _BankCheckout extends PaymentOrchestratorViewModel {
  @override
  FutureOr<PaymentOrchestratorState> build(String id) =>
      PaymentOrchestratorState(
        agreement: deal,
        ongoingVirtualAccount: VirtualAccount(
          id: 'van-test',
          accountNumber: '0000000000',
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

class _PendingBank extends _Payments {
  @override
  Future<ResultDart<List<Charge>, DataFailure>> listCharges(
    ListChargesParams params,
  ) async => Success([
    Charge(
      id: 'chg-test',
      agreementId: deal.id!,
      reference: 'test-only',
      amount: deal.amount,
      currency: 'NGN',
      status: ChargeStatus.pending,
      action: const ChargeAction.none(),
    ),
  ]);
}

class _Transactions extends TransactionUseCase {
  int writes = 0;
  Transaction? last;
  @override
  void build() {}
  @override
  Future<ResultDart<Option<Transaction>, DataFailure>>
  getTransactionByFlutterwaveId(String id) async => Success(
    Some(
      Transaction(
        id: 'tx-test',
        paymentMethodType: PaymentMethodType.bankTransfer,
        reference: 'test-only',
        flutterwaveId: id,
        amount: deal.amount,
      ),
    ),
  );
  @override
  Future<ResultDart<Transaction, DataFailure>> updateTransaction(
    Transaction transaction,
  ) async {
    writes++;
    last = transaction;
    return Success(transaction);
  }
}

class _LiveAgreement extends AgreementDetails {
  @override
  FutureOr<Agreement> build(String id) => deal;
}

class _Collections extends _Payments {
  bool reject = false;
  @override
  Future<ResultDart<PaymentMethod, DataFailure>> createPaymentMethod(
    CreatePaymentMethodParams params, {
    bool save = true,
  }) async => const Success(
    PaymentMethod(
      id: 'pm-test',
      type: PaymentMethodType.ussd,
      ussdDetails: USSDDetails(accountBankCode: '001'),
    ),
  );
  @override
  Future<ResultDart<Charge, DataFailure>> createCharge({
    required Agreement agreement,
    required PaymentMethod paymentMethod,
  }) async => reject
      ? const Failure(DataFailure.unknown(message: 'Collection unavailable'))
      : Success(
          Charge(
            id: 'chg-test',
            agreementId: agreement.id!,
            reference: 'test-only',
            amount: agreement.amount,
            currency: 'NGN',
            status: ChargeStatus.pending,
            action: const ChargeAction.displayInstruction('*test-code#'),
          ),
        );
  @override
  Future<ResultDart<VirtualAccount, DataFailure>> initiatePayWithBankTransfer(
    Agreement agreement,
  ) async => Success(
    VirtualAccount(
      id: 'van-test',
      accountNumber: '0000000000',
      bankName: 'Test bank',
      accountType: VirtualAccountType.dynamic,
      amount: agreement.amount,
      reference: 'test-only',
      note: '',
      expiresAt: DateTime(2099),
      createdAt: DateTime(2026),
    ),
  );
}

void main() {
  test(
    'bank callback replacing the virtual account ID does not show a missing-payment error',
    () async {
      final tx = _MissingTransactions();
      final p = paymentOrchestratorViewModelProvider(deal.id!);
      final c = ProviderContainer(
        overrides: [
          p.overrideWith(_BankCheckout.new),
          transactionUseCaseProvider.overrideWith(() => tx),
          agreementUseCaseProvider.overrideWith(_Agreement.new),
        ],
      );
      addTearDown(c.dispose);
      final sub = c.listen(p, (_, _) {});
      addTearDown(sub.close);
      await c.read(p.future);
      await c.read(p.notifier).verifyTransaction();
      expect(c.read(p).hasError, isFalse);
      expect(c.read(p).value!.agreement.status, deal.status);
      expect(tx.writes, 0);
    },
  );
  test(
    'bank and USSD commands initialize and preserve the agreement through a charge request',
    () async {
      final payments = _Collections();
      final c = ProviderContainer(
        overrides: [
          agreementUseCaseProvider.overrideWith(_Agreement.new),
          flutterwaveUseCaseProvider.overrideWith(() => payments),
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
      await vm.generateVirtualAccount.runAsync();
      expect(c.read(p).value!.ongoingVirtualAccount!.id, 'van-test');
      final code = await vm.generateUSSDCode.runAsync(
        const Bank(id: 'bank', code: '001', name: 'Test bank'),
      );
      expect(code, '*test-code#');
      expect(c.read(p).value!.ongoingCharge!.id, 'chg-test');
      expect(c.read(p).value!.agreement.id, deal.id);
    },
  );
  testWidgets(
    'a bank transfer still pending at the polling deadline is not marked failed',
    (tester) async {
      final tx = _Transactions();
      final p = paymentOrchestratorViewModelProvider(deal.id!);
      final c = ProviderContainer(
        overrides: [
          p.overrideWith(_BankCheckout.new),
          flutterwaveUseCaseProvider.overrideWith(_PendingBank.new),
          transactionUseCaseProvider.overrideWith(() => tx),
        ],
      );
      addTearDown(c.dispose);
      final sub = c.listen(p, (_, _) {});
      addTearDown(sub.close);
      await c.read(p.future);
      final checking = c.read(p.notifier).verifyTransaction();
      for (var i = 0; i < 31; i++) {
        await tester.pump(const Duration(seconds: 3));
      }
      await checking;
      expect(tx.writes, 0);
      expect(c.read(p).hasError, isFalse);
      expect(
        c.read(p).value!.currentStep,
        PaymentOrchestratorStep.waitingForConfirmation,
      );
    },
  );
  testWidgets(
    'back from the card page, the app asks the server to check the payment instead of only waiting for the webhook',
    (tester) async {
      final tx = _Transactions();
      final p = paymentOrchestratorViewModelProvider(deal.id!);
      final c = ProviderContainer(
        overrides: [
          p.overrideWith(_HostedCheckout.new),
          agreementUseCaseProvider.overrideWith(() => _FundedWhenChecked(tx)),
          transactionUseCaseProvider.overrideWith(() => tx),
        ],
      );
      addTearDown(c.dispose);
      final sub = c.listen(p, (_, _) {});
      addTearDown(sub.close);
      await c.read(p.future);
      final checking = c.read(p.notifier).verifyTransaction();
      for (var i = 0; i < 21; i++) {
        await tester.pump(const Duration(seconds: 3));
      }
      await checking;
      // One ask to the server (which verifies with Flutterwave) was enough; the app never claims the payment itself.
      expect(tx.writes, 1);
      expect(tx.last!.status, isNot(TransactionStatus.successful));
      expect(c.read(p).hasError, isFalse);
      expect(c.read(p).value!.agreement.status, AgreementStatus.inProgress);
    },
  );
  test(
    'package photo submission retains selected state during upload and finishes loading',
    () async {
      final service = _Agreement();
      final c = ProviderContainer(
        // Photos are saved under the uploader's own storage folder, so the save needs the signed-in profile.
        overrides: [agreementUseCaseProvider.overrideWith(() => service), userProfileProvider.overrideWith(_SignedIn.new)],
      );
      addTearDown(c.dispose);
      final p = uploadPackagePhotosViewModelProvider(deal.id!);
      final sub = c.listen(p, (_, _) {});
      addTearDown(sub.close);
      await c.read(p.future);
      await c.read(p.notifier).saveAndContinue();
      expect(service.updates, 1);
      expect(c.read(p).hasError, isFalse);
      expect(c.read(p).isLoading, isFalse);
    },
  );
  test(
    'delivery confirmation finishes loading after success instead of waiting for a stream',
    () async {
      final service = _Agreement();
      final c = ProviderContainer(
        overrides: [agreementUseCaseProvider.overrideWith(() => service)],
      );
      addTearDown(c.dispose);
      final p = reviewDeliveryInformationViewModelProvider(deal.id!);
      final sub = c.listen(p, (_, _) {});
      addTearDown(sub.close);
      await c.read(p.future);
      await c.read(p.notifier).confirm();
      expect(service.updates, 1);
      expect(c.read(p).isLoading, isFalse);
      expect(c.read(p).hasError, isFalse);
    },
  );
  test(
    'successful agreement creation keeps form and shows the created agreement after loading',
    () async {
      final service = _Agreement();
      final c = ProviderContainer(
        overrides: [agreementUseCaseProvider.overrideWith(() => service)],
      );
      addTearDown(c.dispose);
      final p = createAgreementViewModelProvider(AgreementType.send);
      final sub = c.listen(p, (_, _) {});
      addTearDown(sub.close);
      await c.read(p.future);
      final vm = c.read(p.notifier);
      vm.onFormChanged(c.read(p).value!.formData.copyWith(amount: '2500'));
      expect(await vm.initiateAgreement(), isNull);
      expect(c.read(p).value!.agreement, deal);
      expect(
        c.read(p).value!.currentStep,
        CreateAgreementStep.agreementCreated,
      );
      expect(c.read(p).value!.formData.amount, '2500');
    },
  );
  test('agreement service failure retains inputs for retry', () async {
    final service = _Agreement()..reject = true;
    final c = ProviderContainer(
      overrides: [agreementUseCaseProvider.overrideWith(() => service)],
    );
    addTearDown(c.dispose);
    final p = createAgreementViewModelProvider(AgreementType.send);
    final sub = c.listen(p, (_, _) {});
    addTearDown(sub.close);
    await c.read(p.future);
    final vm = c.read(p.notifier);
    vm.onFormChanged(c.read(p).value!.formData.copyWith(amount: '2500'));
    expect(await vm.initiateAgreement(), isNotNull);
    expect(c.read(p).value!.formData.amount, '2500');
    service.reject = false;
    expect(await vm.initiateAgreement(), isNull);
  });
  test(
    'buyer joins seller agreement and advances to checkout after loading',
    () async {
      final c = ProviderContainer(
        overrides: [
          agreementUseCaseProvider.overrideWith(_Agreement.new),
          acceptAgreementViewModelProvider('TEST').overrideWith(_Accept.new),
        ],
      );
      addTearDown(c.dispose);
      final p = acceptAgreementViewModelProvider('TEST');
      final sub = c.listen(p, (_, _) {});
      addTearDown(sub.close);
      await c.read(p.future);
      await c.read(p.notifier).acceptAgreementAsSender();
      expect(c.read(p).value!.currentStep, AcceptAgreementStep.payment);
      expect(c.read(p).value!.agreement?.id, deal.id);
    },
  );
  test(
    'failed payment initiation and verification recover without losing the agreement',
    () async {
      final p = paymentOrchestratorViewModelProvider(deal.id!);
      final c = ProviderContainer(
        overrides: [
          p.overrideWith(_Checkout.new),
          flutterwaveUseCaseProvider.overrideWith(_Payments.new),
        ],
      );
      addTearDown(c.dispose);
      final sub = c.listen(p, (_, _) {});
      addTearDown(sub.close);
      await c.read(p.future);
      final vm = c.read(p.notifier);
      await vm.payWithCard();
      expect(c.read(p).hasError, isTrue);
      vm.retryPayment();
      expect(c.read(p).value!.agreement, deal);
      await vm.verifyTransaction();
      expect(c.read(p).hasError, isTrue);
      vm.retryPayment();
      expect(
        c.read(p).value!.currentStep,
        PaymentOrchestratorStep.choosePaymentMethod,
      );
    },
  );
}

/// Back from Flutterwave's card page with a hosted payment still unconfirmed.
class _HostedCheckout extends PaymentOrchestratorViewModel {
  @override
  FutureOr<PaymentOrchestratorState> build(String id) => PaymentOrchestratorState(
        agreement: deal.copyWith(status: AgreementStatus.awaitingFunding),
        ongoingCharge: Charge(
          id: 'hosted_test-ref',
          agreementId: deal.id!,
          reference: 'test-ref',
          amount: deal.amount,
          currency: 'NGN',
          status: ChargeStatus.pending,
          action: const ChargeAction.none(),
        ),
      );
}

/// The webhook never comes: the deal is funded only once the server has been asked to check with Flutterwave.
class _FundedWhenChecked extends _Agreement {
  _FundedWhenChecked(this.tx);
  final _Transactions tx;
  @override
  Future<ResultDart<Agreement, DataFailure>> getAgreement(String id) async =>
      Success(deal.copyWith(status: tx.writes > 0 ? AgreementStatus.inProgress : AgreementStatus.awaitingFunding));
}

class _MissingTransactions extends _Transactions {
  @override
  Future<ResultDart<Option<Transaction>, DataFailure>>
  getTransactionByFlutterwaveId(String id) async =>
      const Success(Option.none());
}
