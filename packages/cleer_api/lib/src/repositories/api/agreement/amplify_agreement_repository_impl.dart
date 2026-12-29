import 'dart:convert';
import 'package:amplify_flutter/amplify_flutter.dart';
import 'package:cleer_api/src/exceptions/backend_exception.dart';
import 'package:cleer_api/src/mappers/agreement_preview_mappers.dart';
import 'package:cleer_api/src/models/ModelProvider.dart' as amplify_model;
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_api/src/mappers/agreement_mappers.dart';
import 'package:cleer_api/src/mappers/status_history_mappers.dart';
import 'package:cleer_api/src/services/api/amplify_agreement_service_client.dart';
import 'package:cleer_api/src/services/api/models/paginated_request/paginated_request.dart';
import 'package:cleer_core/models/paginated_list/paginated_list.dart';
import 'package:cleer_core/utils/short_code_generator.dart';
import 'package:result_dart/result_dart.dart';
import 'package:cleer_api/src/repositories/api/mixins/amplify_api_repository_mixin.dart';

class AmplifyAgreementRepositoryImpl
    with AmplifyApiRepositoryMixin
    implements AgreementRepository {
  final AmplifyAgreementServiceClient _amplifyAgreementServiceClient;

  AmplifyAgreementRepositoryImpl({
    required AmplifyAgreementServiceClient amplifyAgreementServiceClient,
  }) : _amplifyAgreementServiceClient = amplifyAgreementServiceClient;

  Future<List<Agreement>> _withContext(List<Agreement> agreements) async {
    final result = <Agreement>[];
    for (var offset = 0; offset < agreements.length; offset += 100) {
      final batch = agreements.skip(offset).take(100).toList();
      final ids = batch.map((a) => a.id).whereType<String>().toList();
      if (ids.isEmpty) { result.addAll(batch); continue; }
      final context = await _amplifyAgreementServiceClient.agreementContext(ids);
      for (final agreement in batch) {
        final c = context[agreement.id] as Map? ?? const {};
        result.add(agreement.copyWith(senderId: c['senderId'], recipientId: c['recipientId'], initiatorId: c['initiatorId'],
          senderName: c['senderName'], recipientName: c['recipientName'], initiatorName: c['initiatorName'], chatAccepted: c['chatAccepted'] == true, canSendChat: c['canSendChat'] == true,
          feeBearer: c['feeBearer'] as String? ?? agreement.feeBearer, feeWaived: c['feeWaived'] == true, deliveryFee: (c['deliveryFee'] as num?)?.toDouble(), shopOrder: c['shopOrder'] == true,
          courierAvailable: c['courierAvailable'] == true, courierRemovable: c['courierRemovable'] == true, canOfferCourier: c['canOfferCourier'] == true, goodsDestination: c['goodsDestination'] as String? ?? agreement.goodsDestination, courierOffered: c['courierOffered'] == true, shipmentBooked: c['shipmentBooked'] == true, parcelToConfirmKg: (c['parcelToConfirmKg'] as num?)?.toDouble(),
          deliveryChoice: c['deliveryChoice'] as String?, deliveryArea: c['deliveryArea'] as String?, hasDeliveryAddress: c['hasDeliveryAddress'] == true,
          needsDeliveryAddress: c['needsDeliveryAddress'] == true, sellerMustChooseDelivery: c['sellerMustChooseDelivery'] == true, payoutNameHold: c['payoutNameHold'] == true, payoutAccountMissing: c['payoutAccountMissing'] == true,
          deliveryChoiceSummary: c['deliveryChoiceSummary'] is Map ? Map<String, dynamic>.from(c['deliveryChoiceSummary'] as Map) : null,
          payeeBankName: (c['payee'] as Map?)?['bankName'] as String?, payeeAccountName: (c['payee'] as Map?)?['accountName'] as String?, payeeLast4: (c['payee'] as Map?)?['last4'] as String?,
          orderTerms: _orderTerms(c['orderTerms'])));
      }
    }
    return result;
  }

  @override
  AmplifyLogger get log => AmplifyLogger('AmplifyAgreementRepositoryImpl');

  @override
  Future<ResultDart<Agreement, DataFailure>> createAgreement(
    Agreement agreement,
  ) async {
    return await performDataOperation<Agreement>(
      operation: () async {
        int attempts = 0;
        String currentCode = agreement.shortCode;

        while (attempts < 3) {
          log.info(
            'Checking shortCode uniqueness: $currentCode (Attempt ${attempts + 1})',
          );

          // Check the code and fetch the server time together: one round trip less on slow networks.
          final existingFuture = _amplifyAgreementServiceClient
              .queryAgreementByShortCode(currentCode);
          final serverTimeFuture = _amplifyAgreementServiceClient
              .getServerTime();
          final existing = await existingFuture;

          if (existing != null && existing.items.isEmpty) {
            log.info('ShortCode is unique. Proceeding with creation.');

            final serverTime = await serverTimeFuture;
            // Map and Create
            final response = await _amplifyAgreementServiceClient
                .createAgreement(
                  agreement
                      .copyWith(shortCode: currentCode)
                      .toAmplify()
                      .copyWith(createdAt: serverTime),
                );
            return (await _withContext([(await _amplifyAgreementServiceClient.queryAgreement(
              response.id,
            )).toDomain()])).single;
          }

          // Collision logic
          log.warn(
            'ShortCode collision detected for $currentCode. Generating new code...',
          );
          currentCode = ShortCodeGenerator.generate();
          attempts++;
        }

        // If we exhaust attempts, we throw a specific error that the mixin will catch
        throw BackendException(
          'Could not generate a unique short code after 3 attempts.',
          recoverySuggestion: 'Please try creating the agreement again.',
        );
      },
      operationName: 'CreateAgreement',
      // We use the shortCode as the targetId for logging if the UUID isn't generated yet
      targetId: agreement.shortCode,
    );
  }

  @override
  Future<ResultDart<Agreement, DataFailure>> createAndPublishAgreement(
    Agreement agreement, {
    required Map<String, dynamic> options,
    List<({String name, double amount, DateTime releaseDate})> milestones = const [],
  }) async {
    return await performDataOperation<Agreement>(
      operation: () async {
        final result = await _amplifyAgreementServiceClient.createAndPublishAgreement(
          agreement.toAmplify(),
          options: options,
          milestones: [
            for (final m in milestones)
              {'name': m.name, 'amount': m.amount, 'expectedReleaseDate': TemporalDate(m.releaseDate).format()},
          ],
        );
        final status = result['status'] == 'AWAITING_FUNDING' ? AgreementStatus.awaitingFunding : AgreementStatus.awaitingRecipient;
        return agreement.copyWith(id: result['id'] as String, shortCode: result['shortCode'] as String, status: status);
      },
      operationName: 'CreateAndPublishAgreement',
      targetId: agreement.shortCode,
      timeoutDuration: const Duration(seconds: 45),
    );
  }

  @override
  Future<ResultDart<Agreement, DataFailure>> getAgreement(String id) async {
    return await performDataOperation<Agreement>(
      operation: () async {
        final Agreement found;
        try {
          found = (await _amplifyAgreementServiceClient.queryAgreement(id)).toDomain();
        } on BackendException catch (error) {
          // The server refuses the read when the signed-in account is not on the deal (a link opened on a shared
          // phone, or under a second account). "Log in again" is the wrong advice: it is the wrong account.
          if (error.message.contains('Not Authorized to access')) {
            throw BackendException(
              'This deal belongs to a different Cleer account. Sign in with the account that created or accepted it.',
              code: 'NOT_YOUR_DEAL',
            );
          }
          rethrow;
        }
        return (await _withContext([found])).single;
      },
      operationName: 'GetAgreement',
      targetId: id,
    );
  }

  @override
  Future<ResultDart<Agreement, DataFailure>> updateAgreement(
    Agreement agreement, {
    required String currentUserId,
    bool readBack = true,
  }) async {
    return await performDataOperation<Agreement>(
      operation: () async {
        log.info(agreement.createdAt.toString());
        final response = await _amplifyAgreementServiceClient.updateAgreement(
          agreement.copyWith(lastUpdatedBy: currentUserId).toAmplify(),
        );
        log.info(response.createdAt.toString());
        if (!readBack) return agreement.copyWith(lastUpdatedBy: currentUserId);
        return (await _withContext([(await _amplifyAgreementServiceClient.queryAgreement(
          response.id,
        )).toDomain()])).single;
      },
      operationName: 'UpdateAgreement',
      targetId: agreement.id,
    );
  }

  @override
  Future<ResultDart<PaginatedList<Agreement>, DataFailure>>
  getUserCompletedAgreements({dynamic nextRequest}) async {
    return await performDataOperation<PaginatedList<Agreement>>(
      operation: () async {
        // This person's finished deals, straight from the indexes that hold them. If that can't be done (an older
        // backend), the full read below still finds them all.
        final mine = await _amplifyAgreementServiceClient.queryMine(closed: true);
        if (mine != null) {
          return PaginatedList(items: await _withContext(mine.map((e) => e.toDomain()).toList()), hasNextPage: false);
        }
        // The closed list is a filtered scan, so a page can be empty while later pages hold this customer's rows.
        var response = await _amplifyAgreementServiceClient
            .queryUserAgreementsByStatus(
              status: amplify_model.AgreementStatus.RELEASED,
              closed: true,
              limit: 1000,
              nextRequest: nextRequest,
            );
        final rows = <amplify_model.Agreement>[];
        while (true) {
          rows.addAll(response.items.whereType<amplify_model.Agreement>());
          final next = response.requestForNextResult;
          if (next == null) break;
          response = await _amplifyAgreementServiceClient.queryUserAgreementsByStatus(
            status: amplify_model.AgreementStatus.RELEASED,
            closed: true,
            limit: 1000,
            nextRequest: next,
          );
        }
        return PaginatedList(
          items: await _withContext({for (final row in rows) row.id: row}.values.map((e) => e.toDomain()).toList()),
          hasNextPage: false,
        );
      },
      operationName: 'GetUserCompletedAgreements',
      timeoutDuration: const Duration(seconds: 45),
    );
  }

  @override
  Future<ResultDart<List<Agreement>, DataFailure>>
  getUserOngoingAgreements() async {
    /// TODO: Come and update here when needed to add the other states that fall under on going
    return await performDataOperation<List<Agreement>>(
      operation: () async {
        final open = amplify_model.Agreement.STATUS
                    .eq(amplify_model.AgreementStatus.AWAITING_RECIPIENT)
                    .or(
                      amplify_model.Agreement.STATUS.eq(
                        amplify_model.AgreementStatus.AWAITING_FUNDING,
                      ),
                    )
                    .or(
                      amplify_model.Agreement.STATUS.eq(
                        amplify_model.AgreementStatus.FUNDED,
                      ),
                    )
                    .or(
                      amplify_model.Agreement.STATUS.eq(
                        amplify_model.AgreementStatus.IN_PROGRESS,
                      ),
                    )
                    .or(
                      amplify_model.Agreement.STATUS.eq(
                        amplify_model.AgreementStatus.READY_FOR_RELEASE,
                      ),
                    )
                    .or(
                      amplify_model.Agreement.STATUS.eq(
                        amplify_model.AgreementStatus.PROCESSING_RELEASE,
                      ),
                    ).or(
                      amplify_model.Agreement.STATUS.eq(
                        amplify_model.AgreementStatus.DISPUTED,
                      ),
                    );
        // This person's open deals, straight from the indexes that hold them. If that can't be done (an older
        // backend), the full read below still finds them all.
        final mine = await _amplifyAgreementServiceClient.queryMine(where: open);
        if (mine != null) return _withContext(mine.map((e) => e.toDomain()).toList());
        var response = await _amplifyAgreementServiceClient
            .queryUserAgreements(
              PaginatedRequest(
                limit: 1000,
                where: open,
              ),
            );
        final rows = <amplify_model.Agreement>[];
        while (true) {
          rows.addAll(response.items.whereType<amplify_model.Agreement>());
          if (!response.hasNextResult || response.requestForNextResult == null) break;
          response = await _amplifyAgreementServiceClient.queryUserAgreements(PaginatedRequest(nextRequest: response.requestForNextResult));
        }
        return _withContext({for (final row in rows) row.id: row}.values.map((e) => e.toDomain()).toList());
      },
      operationName: 'GetUserOngoingAgreements',
      timeoutDuration: const Duration(seconds: 45),
    );
  }

  @override
  Stream<Agreement> observeUserAgreementsUpdates() {
    return _amplifyAgreementServiceClient
        .observeUserAgreementsUpdates()
        .handleError((error) => log.error('Stream error for agreement', error))
        .where((event) => event.data != null)
        .map((event) {
          log.info('New event: Agreement updated: ${event.data}');
          return event.data!.toDomain();
        });
  }

  @override
  Future<ResultDart<AgreementPreview, DataFailure>> getAgreementPreview(
    String shortCode, {
    String? unlockCode,
  }) async {
    return await performDataOperation<AgreementPreview>(
      operation: () async {
        final response = await _amplifyAgreementServiceClient
            .getAgreementPreviewData(shortCode, unlockCode: unlockCode);
        final extra = _amplifyAgreementServiceClient.lastPreviewJson;
        return response.toDomain().copyWith(
          amountRange: extra['amountRange'] as String?,
          lockedToMasked: extra['lockedToMasked'] as String?,
          isInvitee: extra['isInvitee'] == true,
          initiatorTrust: (extra['initiatorTrust'] as num?)?.toInt(),
          initiatorCompleted: (extra['initiatorCompleted'] as num?)?.toInt(),
          initiatorRating: (extra['initiatorRating'] as num?)?.toDouble(),
          initiatorRatings: (extra['initiatorRatings'] as num?)?.toInt(),
          initiatorVerified: extra['initiatorVerified'] == true,
          proposedAmount: (extra['proposedAmount'] as num?)?.toDouble(),
          proposedByMe: extra['proposedByMe'] == true,
          priceAgreed: extra['priceAgreed'] == true,
          fundsSecured: extra['fundsSecured'] == true,
          feeBearer: extra['feeBearer'] as String?,
          feeWaived: extra['feeWaived'] == true,
          deliveryFee: (extra['deliveryFee'] as num?)?.toDouble(),
          deliveryChoice: extra['deliveryChoice'] as String?,
          courierAvailable: extra['courierAvailable'] == true,
          deliveryParcelKg: (extra['deliveryParcelKg'] as num?)?.toDouble(),
          deliveryArea: extra['deliveryArea'] as String?,
          deliveryAddressGiven: extra['deliveryAddressGiven'] == true,
          goodsDestination: extra['goodsDestination'] as String?,
          itemIdKind: extra['itemIdKind'] as String?,
          itemIdValue: extra['itemIdValue'] as String?,
          itemIdValue2: extra['itemIdValue2'] as String?,
        );
      },
      operationName: 'GetAgreementPreviewData',
      targetId: shortCode,
    );
  }

  @override
  Future<ResultDart<String, DataFailure>> joinAgreement(
    String shortCode, {
    Map<String, dynamic>? options,
  }) async {
    return await performDataOperation<String>(
      operation: () async {
        final response = await _amplifyAgreementServiceClient.joinAgreement(
          shortCode,
          options: options,
        );
        return response;
      },
      operationName: 'JoinAgreement',
      targetId: shortCode,
    );
  }

  @override
  Future<ResultDart<Agreement, DataFailure>> releaseFunds(
    String id, {
    required String currentUserId,
  }) async {
    return await performDataOperation<Agreement>(
      operation: () async {
        final response = await _amplifyAgreementServiceClient.queryAgreement(
          id,
        );
        final Agreement agreement = response.toDomain();
        if (agreement.disbursementType == DisbursementType.oneTime) {
          final serverTime = await _amplifyAgreementServiceClient
              .getServerTime();
          final releaseEligibleTime = serverTime
              .getDateTimeInUtc()
              .toLocal()
              .add(const Duration(hours: 2));
          final updatedResponse = await _amplifyAgreementServiceClient
              .updateAgreement(
                agreement
                    .copyWith(
                      lastUpdatedBy: currentUserId,
                      status: AgreementStatus.processingRelease,
                      releaseEligibleAt: releaseEligibleTime,
                    )
                    .toAmplify(),
              );
          return (await _withContext([(await _amplifyAgreementServiceClient.queryAgreement(
            updatedResponse.id,
          )).toDomain()])).single;
        } else {
          throw BackendException(
            'This function is only meant to be called for agreements with one time disbursement type.',
          );
        }
      },
      operationName: 'ReleaseFunds',
      targetId: id,
    );
  }

  @override
  Future<ResultDart<List<StatusHistory>, DataFailure>>
  getAgreementStatusHistory(String agreementId) async {
    return await performDataOperation(
      operation: () async {
        log.info('Getting status history for agreement: $agreementId');
        final response = await _amplifyAgreementServiceClient
            .queryAgreementStatusHistory(agreementId);
        log.info('Status history retrieved: ${response.items.length}');
        return response.items
            .whereType<amplify_model.StatusHistory>()
            .map((e) => e.toDomain())
            .toList();
      },
      operationName: 'GetAgreementStatusHistory',
    );
  }

  @override
  Stream<StatusHistory> observeAgreementStatusHistoryCreates(
    String agreementId,
  ) {
    return _amplifyAgreementServiceClient
        .observeAgreementStatusHistoryCreates(agreementId)
        .handleError(
          (error) => log.error('Stream error for status history', error),
        )
        .where((event) => event.data != null)
        .map((event) {
          log.info('New event: Status history created: ${event.data}');
          return event.data!.toDomain();
        });
  }
}

/// The deal's deposit or stage terms as the server returned them (an object, or the JSON text of one).
Map<String, dynamic>? _orderTerms(Object? raw) {
  Object? value = raw;
  if (value is String) {
    try {
      value = jsonDecode(value);
    } catch (_) {
      return null;
    }
  }
  return value is Map ? Map<String, dynamic>.from(value) : null;
}
