import 'package:cleer/domain/providers/api/live_sync_provider.dart' show dealTouched;
import 'package:cleer/ui/storefront/widgets/buy_delivery_sheet.dart' show createCourierProvider;
import 'package:cleer_api/cleer_api.dart' show growthRepositoryProvider;
import 'package:cleer/domain/providers/v5/v5_providers.dart' show runGrowth;
import 'package:amplify_flutter/amplify_flutter.dart' hide SignedOutException;
import 'package:cleer/domain/providers/user/user_provider.dart';
import 'package:cleer/ui/agreements/create_agreement/state/create_agreement_state.dart';
import 'package:cleer_api/cleer_api.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_core/models/recipient_resolution/recipient_resolution.dart';
import 'package:cleer_core/utils/short_code_generator.dart';
import 'package:result_dart/result_dart.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:uuid/uuid.dart';
import 'package:cleer/ui/core/localization/tr.dart';

part 'agreement_use_case.g.dart';

/// How long the id of one create attempt is sent again with the same form. Long enough to retry after a timeout,
/// short enough that the same details entered later are a new agreement.
const createAttemptLifetime = Duration(minutes: 5);

/// Whether the same id should go with the next send of the same form. It is kept only while the first send may
/// still have reached the server (a timeout, no network, or the server saying it is still creating it). Once the
/// server has answered with a refusal, nothing was created under that id and the next try starts clean.
bool keepsCreateAttempt(DataFailure failure) {
  if (failure is! UnknownDataFailure) return true;
  final code = failure.code;
  if (code == null || code == 'CREATE_IN_PROGRESS') return true;
  return !RegExp(r'^[A-Z][A-Z0-9_]+$').hasMatch(code);
}

@Riverpod(keepAlive: true)
class AgreementUseCase extends _$AgreementUseCase {
  late final AgreementRepository _agreementRepository;
  late final FlutterwaveRepository _flutterwaveRepository;
  late final PayoutDestinationRepository _payoutDestinationRepository;
  late final MilestoneRepository _milestoneRepository;

  final _log = AmplifyLogger("AgreementUseCase");
  ({String form, String id, DateTime at})? _createAttempt;

  @override
  void build() {
    _agreementRepository = ref.watch(agreementRepositoryProvider);
    _flutterwaveRepository = ref.watch(flutterwaveRepositoryProvider);
    _payoutDestinationRepository = ref.watch(
      payoutDestinationRepositoryProvider,
    );
    _milestoneRepository = ref.watch(milestoneRepositoryProvider);
    return;
  }

  Future<ResultDart<Agreement, DataFailure>> updateAgreement(
    Agreement agreement,
  ) async {
    _log.info('Attempting to get user');
    final user = ref.read(userProfileProvider).value;
    if (user == null) {
      _log.error('User state is missing');
      return Failure(DataFailure.notFound());
    }

    _log.info('Updating agreement: $agreement');
    final result = await _agreementRepository.updateAgreement(
      agreement,
      currentUserId: user.id,
    );
    result.fold(
      (agreement) {
        _log.info('Agreement updated: $agreement');
        final id = agreement.id;
        if (id != null) dealTouched(id);
      },
      (failure) {
        _log.error('Error updating agreement', failure);
        throw failure;
      },
    );
    return result;
  }

  Future<ResultDart<RecipientResolution, Object>> resolveRecipientDetails({
    required String accountNumber,
    required String bankCode,
  }) async {
    _log.info('Attempting to get user');
    final user = ref.read(userProfileProvider).value;
    if (user == null) {
      _log.error('User state is missing');
      return Failure(DataFailure.notFound());
    }

    _log.info('Attempting to resolve recipient details');

    final resolveAccountResult = await _flutterwaveRepository.resolveAccount(
      ResolveAccountParams(bankCode: bankCode, accountNumber: accountNumber),
    );

    return await resolveAccountResult.fold(
      (resolvedName) async {
        _log.info('Successfully resolved name via API: $resolvedName');

        /// TODO: Here I will check if this account belongs to the user

        final fullName = "${user.firstName} ${user.lastName}";

        final isMatch = IdentityUtils.isNameMatch(
          userName: fullName,
          bankAccountName: resolvedName,
        );

        if (isMatch) {
          _log.warn("You can't send money to yourself");
          // Throw a custom failure that Cleer can catch and show in the UI
          throw DataFailure.selfTransferFailure(accountName: resolvedName);
        }

        final existingPayoutResult = await _payoutDestinationRepository
            .getPayoutDestination(
              GetPayoutDestinationParams(
                accountNumber: accountNumber,
                bankCode: bankCode,
              ),
            );

        Map<String, dynamic> trust = const {};
        try {
          final data = await runGrowth(ref.read(growthRepositoryProvider), 'recipientTrust', {'accountNumber': accountNumber, 'bankCode': bankCode});
          trust = Map<String, dynamic>.from(data as Map);
        } catch (_) { /* An unavailable score must stay unknown, never become a perfect score. */ }
        final score = trust['trustScore'];
        final trustScore = score is int && score >= 0 && score <= 100 ? score : null;
        final joinedAt = DateTime.tryParse(trust['joinedAt'] as String? ?? '');
        return existingPayoutResult.fold(
          (option) {
            return option.fold(
              () {
                _log.info(
                  'User not found on Cleer. Proceeding as new recipient.',
                );
                return Success(
                  RecipientResolution(
                    accountName: resolvedName, // Use name from Flutterwave
                    accountNumber: accountNumber,
                    bankCode: bankCode,
                    isRegisteredUser: trust['registered'] == true,
                    trustScore: trustScore, recipientJoinedAt: joinedAt,
                  ),
                );
              },
              (payout) {
                _log.info(payout.toString());
                if (payout.user != null) {
                  _log.info('User found on Cleer: ${payout.user!.firstName}');
                  if (payout.user!.id == user.id) {
                    _log.warn('User is the same as the initiator');
                    _log.warn("You can't send money to yourself");
                    // Throw a custom failure that Cleer can catch and show in the UI
                    throw DataFailure.selfTransferFailure(
                      accountName: payout.accountName,
                    );
                  }
                } else {
                  _log.info('User not found on Cleer');

                  /// TODO: Maybe we can add a suspicious tag here, for this
                  _log.info(
                    'Payout destination exists for user, resolved name is: ${payout.accountName}',
                  );
                }
                return Success(
                  RecipientResolution(
                    accountName: payout.accountName,
                    accountNumber: payout.accountNumber,
                    bankCode: payout.bankCode,
                    recipient: payout.user, // Link to existing User object
                    isRegisteredUser: payout.user != null || trust['registered'] == true,
                    payoutDestination: payout,
                    trustScore: trustScore,
                    recipientJoinedAt: joinedAt,
                  ),
                );
              },
            );
          },
          (failure) {
            _log.error('Database error checking payout destination', failure);
            return Failure(failure);
          },
        );
      },
      (failure) {
        _log.error('Flutterwave resolve failed', failure);
        return Failure(failure);
      },
    );
  }

  /// [orderTerms]: a seller's deposit or staged-job terms (config/order_terms.dart). The server keeps them only when
  /// they match the stages.
  Future<ResultDart<Agreement, DataFailure>> initiateAgreement(
    CreateAgreementFormData formData, {
    Map<String, dynamic>? orderTerms,
  }) async {
    _log.info('Initiating agreement...');

    _log.info('Attempting to get user/initiator');
    final initiator = ref.read(userProfileProvider).value;
    if (initiator == null) {
      _log.error('User state is missing during update');
      return Failure(DataFailure.notFound());
    }

    // A lock number we cannot read must stop the create: dropping it would leave the link open to anyone.
    if (formData.invitedPhone.trim().isNotEmpty && lockPhoneE164(formData.invitedPhone) == null) {
      return Failure(DataFailure.unknown(code: 'INVALID_INVITED_PHONE', message: tr.lockPhoneInvalid));
    }

    PayoutDestination? payoutDestination;

    if (formData.initiatorRole == .sender && !formData.payToBank) {
      // Sent to a phone number: the seller sets their own bank when accepting.
      payoutDestination = const PayoutDestination(accountNumber: kPendingPayout, bankCode: kPendingPayout, bankName: '', accountName: '');
    } else if (formData.initiatorRole == .sender) {
      _log.info('Initiator is sender');
      if (formData.recipientResolution!.payoutDestination != null) {
        _log.info('Using existing payout destination');
        payoutDestination = formData.recipientResolution!.payoutDestination!;
      } else {
        _log.info('Creating new payout destination');
        final recipientResolution = formData.recipientResolution!;

        final payoutDestinationResult = await _payoutDestinationRepository
            .createPayoutDestination(
              PayoutDestination(
                accountNumber: recipientResolution.accountNumber,
                bankCode: recipientResolution.bankCode,
                bankName: formData.recipientBank!.name,
                accountName: recipientResolution.accountName,
              ),
            );
        if (payoutDestinationResult.isError()) {
          final failure = payoutDestinationResult.exceptionOrNull();
          _log.error('Error creating payout destination', failure);
          return Failure(failure!);
        }
        _log.info('Successfully created payout destination');
        payoutDestination = payoutDestinationResult.getOrThrow();
      }
    } else {
      _log.info('Initiator is recipient');
      payoutDestination = formData.payoutDestination;
    }

    User? sender = formData.initiatorRole == .sender ? initiator : null;
    User? recipient = formData.initiatorRole == .recipient
        ? initiator
        : payoutDestination?.user;

    // The same form sent again (after a timeout, say) carries the same id, so the server cannot create it twice.
    final chosenCourier = ref.read(createCourierProvider);
    final attempt = '$formData|${chosenCourier?.quote?.quoteToken}|${chosenCourier?.offer}';
    final startedAt = DateTime.now();
    if (_createAttempt?.form != attempt || startedAt.difference(_createAttempt!.at) > createAttemptLifetime) {
      _createAttempt = (form: attempt, id: const Uuid().v4(), at: startedAt);
    }
    Agreement agreement = Agreement(
      id: _createAttempt!.id,
      shortCode: ShortCodeGenerator.generate(),
      amount: double.parse(formData.amount),
      currency: 'NGN',
      disbursementType: formData.disbursementType!,
      category: formData.category!,
      expectedReleaseDate: formData.disbursementType == .milestones
          ? null
          : formData.releaseDate,
      description: formData.description,
      payoutDestination: payoutDestination,
      initiatorRole: formData.initiatorRole,
      status: .draft,
      initiator: initiator,
      sender: sender,
      recipient: recipient,
      participants: [
        if (sender != null) sender.id,
        if (recipient != null) recipient.id,
      ],
      lastUpdatedBy: initiator.id,
    );
    _log.info('Creating and publishing agreement');
    // One server call creates the draft, saves options and milestones, and publishes it with the same rules as
    // the separate calls. It replaced ~6 sequential round trips (about 6.5 s on mobile data).
    final invited = lockPhoneE164(formData.invitedPhone);
    // Courier details chosen on the review step go on in the same server call that creates the deal.
    final courier = ref.read(createCourierProvider);
    final result = await _agreementRepository.createAndPublishAgreement(
      agreement,
      options: {
        'isPerishable': formData.isPerishable,
        'feeBearer': formData.feeBearer,
        'invitedPhone': ?invited,
        // Pay again: the server sends it to the seller of this finished deal (functions/shared/pay-again.ts).
        if (formData.repeatOf.isNotEmpty) 'repeatOf': formData.repeatOf,
        ...destinationOptions(formData),
        'orderTerms': ?orderTerms,
        if (courier?.quote?.quoteToken != null) 'quoteToken': courier!.quote!.quoteToken,
        if (courier?.offer != null) 'courier': Map.of(courier!.offer!)..remove('label'),
      },
      milestones: formData.disbursementType == .milestones
          ? [for (final m in formData.milestones!) (name: m.name, amount: m.amount, releaseDate: m.releaseDate!)]
          : const [],
    );
    final failure = result.exceptionOrNull();
    if (failure != null) {
      _log.error('Error creating agreement', failure);
      if (!keepsCreateAttempt(failure)) _createAttempt = null;
      // The courier price ran out or no longer fits the deal: drop it, so the review step asks for prices again.
      if (failure is UnknownDataFailure && const {'QUOTE_EXPIRED', 'QUOTE_INVALID'}.contains(failure.code)) {
        ref.read(createCourierProvider.notifier).state = null;
      }
    }
    if (result.isSuccess()) {
      _createAttempt = null;
      ref.read(createCourierProvider.notifier).state = null;
      // The new deal joins the home and deals lists now, not when the server's push arrives.
      dealTouched(result.getOrNull()?.id ?? '');
    }
    return result;
  }

  Future<ResultDart<Agreement, DataFailure>> getAgreement(String id) async {
    _log.info('Attempting to get agreement');
    final result = await _agreementRepository.getAgreement(id);
    result.fold(
      (agreement) {
        _log.info('Successfully retrieved agreement');
      },
      (failure) {
        _log.error('Error retrieving agreement', failure);
        return Failure(failure);
      },
    );
    return result;
  }

  /// After a payment goes through. Everything open about the deal (its page, the home lists, money on its way)
  /// reads again at once, whichever of the steps below ran.
  Future<ResultDart<Agreement, DataFailure>> processFundingSuccess(String id) async {
    final result = await _processFundingSuccess(id);
    if (result.isSuccess()) dealTouched(id);
    return result;
  }

  Future<ResultDart<Agreement, DataFailure>> _processFundingSuccess(
    String id,
  ) async {
    _log.info('Attempting to get user');
    final user = ref.read(userProfileProvider).value;
    if (user == null) {
      _log.error('User state is missing');
      return Failure(DataFailure.notFound());
    }

    _log.info('Attempting to process funding success');
    final agreementResult = await _agreementRepository.getAgreement(id);
    if (agreementResult.isError()) {
      _log.error(
        'Error retrieving agreement',
        agreementResult.exceptionOrNull(),
      );
      return Failure(agreementResult.exceptionOrNull()!);
    }

    final agreement = agreementResult.getOrNull()!;

    // IDEMPOTENCY CHECK: Did the webhook already do this? Or is the agreement already in a terminal state?
    if ([
      AgreementStatus.awaitingRecipient,
      AgreementStatus.funded,
      AgreementStatus.inProgress,
      AgreementStatus.cancelled,
      AgreementStatus.rejected,
    ].contains(agreement.status)) {
      _log.info('Agreement already advanced by webhook. Returning success.');
      return Success(agreement);
    }

    // HANDLE SENDER SCENARIO (Only one step)
    if (agreement.initiatorRole == InitiatorRole.sender &&
        agreement.status == .draft) {
      final updated = agreement.copyWith(status: .awaitingRecipient);
      return await _agreementRepository.updateAgreement(
        updated,
        currentUserId: user.id,
      );
    }

    // HANDLE RECIPIENT SCENARIO (The Two-Step Tracker Requirement)
    // v7: buyer-created agreements are now also paid from AWAITING_FUNDING (after the seller accepted).
    if (agreement.status == .awaitingFunding) {
      // Hit the 'Funded' state so the tracker picks it up
      _log.info('Transitioning to FUNDED for status tracker');
      final fundedAgreement = agreement.copyWith(status: .funded);
      final fundedResult = await _agreementRepository.updateAgreement(
        fundedAgreement,
        currentUserId: user.id,
      );

      if (fundedResult.isError()) {
        _log.error(
          'Error updating agreement to funded',
          fundedResult.exceptionOrNull(),
        );
        return Failure(fundedResult.exceptionOrNull()!);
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
      final inProgressResult = await _agreementRepository.updateAgreement(
        inProgressAgreement,
        currentUserId: user.id,
      );

      if (inProgressResult.isError()) {
        _log.error(
          'Error updating agreement to in progress',
          inProgressResult.exceptionOrNull(),
        );
        return Failure(inProgressResult.exceptionOrNull()!);
      }

      // Activate the First Milestone
      if (inProgressAgreement.disbursementType == DisbursementType.milestones) {
        _log.info('Activating first milestone');
        final milestonesResult = await _milestoneRepository
            .getMilestonesByAgreement(inProgressAgreement.id!);

        if (milestonesResult.isError()) {
          _log.error(
            'Error retrieving milestones',
            milestonesResult.exceptionOrNull(),
          );
          return Failure(milestonesResult.exceptionOrNull()!);
        }

        final milestones = milestonesResult.getOrNull()!;
        final firstMilestone = milestones
            .where((m) => m.order == 0)
            .firstOrNull;

        if (firstMilestone == null) {
          return Failure(DataFailure.unknown(message: 'No milestones found'));
        }

        final updatedMilestone = firstMilestone.copyWith(status: .inProgress);
        final milestoneResult = await _milestoneRepository.updateMilestone(
          updatedMilestone,
          currentUserId: user.id,
        );

        if (milestoneResult.isError()) {
          _log.error(
            'Error updating milestone to in progress',
            milestoneResult.exceptionOrNull(),
          );
          return Failure(milestoneResult.exceptionOrNull()!);
        }
      }
      // Success! Everything was tracked and advanced properly.
      return Success(inProgressResult.getOrNull()!);
    }

    return Failure(DataFailure.unknown(message: 'Invalid agreement status'));
  }

  Future<ResultDart<AgreementPreview, DataFailure>> getAgreementPreview(
    String shortCode, {
    String? unlockCode,
  }) async {
    _log.info('Attempting to get agreement preview');
    final result = await _agreementRepository.getAgreementPreview(shortCode, unlockCode: unlockCode);
    result.fold(
      (agreementPreview) {
        _log.info('Successfully retrieved agreement preview');
      },
      (failure) {
        _log.error('Error retrieving agreement preview', failure);
        throw failure;
      },
    );
    return result;
  }

  Future<ResultDart<String, DataFailure>> joinAgreement(
    String shortCode, {
    Map<String, dynamic>? options,
  }) async {
    _log.info('Attempting to join agreement');
    final result = await _agreementRepository.joinAgreement(shortCode, options: options);
    result.fold(
      (agreementPreview) {
        _log.info('Successfully joined agreement');
        dealTouched(agreementPreview);
      },
      (failure) {
        _log.error('Error joining agreement', failure);
        throw failure;
      },
    );
    return result;
  }

  Future<ResultDart<Agreement, DataFailure>> releaseFunds(String id) async {
    _log.info('Attempting to get user');
    final user = ref.read(userProfileProvider).value;
    if (user == null) {
      _log.error('User state is missing');
      return Failure(DataFailure.notFound());
    }

    _log.info('Attempting to release funds for agreement: $id');
    final result = await _agreementRepository.releaseFunds(
      id,
      currentUserId: user.id,
    );
    result.fold(
      (agreement) {
        _log.info('Successfully released funds for agreement');
        dealTouched(id);
      },
      (failure) {
        _log.error('Error releasing funds for agreement', failure);
        return Failure(failure);
      },
    );
    return result;
  }
}

/// Where the deal lands and who checks it, as the server expects them. Only the fields for the chosen category are
/// sent, so a destination picked before switching category never reaches the agreement, and the receiver only
/// travels when their details are complete.
Map<String, dynamic> destinationOptions(CreateAgreementFormData f) {
  final goods = f.category == AgreementCategory.physicalGoods;
  final tp = f.trustedPerson;
  final digits = tp == null ? '' : nigerianLocalDigits(tp.phone);
  final needsTrusted = goods
      ? f.goodsDestination == GoodsDestination.familyOrFriendInNigeria
      : f.serviceLocation == ServiceLocation.onSiteInNigeria;
  return {
    if (goods && f.goodsDestination != null) 'goodsDestination': f.goodsDestination!.name,
    if (!goods && f.serviceLocation != null) 'serviceLocation': f.serviceLocation!.name,
    if (needsTrusted && tp != null && tp.name.trim().isNotEmpty && digits.length == 10)
      'trustedPerson': {'name': tp.name.trim(), 'phone': '+234$digits', 'relationship': tp.relationship},
    // The buyer's address, for a one-off purchase of goods: the server keeps it from the seller and uses it to price delivery.
    if (goods && f.initiatorRole == InitiatorRole.sender && f.disbursementType == DisbursementType.oneTime && f.dropoff != null) 'dropoff': f.dropoff,
    if (goods && f.initiatorRole == InitiatorRole.sender && f.dropoff != null && f.maxDeliveryFee != null) 'maxDeliveryFee': f.maxDeliveryFee,
  };
}
