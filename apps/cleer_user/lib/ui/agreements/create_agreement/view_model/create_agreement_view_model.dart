import 'dart:async';

import 'package:cleer/domain/providers/v5/v5_providers.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:amplify_flutter/amplify_flutter.dart';
import 'package:cleer/domain/use_cases/agreement/agreement_use_case.dart';
import 'package:cleer_core/models/recipient_resolution/recipient_resolution.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer/ui/agreements/create_agreement/models/agreement_type.dart';
import 'package:cleer/ui/agreements/create_agreement/models/create_agreement_prefill.dart';
import 'package:cleer_api/cleer_api.dart' show growthRepositoryProvider;
import 'package:cleer/ui/agreements/create_agreement/state/create_agreement_state.dart';
import 'package:cleer/ui/agreements/item_identity/item_identity.dart';
import 'package:command_it/command_it.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'create_agreement_view_model.g.dart';

@riverpod
class CreateAgreementViewModel extends _$CreateAgreementViewModel {
  final _log = AmplifyLogger(tr.createagreementviewmodel);

  @override
  FutureOr<CreateAgreementState> build(AgreementType type) {
    resolveRecipientDetailsCommand =
        Command.createAsyncNoParam<RecipientResolution?>(
          _resolveRecipientDetails,
          errorFilter: const LocalErrorFilter(),
          initialValue: null,
        );
    return CreateAgreementState(
      type: type,
      formData: CreateAgreementFormData.empty(type),
    );
  }

  late Command<void, RecipientResolution?> resolveRecipientDetailsCommand;

  Future<RecipientResolution?> _resolveRecipientDetails() async {
    // A continuous loop inside the locked command!
    while (true) {
      final currentState = state.value;
      if (currentState == null) return null;
      final formData = currentState.formData;

      // 1. Capture the targets
      final targetAccountNumber = formData.recipientAccountNumber;
      final targetBankCode = formData.recipientBank?.code;

      if (targetBankCode == null || targetAccountNumber.length != 10) {
        return null; // Safety exit
      }

      if (formData.recipientResolution?.accountNumber == targetAccountNumber &&
          formData.recipientResolution?.bankCode == targetBankCode) {
        return formData.recipientResolution;
      }

      // ---------------------------------------------------------
      // THE NEW DEBOUNCE:
      // Wait 500ms BEFORE hitting the API. Because we are already inside
      // the command, the UI is already showing a beautiful loading spinner!
      await Future.delayed(const Duration(milliseconds: 500));

      // Check if the user typed something else while we were waiting
      final postDelayFormData = state.value?.formData;
      if (postDelayFormData?.recipientAccountNumber != targetAccountNumber ||
          postDelayFormData?.recipientBank?.code != targetBankCode) {
        _log.info(
          'Input changed during debounce delay. Looping to catch new input.',
        );
        continue;
      }
      // ---------------------------------------------------------

      // 2. Make the API Call
      final result = await ref
          .read(agreementUseCaseProvider.notifier)
          .resolveRecipientDetails(
            accountNumber: targetAccountNumber,
            bankCode: targetBankCode,
          );

      // 3. THE MAGIC CHECK: Did the user change the text field during the API call?
      final latestFormData = state.value?.formData;
      if (latestFormData?.recipientAccountNumber != targetAccountNumber ||
          latestFormData?.recipientBank?.code != targetBankCode) {
        _log.info('Input changed during API call. Silently looping.');
        continue;
      }

      // 4. It matches! Safely update the state and return to the UI.
      return await result.fold(
        (recipientResolution) {
          state = AsyncValue.data(
            state.value!.copyWith(
              formData: state.value!.formData.copyWith(
                recipientResolution: recipientResolution,
              ),
            ),
          );
          return recipientResolution;
        },
        (failure) {
          state = AsyncValue.data(
            state.value!.copyWith(
              formData: state.value!.formData.copyWith(
                recipientResolution: null,
              ),
            ),
          );
          throw failure;
        },
      );
    }
  }

  // Future<RecipientResolution?> _resolveRecipientDetails() async {
  //   final currentState = state.value;
  //   if (currentState == null) return null;
  //   final formData = state.value!.formData;
  //
  //   if (formData.recipientResolution?.accountNumber ==
  //           formData.recipientAccountNumber &&
  //       formData.recipientResolution?.bankCode ==
  //           formData.recipientBank?.code) {
  //     return formData.recipientResolution;
  //   }
  //
  //   state = AsyncValue.data(
  //     state.value!.copyWith(
  //       formData: formData.copyWith(recipientResolution: null),
  //     ),
  //   );
  //
  //   final result = await ref
  //       .read(agreementUseCaseProvider.notifier)
  //       .resolveRecipientDetails(
  //         accountNumber: formData.recipientAccountNumber,
  //         bankCode: formData.recipientBank!.code,
  //       );
  //
  //   return await result.fold(
  //     (recipientResolution) {
  //       state = AsyncValue.data(
  //         state.value!.copyWith(
  //           formData: state.value!.formData.copyWith(
  //             recipientResolution: recipientResolution,
  //           ),
  //         ),
  //       );
  //       return recipientResolution;
  //     },
  //     (failure) {
  //       state = AsyncValue.data(
  //         state.value!.copyWith(
  //           formData: state.value!.formData.copyWith(recipientResolution: null),
  //         ),
  //       );
  //       throw failure;
  //     },
  //   );
  // }

  /// Returns a message when the agreement could not be created.
  Future<String?> initiateAgreement() async {
    _log.info('Initiating agreement');
    final currentState = state.value;
    if (currentState == null) return null;
    String? error;
    final formData = currentState.formData;
    state = const AsyncValue.loading();
    state = await AsyncValue.guard(() async {
      final result = await ref
          .read(agreementUseCaseProvider.notifier)
          .initiateAgreement(formData);
      final created = result.getOrNull();
      if (created != null) await _saveItemIdentity(created, formData);

      return await result.fold(
        (agreement) {
          _log.info('Agreement initiated successfully');
          unawaited(_linkToRequest(agreement));
          return currentState.copyWith(
            agreement: agreement,
            // v7: nobody pays until both sides agree. Buyer-created agreements go to the seller first;
            // the buyer pays from Agreement details once the seller accepts (48h window).
            currentStep: CreateAgreementStep.agreementCreated,
          );
        },
        (failure) {
          _log.error('Error initiating agreement', failure);
          error = failureText(failure);
          return currentState.copyWith(agreement: null);
        },
      );
    });
    if (state.hasError) {
      error = failureText(state.error!);
      state = AsyncData(currentState);
    }
    return error;
  }

  void onFormChanged(CreateAgreementFormData formData) {
    if (state.hasValue) {
      _log.debug('Create Agreement form changed: $formData');
      if (state.value!.formData.recipientBank?.code !=
              formData.recipientBank?.code ||
          state.value!.formData.recipientAccountNumber !=
              formData.recipientAccountNumber) {
        state = AsyncValue.data(
          state.value!.copyWith(
            formData: formData.copyWith(recipientResolution: null),
          ),
        );
      } else {
        state = AsyncValue.data(state.value!.copyWith(formData: formData));
      }
    }
  }

  /// "Buying at home from abroad?" is the same Send funds flow with family or a friend in Nigeria set to receive and
  /// check the goods. The buyer can still change it on the details step.
  void presetForBuyerAbroad() {
    final current = state.value;
    if (current == null || current.buyerAbroad) return;
    state = AsyncValue.data(
      current.copyWith(
        buyerAbroad: true,
        formData: current.formData.copyWith(
          goodsDestination: current.formData.goodsDestination ?? GoodsDestination.familyOrFriendInNigeria,
        ),
      ),
    );
  }

  /// Set once when opened from Find a product ("They have it, set up payment") or Pay again; null otherwise.
  CreateAgreementPrefill? prefill;

  /// Fills in the item, the shop's number and "physical goods". The buyer still types the price and checks it all.
  void applyPrefill(CreateAgreementPrefill p) {
    final current = state.value;
    if (current == null || prefill != null) return;
    prefill = p;
    final repeat = p.cleanRepeat;
    state = AsyncValue.data(current.copyWith(
      formData: current.formData.copyWith(
        description: p.cleanItem ?? current.formData.description,
        invitedPhone: repeat != null ? '' : p.cleanPhone ?? current.formData.invitedPhone,
        payToBank: false,
        category: current.formData.category ?? AgreementCategory.physicalGoods,
        repeatOf: repeat?.id ?? '',
        repeatName: repeat?.name ?? '',
        repeatInitials: repeat?.initials ?? '',
      ),
    ));
  }

  /// "Someone else" on a Pay again deal: back to typing a number.
  void clearRepeat() {
    final current = state.value;
    if (current == null) return;
    state = AsyncValue.data(current.copyWith(formData: current.formData.copyWith(repeatOf: '', repeatName: '', repeatInitials: '')));
  }

  /// The seller's IMEI or VIN, saved on the new deal. Best effort: the deal is made either way, and the seller can
  /// add it from the deal page until it is paid.
  Future<void> _saveItemIdentity(Agreement agreement, CreateAgreementFormData form) async {
    final kind = formItemIdentityKind(form);
    if (kind == null || agreement.id == null || form.itemIdentity.trim().isEmpty || !formItemIdentityOk(form)) return;
    try {
      await sendItemIdentity(ref.read(itemIdentityCallProvider), agreement.id!, kind, form.itemIdentity, form.itemIdentity2);
    } catch (e) {
      _log.warn('Could not save the IMEI/VIN on the new deal: $e');
    }
  }

  /// Links the new deal to the buyer's request, so "not accepted yet" reminders follow it. Best effort: the deal
  /// itself is already made.
  Future<void> _linkToRequest(Agreement agreement) async {
    final p = prefill;
    if (p?.requestId == null || p?.shopKey == null || agreement.id == null) return;
    try {
      await runGrowth(ref.read(growthRepositoryProvider), 'productRequestShop', {'id': p!.requestId, 'shopKey': p.shopKey, 'agreementId': agreement.id});
    } catch (e) {
      _log.warn('Could not link the deal to the product request: $e');
    }
  }

  void updateAgreement(Agreement agreement) {
    if (state.value == null) return;
    state = AsyncValue.data(state.value!.copyWith(agreement: agreement));
  }

  void goTo(CreateAgreementStep step) {
    final createAgreementState = state.value;
    if (createAgreementState == null) return;

    state = AsyncValue.data(state.value!.copyWith(currentStep: step));
  }

  void moveToNextStep() {
    final createAgreementState = state.value;
    if (createAgreementState == null) return;

    final currentStep = createAgreementState.currentStep;
    final nextStep = CreateAgreementStep.values[currentStep.index + 1];
    state = AsyncValue.data(
      createAgreementState.copyWith(currentStep: nextStep),
    );
  }

  void moveStepBack() {
    final createAgreementState = state.value;
    if (createAgreementState == null) return;

    final currentStep = createAgreementState.currentStep;

    if (currentStep != CreateAgreementStep.setup) {
      final previousStep = CreateAgreementStep.values[currentStep.index - 1];
      state = AsyncValue.data(
        createAgreementState.copyWith(currentStep: previousStep),
      );
    }
  }
}
