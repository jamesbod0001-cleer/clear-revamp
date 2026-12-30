import 'package:cleer/ui/core/localization/tr.dart';
import 'package:amplify_flutter/amplify_flutter.dart';
import 'package:cleer/domain/use_cases/agreement/agreement_use_case.dart';
import 'package:cleer/domain/use_cases/flutterwave/flutterwave_use_case.dart';
import 'package:cleer/domain/use_cases/transaction/transaction_use_case.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_core/models/payment_method/payment_method.dart';
import 'package:cleer_core/models/transaction/transaction_enums.dart';
import 'package:cleer/domain/providers/agreement/agreement_provider.dart';
import 'package:cleer/domain/providers/proposals/proposals_provider.dart' show feeOfferProvider;
import 'package:cleer/domain/providers/flutterwave/flutterwave_provider.dart';
import 'package:cleer/domain/providers/saved_cards/saved_cards_provider.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart' show failureText;
import 'package:cleer/ui/payment_orchestrator/state/payment_orchestrator_state.dart';
import 'package:collection/collection.dart';
import 'package:command_it/command_it.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'payment_orchestrator_view_model.g.dart';

@riverpod
class PaymentOrchestratorViewModel extends _$PaymentOrchestratorViewModel {
  final _log = AmplifyLogger(tr.paymentorchestratorviewmodel);

  PaymentOrchestratorState? _lastState;
  PaymentOrchestratorState get _current =>
      state.value ?? _lastState ?? (throw StateError('Payment is not loaded'));

  Future<void> _run(Future<PaymentOrchestratorState> Function() action) async {
    _lastState = _current;
    state = await AsyncValue.guard(action);
  }

  @override
  FutureOr<PaymentOrchestratorState> build(String agreementId) async {
    // Fee-2 proposal (off until switched on): a buyer's free deal is paid without the fee. The server makes the same
    // choice when the payment starts and refuses any other total, so this only keeps the screen and the charge in step.
    final offer = await ref.watch(feeOfferProvider(agreementId).future);
    final fetched = await _fetchAgreement(agreementId);
    final agreement = offer == null ? fetched : fetched.copyWith(feeWaived: true);
    // Preload without blocking bank/card checkout on saved-method availability.
    ref.listen(flutterwaveSavedPaymentMethodsProvider, (_, __) {});

    // Real-time Agreement Stream Listener
    ref.listen(agreementDetailsProvider(agreementId), (previous, next) {
      if (next.hasValue && next.value != null) {
        final updatedAgreement = offer == null ? next.value! : next.value!.copyWith(feeWaived: true);
        _log.info(
          '📡 Real-time agreement update received: ${updatedAgreement.status}',
        );
        if (state.hasValue && state.value != null) {
          state = AsyncData(_current.copyWith(agreement: updatedAgreement));
        }
      }
    });

    generateUSSDCode = Command.createAsync<Bank, String>(
      _generateUSSDCode,
      initialValue: '',
      errorFilter: const LocalErrorFilter(),
    );
    generateVirtualAccount = Command.createAsyncNoParamNoResult(
      _generateVirtualAccount,
      errorFilter: const LocalErrorFilter(),
    );
    return PaymentOrchestratorState(agreement: agreement);
  }

  Future<Agreement> _fetchAgreement(String agreementId) async {
    final agreementResult = await ref
        .read(agreementUseCaseProvider.notifier)
        .getAgreement(agreementId);
    if (agreementResult.isError()) {
      _log.error(
        'Error retrieving agreement',
        agreementResult.exceptionOrNull(),
      );
    }
    return agreementResult.getOrThrow();
  }

  late Command<Bank, String> generateUSSDCode;
  late Command<void, void> generateVirtualAccount;

  /// True once a check found no transfer on the account already shown. The same account stays on screen.
  bool get bankTransferNotSeenYet => _bankTransferNotSeenYet;
  bool _bankTransferNotSeenYet = false;

  Future<void> payWithOpay() async {
    if (state.isLoading) return;
    _lastState = _current;
    state = const AsyncValue.loading();
    await _run(() async {
      await ref.read(flutterwaveSavedPaymentMethodsProvider.future);
      final next = _current.copyWith(currentStep: .continueWithOpay);
      if (ref.read(hasOpayMethodProvider)) return next;
      final result = await ref.read(flutterwaveUseCaseProvider.notifier)
          .createPaymentMethod(CreatePaymentMethodParams.opay());
      result.getOrThrow();
      return next;
    });
  }

  Future<void> continueToOpay() async {
    _log.info('Attempting to continue to Opay');
    state = AsyncValue.data(
      _current.copyWith(currentStep: .securingYourPayment),
    );
    await _run(() async {
      _log.info('Getting Opay payment method');
      final savedMethods = await ref.read(
        flutterwaveSavedPaymentMethodsProvider.future,
      );

      final opayPaymentMethod = savedMethods.firstWhereOrNull(
        (m) => m.type == PaymentMethodType.opay,
      );

      if (opayPaymentMethod == null) {
        throw Exception("Opay payment method not found after creation.");
      }
      await _createCharge(opayPaymentMethod);
      return _current;
    });
  }

  Future<String> _generateUSSDCode(Bank bank) async {
    await _run(() async {
      if (_current.ongoingCharge != null) {
        _log.info('Cancelling previous ongoing transaction');
        await cancelTransaction(_current.ongoingCharge!.id);
        state = AsyncData(_current.copyWith(ongoingCharge: null));
      }
      await ref.read(flutterwaveSavedPaymentMethodsProvider.future);
      _log.info('Getting bank ussd payment method');
      final hasBankUSSD = ref.read(hasBankUSSDMethodProvider(bank.code));
      PaymentMethod? bankUSSDPaymentMethod;
      if (!hasBankUSSD) {
        final createPaymentMethodResult = await ref
            .read(flutterwaveUseCaseProvider.notifier)
            .createPaymentMethod(
              CreatePaymentMethodParams.ussd(accountBankCode: bank.code),
            );
        createPaymentMethodResult.fold(
          (paymentMethod) {
            bankUSSDPaymentMethod = paymentMethod;
            _log.info('Payment method created successfully');
          },
          (failure) {
            _log.error('Error creating payment method', failure);
            throw failure;
          },
        );
      } else {
        bankUSSDPaymentMethod = ref.read(bankUSSDMethodProvider(bank.code));
      }

      await _createCharge(bankUSSDPaymentMethod!);
      return _current;
    });
    if (state.hasError) throw state.error!;
    return _current.ongoingCharge!.action.mapOrNull(
          displayInstruction: (instruction) => instruction.note,
        ) ??
        '';
  }

  Future<void> _generateVirtualAccount() async {
    // A transfer may already be on its way to the account on screen: never swap it for a new one.
    final issued = (state.value ?? _lastState)?.ongoingVirtualAccount;
    if (issued != null && !issued.isExpired) return;
    await _run(() async {
      _log.info('Generating virtual account');
      final result = await ref
          .read(flutterwaveUseCaseProvider.notifier)
          .initiatePayWithBankTransfer(_current.agreement);

      if (result.isError()) {
        _log.error(
          'Error generating virtual account',
          result.exceptionOrNull(),
        );
        throw result.exceptionOrNull()!;
      }
      return _current.copyWith(ongoingVirtualAccount: result.getOrThrow());
    });
  }

  Future<void> _createCharge(PaymentMethod paymentMethod) async {
    final previous = _current;
    _lastState = previous;
    state = const AsyncValue.loading();
    final result = await ref
        .read(flutterwaveUseCaseProvider.notifier)
        .createCharge(
          agreement: previous.agreement,
          paymentMethod: paymentMethod,
        );
    final charge = result.getOrThrow();
    await _handleChargeAction(charge);
    if (state.hasError) throw state.error!;
  }

  Future<void> _handleChargeAction(Charge charge) async {
    state = AsyncData(_current.copyWith(ongoingCharge: charge));
    _log.info('Handling charge next action: ${charge.action}');

    await charge.action.when(
      none: () async {
        _log.info('No action required. Verifying transaction...');
        await verifyTransaction();
      },
      redirect: (String url) {
        _log.info('Redirecting to $url');
        state = AsyncData(
          _current.copyWith(currentStep: PaymentOrchestratorStep.authorizing),
        );
      },
      otp: () => throw StateError('Cards are entered on the hosted page'),
      pin: () => throw StateError('Cards are entered on the hosted page'),
      bankTransfer:
          (String accountNumber, String bankName, DateTime? expiry) {},
      qrCode: (String imageUrl) {},
      displayInstruction: (String note) {},
    );
  }

  Future<PaymentOrchestratorState> _verifyChargeTransaction() async {
    _log.info('Attempting to verify charge transaction');

    final chargeId = _current.ongoingCharge!.id;
    const maxRetries = 30;
    const retryDelay = Duration(seconds: 3);

    Charge? charge;
    Transaction? transaction;

    for (int i = 0; i < maxRetries; i++) {
      final chargeResult = await ref
          .read(flutterwaveUseCaseProvider.notifier)
          .getCharge(chargeId);

      if (chargeResult.isSuccess()) {
        charge = chargeResult.getOrThrow();

        final transactionResult = await ref
            .read(transactionUseCaseProvider.notifier)
            .getTransactionByFlutterwaveId(charge.id);

        final transactionOption = transactionResult.getOrNull();
        if (transactionOption != null && transactionOption.isSome()) {
          transaction = transactionOption.toNullable()!;

          if (transaction.isTerminal) {
            _log.info(
              'Transaction already in terminal state: ${transaction.status.name}',
            );

            if (transaction.status == TransactionStatus.successful) {
              final updatedAgreement = await _fetchAgreement(
                _current.agreement.id!,
              );
              return _current.copyWith(agreement: updatedAgreement);
            } else {
              return _current.copyWith(
                currentStep: PaymentOrchestratorStep.paymentNotSecured,
              );
            }
          }
        }

        if (charge.status != ChargeStatus.pending) {
          _log.info('Charge status resolved to: ${charge.status.name}');
          break;
        }
      }

      if (i < maxRetries - 1) {
        _log.info(
          'Charge is pending. Retrying in 3s... (Attempt ${i + 1}/$maxRetries)',
        );
        await Future.delayed(retryDelay);
      }
    }

    if (charge == null || transaction == null) {
      throw Exception("Transaction record or charge details missing");
    }

    switch (charge.status) {
      case ChargeStatus.succeeded:
        if (charge.amount < transaction.amount) {
          _log.error(
            'Amount mismatch - expected: ${transaction.amount}, got: ${charge.amount}',
          );
          throw Exception("Amount mismatch");
        }

        await ref
            .read(transactionUseCaseProvider.notifier)
            .updateTransaction(
              transaction.copyWith(status: TransactionStatus.successful),
            )
            .then((r) => r.getOrThrow());

        final updatedAgreement = await ref
            .read(agreementUseCaseProvider.notifier)
            .processFundingSuccess(charge.agreementId)
            .then((r) => r.getOrThrow());

        return _current.copyWith(agreement: updatedAgreement);

      case ChargeStatus.pending:
        _log.info('Charge remains pending after retries.');
        return _current.copyWith(
          currentStep: PaymentOrchestratorStep.waitingForConfirmation,
        );

      case ChargeStatus.failed:
        _log.warn('Transaction failed at processor');
        await ref
            .read(transactionUseCaseProvider.notifier)
            .updateTransaction(
              transaction.copyWith(status: TransactionStatus.failed),
            )
            .then((r) => r.getOrThrow());
        return _current.copyWith(
          currentStep: PaymentOrchestratorStep.paymentNotSecured,
        );

      case ChargeStatus.voided:
        _log.warn('Transaction voided or cancelled');
        await ref
            .read(transactionUseCaseProvider.notifier)
            .updateTransaction(
              transaction.copyWith(status: TransactionStatus.cancelled),
            )
            .then((r) => r.getOrThrow());
        return _current.copyWith(
          currentStep: PaymentOrchestratorStep.paymentNotSecured,
        );

      case ChargeStatus.unknown:
        _log.error('Unknown charge status received');
        throw Exception("Received unknown transaction status from provider");
    }
  }

  Future<PaymentOrchestratorState> _verifyVirtualAccountTransaction() async {
    _log.info('Attempting to verify virtual account transaction');

    final virtualAccountId = _current.ongoingVirtualAccount!.id;
    final transactionOption =
        (await ref
                .read(transactionUseCaseProvider.notifier)
                .getTransactionByFlutterwaveId(virtualAccountId))
            .getOrThrow();

    if (transactionOption.isNone()) {
      // The callback may already have replaced van_ with the actual chg_ ID.
      final latest = await _fetchAgreement(_current.agreement.id!);
      if (latest.status != AgreementStatus.awaitingFunding) {
        return _current.copyWith(agreement: latest);
      }
      return _current.copyWith(
        currentStep: PaymentOrchestratorStep.waitingForConfirmation,
      );
    }
    final transaction = transactionOption.toNullable()!;

    if (transaction.isTerminal) {
      _log.info(
        'Bank transfer transaction already in terminal state: ${transaction.status.name}',
      );
      if (transaction.status == TransactionStatus.successful) {
        final updatedAgreement = await _fetchAgreement(_current.agreement.id!);
        return _current.copyWith(agreement: updatedAgreement);
      } else {
        return _current.copyWith(
          currentStep: PaymentOrchestratorStep.paymentNotSecured,
        );
      }
    }

    const maxRetries = 30;
    const retryDelay = Duration(seconds: 3);

    Charge? charge;

    for (int i = 0; i < maxRetries; i++) {
      final listChargesResult = await ref
          .read(flutterwaveUseCaseProvider.notifier)
          .listCharges(ListChargesParams(virtualAccountId: virtualAccountId));

      if (listChargesResult.isSuccess()) {
        final charges = listChargesResult.getOrThrow();
        if (charges.isNotEmpty) {
          final matching = charges.where(
            (c) =>
                c.reference == _current.ongoingVirtualAccount!.reference &&
                c.currency == _current.agreement.currency,
          );
          charge =
              matching.firstWhereOrNull(
                (c) =>
                    c.status == ChargeStatus.succeeded &&
                    c.amount >= transaction.amount,
              ) ??
              matching.firstOrNull;
          if (charge != null && charge.status != ChargeStatus.pending) {
            _log.info(
              'Bank transfer charge detected with status: ${charge.status.name}',
            );
            break;
          }
        }
      }

      if (i < maxRetries - 1) {
        _log.info(
          'Bank transfer charge not detected yet. Retrying in 3s... (Attempt ${i + 1}/$maxRetries)',
        );
        await Future.delayed(retryDelay);
      }
    }

    if (charge == null) {
      _log.info('No incoming transfer charges found after retries.');
      _bankTransferNotSeenYet = true;
      return _current.copyWith(
        currentStep: PaymentOrchestratorStep.payWithBankTransfer,
      );
    }

    // A polling deadline is not a provider failure. Preserve the pending record
    // so a later verified callback can settle it without a misleading retry.
    if (charge.status == ChargeStatus.pending ||
        charge.status == ChargeStatus.unknown ||
        (charge.status == ChargeStatus.succeeded &&
            charge.amount < transaction.amount)) {
      return _current.copyWith(
        currentStep: PaymentOrchestratorStep.waitingForConfirmation,
      );
    }

    if (charge.status == ChargeStatus.succeeded &&
        charge.amount >= transaction.amount) {
      // Update transaction status to successful and replace the Virtual Account ID (van_...)
      // with the actual Flutterwave Charge ID (chg_...) required for refunds.
      await ref
          .read(transactionUseCaseProvider.notifier)
          .updateTransaction(
            transaction.copyWith(
              status: TransactionStatus.successful,
              flutterwaveId: charge.id,
            ),
          )
          .then((r) => r.getOrThrow());

      final updatedAgreement = await ref
          .read(agreementUseCaseProvider.notifier)
          .processFundingSuccess(_current.agreement.id!)
          .then((r) => r.getOrThrow());

      return _current.copyWith(agreement: updatedAgreement);
    }

    _log.warn('Bank transfer failed or underpaid. Marking transaction failed.');

    await ref
        .read(transactionUseCaseProvider.notifier)
        .updateTransaction(
          transaction.copyWith(status: TransactionStatus.failed),
        )
        .then((r) => r.getOrThrow());

    return _current.copyWith(
      currentStep: PaymentOrchestratorStep.paymentNotSecured,
    );
  }

  /// Why the saved card just tried can't be used, shown above the payment choices. Null when there is nothing to say.
  String? get savedCardNotice => _savedCardNotice;
  String? _savedCardNotice;

  /// Card details are only ever entered on Flutterwave's page. The server sets the amount and creates the record.
  /// [saveCard]: keep this card for next time, once Flutterwave has verified the payment.
  Future<void> payWithCard({bool foreignCard = false, bool saveCard = false}) async {
    _savedCardNotice = null;
    state = AsyncData(_current.copyWith(currentStep: .securingYourPayment));
    final reviewed = _current.agreement.breakdown.buyerTotal + (foreignCard ? foreignCardExtra(_current.agreement.amount) : 0);
    await _run(() async {
      final charge = await ref
          .read(flutterwaveUseCaseProvider.notifier)
          .startHostedCheckout(_current.agreement, expectedTotal: (reviewed * 100).roundToDouble() / 100, foreignCard: foreignCard, saveCard: saveCard && !foreignCard)
          .then((r) => r.getOrThrow());
      return _current.copyWith(
        ongoingCharge: charge,
        currentStep: PaymentOrchestratorStep.authorizing,
      );
    });
  }

  /// Pays with a card saved before. The server charges it and only the payment check marks the deal paid, so this
  /// waits for the deal like the hosted page does. A card that is declined or needs the bank's OTP sends the buyer
  /// back to the choices with a plain note, to use a new card.
  Future<void> payWithSavedCard(SavedCard card) async {
    _savedCardNotice = null;
    final agreement = _current.agreement;
    final reviewed = (agreement.breakdown.buyerTotal * 100).roundToDouble() / 100;
    state = AsyncData(_current.copyWith(currentStep: .securingYourPayment));
    SavedCardCharge result;
    try {
      result = await ref.read(savedCardsApiProvider).pay(agreementId: agreement.id!, cardId: card.id, expectedTotal: reviewed);
    } catch (e) {
      _log.warn('Saved card refused');
      _savedCardNotice = failureText(e);
      ref.invalidate(savedCardsProvider);
      state = AsyncData(_current.copyWith(currentStep: .choosePaymentMethod));
      return;
    }
    if (result.useNewCard) {
      _savedCardNotice = result.message ?? tr.savedCardUseNew;
      state = AsyncData(_current.copyWith(currentStep: .choosePaymentMethod));
      return;
    }
    state = AsyncData(_current.copyWith(
      ongoingCharge: Charge(id: result.id!, agreementId: agreement.id!, reference: result.reference ?? '', amount: result.amount ?? reviewed,
          currency: agreement.currency, status: ChargeStatus.pending, action: const ChargeAction.none()),
    ));
    await verifyTransaction();
  }

  /// The webhook settles a hosted or saved-card payment. The redirect only tells us when to start looking. If the
  /// webhook is lost, the server's payment check asks Flutterwave itself, so we ask for it now and every 15 seconds.
  Future<PaymentOrchestratorState> _verifyHostedCheckout() async {
    final id = _current.agreement.id!;
    final chargeId = _current.ongoingCharge!.id;
    for (var i = 0; i < 20; i++) {
      final agreement = await _fetchAgreement(id);
      if (agreement.status != AgreementStatus.awaitingFunding) {
        return _current.copyWith(agreement: agreement);
      }
      if (i % 5 == 0) await _askServerToCheck(chargeId);
      await Future.delayed(const Duration(seconds: 3));
    }
    return _current.copyWith(
      currentStep: PaymentOrchestratorStep.waitingForConfirmation,
    );
  }

  /// Asks the server to check this payment with Flutterwave (clientWrite updateTransaction runs refreshCollection).
  /// Nothing the app sends is taken as proof of payment: only Flutterwave's answer settles it. A failed ask is
  /// ignored; the next one, the webhook or the regular server check still settles it.
  Future<void> _askServerToCheck(String flutterwaveId) async {
    try {
      final transactions = ref.read(transactionUseCaseProvider.notifier);
      final found = (await transactions.getTransactionByFlutterwaveId(flutterwaveId)).getOrNull()?.toNullable();
      if (found == null) return;
      await transactions.updateTransaction(found);
    } catch (e) {
      _log.warn('Payment check not answered: $e');
    }
  }

  Future<void> verifyTransaction() async {
    final keepAliveLink = ref.keepAlive();
    try {
      state = AsyncValue.data(
        _current.copyWith(currentStep: .waitingForConfirmation),
      );
      _lastState = _current;
      state = const AsyncValue.loading();
      await _run(() async {
        final charge = _current.ongoingCharge;
        if (charge != null && charge.id.startsWith('hosted_')) {
          return await _verifyHostedCheckout();
        } else if (charge != null) {
          return await _verifyChargeTransaction();
        } else if (_current.ongoingVirtualAccount != null) {
          return await _verifyVirtualAccountTransaction();
        } else {
          _log.error('No ongoing transaction');
          throw Exception("No ongoing transaction");
        }
      });
    } finally {
      keepAliveLink.close();
    }
  }

  Future<void> _cleanupActivePayments(
    PaymentOrchestratorState stateToUse,
  ) async {
    final charge = stateToUse.ongoingCharge;
    final virtualAccount = stateToUse.ongoingVirtualAccount;
    final currentStep = stateToUse.currentStep;

    // Kill USSD/Card Charge
    if (charge != null && currentStep == PaymentOrchestratorStep.payWithUSSD) {
      await cancelTransaction(charge.id);
    }

    // Kill Bank Transfer
    if (virtualAccount != null &&
        currentStep == PaymentOrchestratorStep.payWithBankTransfer) {
      await cancelTransaction(virtualAccount.id);
    }
  }

  Future<void> handleRejectionFromPaymentFlow() async {
    if (_current.currentStep != PaymentOrchestratorStep.paymentNotSecured) {
      final activePayment = _current;
      await _cleanupActivePayments(activePayment);
      state = AsyncData(
        activePayment.copyWith(currentStep: .paymentNotSecured),
      );
    }
    _lastState = _current;
    state = const AsyncValue.loading();
    await _run(() async {
      _log.info('Cancelling agreement');
      if (_current.agreement.initiatorRole == .sender) {
        _log.info('Initiator is sender, cancelling agreement');
        final result = await ref
            .read(agreementUseCaseProvider.notifier)
            .updateAgreement(_current.agreement.copyWith(status: .cancelled));
        return result.fold(
          (updatedAgreement) {
            return _current.copyWith(agreement: updatedAgreement);
          },
          (failure) {
            throw failure;
          },
        );
      } else {
        _log.info('Initiator is recipient, declining (rejecting) agreement');
        final result = await ref
            .read(agreementUseCaseProvider.notifier)
            .updateAgreement(_current.agreement.copyWith(status: .rejected));
        return result.fold(
          (updatedAgreement) {
            return _current.copyWith(agreement: updatedAgreement);
          },
          (failure) {
            throw failure;
          },
        );
      }
    });
  }

  Future<void> changePaymentMethod() async {
    final oldState = _current;
    _bankTransferNotSeenYet = false;
    state = AsyncData(
      _current.copyWith(
        currentStep: .choosePaymentMethod,
        ongoingCharge: null,
        ongoingVirtualAccount: null,
        selectedUSSDBank: null,
      ),
    );
    _log.info('Attempting to change payment method');
    await _cleanupActivePayments(oldState);
  }

  void retryPayment() async {
    _bankTransferNotSeenYet = false;
    state = AsyncData(
      _current.copyWith(
        currentStep: .choosePaymentMethod,
        ongoingCharge: null,
        ongoingVirtualAccount: null,
        selectedUSSDBank: null,
      ),
    );
  }

  void selectUSSDBank(Bank bank) {
    if (state.hasValue && state.value != null) {
      state = AsyncData(_current.copyWith(selectedUSSDBank: bank));
    }
    generateUSSDCode.clearErrors();
    generateUSSDCode.runAsync(bank);
  }

  Future<void> cancelTransaction(String flutterwaveId) async {
    _log.info('Cancelling transaction');
    final transactionResult = await ref
        .read(transactionUseCaseProvider.notifier)
        .getTransactionByFlutterwaveId(flutterwaveId);
    final transactionOption = transactionResult.getOrThrow();

    if (transactionOption.isNone()) {
      throw Exception("Transaction record missing");
    }
    final transaction = transactionOption.toNullable()!;
    await ref
        .read(transactionUseCaseProvider.notifier)
        .updateTransaction(transaction.copyWith(status: .cancelled))
        .then((r) => r.getOrThrow());
  }

  void goTo(PaymentOrchestratorStep step) {
    state = AsyncData(_current.copyWith(currentStep: step));
  }
}


/// What a card issued outside Nigeria costs above the normal payment fee; the buyer pays it. Mirrors the server
/// (RULES.fees.internationalCardRate − gatewayFeeFor in amplify/functions/shared/rules.ts).
double foreignCardExtra(double amount) {
  final normal = CleerRules.feeFor(amount);
  final extra = amount * CleerRules.internationalCardRate - normal;
  return extra <= 0 ? 0 : (extra * 100).roundToDouble() / 100;
}
