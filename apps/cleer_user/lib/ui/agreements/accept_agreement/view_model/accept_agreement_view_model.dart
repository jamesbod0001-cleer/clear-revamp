import 'package:cleer/ui/agreements/accept_agreement/widgets/link_locked_view.dart' show linkBlockReasonFrom;
import 'package:cleer_api/cleer_api.dart' show deliveryRepositoryProvider;
import 'package:cleer/ui/storefront/widgets/buy_delivery_sheet.dart' show pendingCourierQuoteProvider, acceptCourierProvider;
import 'package:cleer/ui/delivery/widgets/delivery_notices.dart' show showAcceptDeliveryProblem;
import 'package:cleer/ui/kyc/widgets/limit_mid_screen.dart' show acceptOverLimitProvider;
import 'package:cleer_core/models/payout_destination/payout_destination.dart';
import 'package:cleer/ui/core/localization/tr.dart';
import 'package:amplify_flutter/amplify_flutter.dart';
import 'package:cleer/domain/use_cases/agreement/agreement_use_case.dart';
import 'package:cleer/domain/use_cases/auth/auth_use_case.dart';
import 'package:cleer/ui/auth/auth_state.dart';
import 'package:cleer/domain/use_cases/milestone/milestone_use_case.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer/ui/agreements/accept_agreement/state/accept_agreement_state.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:cleer/domain/providers/v7/cancel_providers.dart';
import 'package:cleer/domain/providers/v5/v5_providers.dart' show runPublic, runGrowth, failureText;
import 'package:cleer/domain/providers/agreement/agreement_provider.dart' show userOngoingAgreementsProvider, userCompletedAgreementsProvider;
import 'package:cleer_api/cleer_api.dart' show growthRepositoryProvider;

part 'accept_agreement_view_model.g.dart';

Duration? retryLogic(int retryCount, Object error) {
  if (error is UnknownDataFailure) {
    if (error.code == 'BackendException') {
      return null;
    }
  }

  if (retryCount >= 3) return null;
  return Duration(milliseconds: 200 * (1 << retryCount));
}

@Riverpod(retry: retryLogic)
class AcceptAgreementViewModel extends _$AcceptAgreementViewModel {
  final _log = AmplifyLogger(tr.acceptagreementviewmodel);

  AcceptAgreementState? _lastState;
  AcceptAgreementState get _current =>
      state.value ??
      _lastState ??
      (throw StateError('Agreement is not loaded'));

  @override
  FutureOr<AcceptAgreementState> build(String shortCode) async {
    // Reload when the viewer signs in or switches account: the server hides details from signed-out viewers,
    // and keeping that preview made a signed-in seller accept without seeing the amount or description.
    ref.watch(
      authUseCaseProvider.select(
        (auth) => auth.value?.currentUserAuthIdentity?.userId,
      ),
    );
    final agreementPreviewResult = await ref
        .read(agreementUseCaseProvider.notifier)
        .getAgreementPreview(shortCode);
    return agreementPreviewResult.fold(
      (agreementPreview) {
        return AcceptAgreementState(agreementPreview: agreementPreview);
      },
      (failure) {
        throw failure;
      },
    );
  }

  /// Texts a code to the number this deal was sent to. Returns the masked number, or throws the server's message.
  Future<String> sendUnlockCode() async {
    final r = await runPublic(ref.read(growthRepositoryProvider), 'linkOtpStart', {'shortCode': shortCode});
    return '${(r as Map)['sentTo'] ?? ''}';
  }

  /// Opens the invitee's view with the texted code. A wrong code throws and keeps the locked preview.
  Future<void> unlockWithCode(String code) async {
    final result = await ref.read(agreementUseCaseProvider.notifier).getAgreementPreview(shortCode, unlockCode: code);
    final preview = result.getOrThrow();
    state = AsyncData(_current.copyWith(agreementPreview: preview));
  }

  Future<Agreement> _joinAndGetAgreement() async {
    // What the seller settled about courier on the accept screen goes with the accept itself.
    final courier = ref.read(acceptCourierProvider(shortCode));
    final joinAgreementResult = await ref
        .read(agreementUseCaseProvider.notifier)
        .joinAgreement(shortCode, options: {
          if (courier?.confirmed == true) 'parcelConfirmed': true,
          if (courier?.offer != null) 'courier': Map.of(courier!.offer!)..remove('label'),
          // Edge-Limit-Mid: the seller chose to accept over their limit, with their payout held.
          if (ref.read(acceptOverLimitProvider(shortCode))) 'acceptOverLimit': true,
        });
    return joinAgreementResult.fold(
      (agreementId) async {
        _log.info('Successfully joined agreement: $agreementId');
        // A courier price the buyer picked before accepting is added now, so what they pay matches what they saw.
        final picked = ref.read(pendingCourierQuoteProvider(shortCode));
        if (picked?.quoteToken != null) {
          final added = await ref.read(deliveryRepositoryProvider).action(agreementId, 'selectQuote', {'quoteToken': picked!.quoteToken});
          // Not silently: the deal is accepted without delivery, so the buyer is told before they pay and how to add it.
          if (added.isError()) {
            _log.error('Courier price could not be added after accepting', added.exceptionOrNull());
            showAcceptDeliveryProblem(courierFailure: added.exceptionOrNull());
          }
          ref.read(pendingCourierQuoteProvider(shortCode).notifier).state = null;
        }
        // A corrected parcel weight re-prices the buyer's courier, which they see before paying.
        if (courier?.newWeightKg != null) {
          final repriced = await ref.read(deliveryRepositoryProvider).action(agreementId, 'confirmParcel', {'weightKg': courier!.newWeightKg});
          if (repriced.isError()) {
            _log.error('Parcel could not be corrected after accepting', repriced.exceptionOrNull());
            showAcceptDeliveryProblem(parcelFailure: repriced.exceptionOrNull());
          }
        }
        ref.read(acceptCourierProvider(shortCode).notifier).state = null;
        final agreementResult = await ref
            .read(agreementUseCaseProvider.notifier)
            .getAgreement(agreementId);
        if (agreementResult.isError()) {
          _log.error(
            'Error retrieving agreement',
            agreementResult.exceptionOrNull(),
          );
          throw agreementResult.exceptionOrNull()!;
        }
        final agreement = agreementResult.getOrNull()!;
        return agreement;
      },
      (failure) {
        _log.error('Error joining agreement', failure);
        throw failure;
      },
    );
  }

  /// A buyer's deal with their address on it: the seller is put on the deal first (nothing is accepted yet) so they
  /// can choose delivery. Returns the deal id to choose on, or null when delivery is already chosen.
  Future<String?> claimForDeliveryChoice({PayoutDestination? payout}) async {
    if (payout == null) throw const DataFailure.unknown(message: 'Choose your own payout bank before accepting.');
    final r = await acceptBuyerInvitation(ref, shortCode, payout, acceptOverLimit: ref.read(acceptOverLimitProvider(shortCode)));
    return r['chooseDelivery'] == true ? r['agreementId'] as String? : null;
  }

  /// A refused acceptance goes back to the form with the reason on it. Before, the whole page became "Try again",
  /// which only reloaded the same deal and gave no way to fix what was wrong. A link that is expired, used or
  /// locked stays a full page: there is nothing on the form to fix.
  void _backToFormOnRefusal() {
    final error = state.error, last = _lastState;
    if (!state.hasError || error == null || last == null || linkBlockReasonFrom(error) != null) return;
    _log.warn('Acceptance refused: $error');
    state = AsyncData(last.copyWith(problem: failureText(error)));
  }

  Future<void> acceptAgreementAsRecipient({PayoutDestination? payout}) async {
    if (state.isLoading) return;
    _lastState = _current.copyWith(problem: null);
    state = const AsyncValue.loading();
    state = await _accepting(() async {
      if (_current.agreementPreview.initiatorRole == InitiatorRole.sender &&
          _current.agreementPreview.status ==
              AgreementStatus.awaitingRecipient) {
        if (payout == null)
          throw const DataFailure.unknown(
            message: 'Choose your own payout bank before accepting.',
          );
        final accepted = await acceptBuyerInvitation(ref, shortCode, payout, acceptOverLimit: ref.read(acceptOverLimitProvider(shortCode)));
        if (accepted['accepted'] == true) {
          final result = await ref
              .read(agreementUseCaseProvider.notifier)
              .getAgreement(accepted['agreementId'] as String);
          return _current.copyWith(
            agreement: result.getOrThrow(),
            currentStep: AcceptAgreementStep.success,
          );
        }
      }
      var agreement = await _joinAndGetAgreement();
      // v7: buyer-created agreements are paid after the seller accepts. The server moves it to
      // AWAITING_FUNDING and gives the buyer 48h to pay. Older pay-first agreements keep the old path below.
      if (agreement.initiatorRole == InitiatorRole.sender &&
          agreement.status == AgreementStatus.awaitingRecipient) {
        final r = await acceptAsSeller(
          ref,
          agreement.id!,
          payoutAccountNumber: payout?.accountNumber,
          payoutBankCode: payout?.bankCode,
        );
        if (r['accepted'] == true) {
          final fresh = await ref
              .read(agreementUseCaseProvider.notifier)
              .getAgreement(agreement.id!);
          agreement =
              fresh.getOrNull() ??
              agreement.copyWith(status: AgreementStatus.awaitingFunding);
          return _current.copyWith(
            agreement: agreement,
            currentStep: AcceptAgreementStep.success,
          );
        }
      }
      if (agreement.initiatorRole == InitiatorRole.sender &&
          agreement.status == AgreementStatus.awaitingRecipient) {
        // Hit the 'Funded' state so the tracker picks it up
        _log.info('Transitioning to FUNDED for status tracker');
        final fundedAgreement = agreement.copyWith(status: .funded);
        final fundedResult = await ref
            .read(agreementUseCaseProvider.notifier)
            .updateAgreement(fundedAgreement);

        if (fundedResult.isError()) {
          _log.error(
            'Error updating agreement to funded',
            fundedResult.exceptionOrNull(),
          );
          throw fundedResult.exceptionOrNull()!;
        }

        // Immediately advance to 'In Progress'
        _log.info('Transitioning to IN_PROGRESS');

        // Initialize the delivery context if it's physical goods
        PhysicalDeliveryContext? initialDeliveryContext;
        if (agreement.category == .physicalGoods) {
          initialDeliveryContext = PhysicalDeliveryContext(
            status: PhysicalDeliveryContextStatus.awaitingPackaging,
          );
        }

        final inProgressAgreement = fundedResult.getOrNull()!.copyWith(
          status: .inProgress,
          physicalDeliveryContext: initialDeliveryContext,
        );
        final inProgressResult = await ref
            .read(agreementUseCaseProvider.notifier)
            .updateAgreement(inProgressAgreement);

        if (inProgressResult.isError()) {
          _log.error(
            'Error updating agreement to in progress',
            inProgressResult.exceptionOrNull(),
          );
          throw inProgressResult.exceptionOrNull()!;
        }

        // Activate the First Milestone
        if (inProgressAgreement.disbursementType ==
            DisbursementType.milestones) {
          _log.info('Activating first milestone');
          final milestonesResult = await ref
              .read(milestoneUseCaseProvider.notifier)
              .getMilestonesByAgreement(inProgressAgreement.id!);

          if (milestonesResult.isError()) {
            _log.error(
              'Error retrieving milestones',
              milestonesResult.exceptionOrNull(),
            );
            throw milestonesResult.exceptionOrNull()!;
          }

          final milestones = milestonesResult.getOrNull()!;
          final firstMilestone = milestones
              .where((m) => m.order == 0)
              .firstOrNull;

          if (firstMilestone == null) {
            throw DataFailure.unknown(message: tr.noMilestonesFound);
          }

          final updatedMilestone = firstMilestone.copyWith(status: .inProgress);
          final milestoneResult = await ref
              .read(milestoneUseCaseProvider.notifier)
              .updateMilestone(updatedMilestone);

          if (milestoneResult.isError()) {
            _log.error(
              'Error updating milestone to in progress',
              milestoneResult.exceptionOrNull(),
            );
            return throw milestoneResult.exceptionOrNull()!;
          }
        }
        // Success! Everything was tracked and advanced properly.
        return _current.copyWith(
          agreement: inProgressResult.getOrNull()!,
          currentStep: .success,
        );
      }
      throw DataFailure.unknown(message: tr.invalidAgreementStatus);
    });
  }

  Future<AsyncValue<AcceptAgreementState>> _accepting(Future<AcceptAgreementState> Function() run) async {
    final result = await AsyncValue.guard(run);
    state = result;
    _backToFormOnRefusal();
    return state;
  }

  Future<void> acceptAgreementAsSender() async {
    if (state.isLoading) return;
    _lastState = _current.copyWith(problem: null);
    state = const AsyncValue.loading();
    state = await _accepting(() async {
      final agreement = await _joinAndGetAgreement();
      // Delivery has to be settled before paying: the buyer adds their address, the seller picks the price. Until then
      // the deal page shows what is next instead of a payment that would be refused.
      final deliveryPending = agreement.needsDeliveryAddress || (agreement.hasDeliveryAddress && agreement.deliveryChoice == null);
      return _current.copyWith(
        agreement: agreement,
        currentStep: deliveryPending ? AcceptAgreementStep.success : AcceptAgreementStep.payment,
      );
    });
  }

  /// Pure function to evaluate if the current user is legally allowed to accept the agreement.
  /// Returns a String error message if they are not eligible, or null if they are.
  EligibilityErrorType? getEligibilityError(
    User? user,
    AgreementPreview? preview,
  ) {
    // If no user or preview, no errors. Guests can click buttons to trigger the login flow!
    if (user == null || preview == null) return null;

    // You cannot accept your own agreement
    if (preview.initiator?.id == user.id) {
      return EligibilityErrorType.cannotAcceptOwn;
    }

    // Logic if the initiator was the SENDER
    if (preview.initiatorRole == InitiatorRole.sender) {
      if (preview.status == AgreementStatus.awaitingRecipient) return null;
      if (preview.recipient != null) {
        return user.id == preview.recipient!.id
            ? null
            : EligibilityErrorType.notTheRecipient;
      } else if (preview.recipientAccountNumber == kPendingPayout) {
        return null; // Locked to the invited number on the server; the seller picks their bank.
      } else {
        return IdentityUtils.isNameMatch(
              userName: user.fullName,
              bankAccountName: preview.recipientAccountName ?? '',
            )
            ? null
            : EligibilityErrorType.nameMismatch;
      }
    }

    // Logic if the initiator was the RECIPIENT
    if (preview.initiatorRole == InitiatorRole.recipient) {
      if (preview.sender != null && preview.sender!.id != user.id) {
        return EligibilityErrorType.doesNotBelongToYou;
      }
    }
    return null;
  }

  /// The buyer who accepted a request pays from the success step when nothing else (delivery) is still open.
  void goToPayment() {
    final v = state.value;
    if (v?.agreement != null) state = AsyncData(v!.copyWith(currentStep: AcceptAgreementStep.payment));
  }

  void goToSuccessStep(Agreement updatedAgreement) {
    if (state.value != null) {
      state = AsyncValue.data(
        _current.copyWith(
          agreement: updatedAgreement,
          currentStep: AcceptAgreementStep.success,
        ),
      );
    }
  }

  /// Says no on the server without joining the deal: no account limit applies, the deal ends as declined and the
  /// person who sent it is told (with [reason] if given). Throws the server's refusal; the preview stays as it was.
  Future<void> declineAgreement({String? reason}) async {
    await runGrowth(ref.read(growthRepositoryProvider), 'declineInvitation', {
      'shortCode': shortCode,
      if (reason != null && reason.isNotEmpty) 'reason': reason,
    });
    ref.invalidate(userOngoingAgreementsProvider);
    ref.invalidate(userCompletedAgreementsProvider);
  }
}
