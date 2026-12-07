import 'package:amplify_flutter/amplify_flutter.dart';
import 'package:cleer_api/src/mappers/milestone_mappers.dart';
import 'package:cleer_api/src/mappers/status_history_mappers.dart';
import 'package:cleer_api/src/services/api/all_pages.dart';
import 'package:cleer_api/src/services/api/amplify_milestone_service_client.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_core/models/milestone/milestone_enums.dart';
import 'package:result_dart/result_dart.dart';
import 'package:cleer_api/src/repositories/api/mixins/amplify_api_repository_mixin.dart';
import 'package:cleer_api/src/models/ModelProvider.dart' as amplify_model;

class AmplifyMilestoneRepositoryImpl
    with AmplifyApiRepositoryMixin
    implements MilestoneRepository {
  final AmplifyMilestoneServiceClient _amplifyMilestoneServiceClient;

  AmplifyMilestoneRepositoryImpl({
    required AmplifyMilestoneServiceClient amplifyMilestoneServiceClient,
  }) : _amplifyMilestoneServiceClient = amplifyMilestoneServiceClient;

  @override
  AmplifyLogger get log => AmplifyLogger('AmplifyMilestoneRepositoryImpl');

  @override
  Future<ResultDart<Milestone, DataFailure>> getMilestone(String id) async {
    return await performDataOperation<Milestone>(
      operation: () async {
        final response = await _amplifyMilestoneServiceClient.queryMilestone(
          id,
        );
        return response.toDomain();
      },
      operationName: 'GetMilestone',
      targetId: id,
    );
  }

  @override
  Future<ResultDart<List<Milestone>, DataFailure>> getMilestonesByAgreement(
    String agreementId,
  ) async {
    return await performDataOperation(
      operation: () async {
        log.info('Getting milestones for agreement: $agreementId');
        final rows = await fetchAllPages<amplify_model.Milestone>(
          (nextToken) => _amplifyMilestoneServiceClient
              .queryMilestonesByAgreement(agreementId, nextToken: nextToken),
        );
        log.info('Milestones retrieved: ${rows.length}');
        return rows.map((e) => e.toDomain()).toList();
      },
      operationName: 'GetMilestonesByAgreement',
      timeoutDuration: const Duration(seconds: 45),
    );
  }

  @override
  Future<ResultDart<Milestone, DataFailure>> createMilestone(
    Milestone milestone,
  ) async {
    return await performDataOperation<Milestone>(
      operation: () async {
        log.info('Creating milestone: $milestone');
        final response = await _amplifyMilestoneServiceClient.createMilestone(
          milestone.toAmplify(),
        );
        log.info('Milestone created: $response');
        return response.toDomain();
      },
      operationName: 'CreateMilestone',
      targetId: milestone.id,
    );
  }

  @override
  Future<ResultDart<Milestone, DataFailure>> updateMilestone(
    Milestone milestone, {
    required String currentUserId,
  }) async {
    return await performDataOperation<Milestone>(
      operation: () async {
        log.info('Updating milestone: $milestone');
        final response = await _amplifyMilestoneServiceClient.updateMilestone(
          milestone.copyWith(lastUpdatedBy: currentUserId).toAmplify(),
        );
        log.info('Milestone updated: $response');
        return response.toDomain();
      },
      operationName: 'UpdateMilestone',
      targetId: milestone.id,
    );
  }

  @override
  Future<ResultDart<Milestone, DataFailure>> releaseFunds(
    String id, {
    required String currentUserId,
  }) async {
    return await performDataOperation<Milestone>(
      operation: () async {
        final response = await _amplifyMilestoneServiceClient.queryMilestone(
          id,
        );
        final Milestone milestone = response.toDomain();
        final serverTime = await _amplifyMilestoneServiceClient.getServerTime();
        final releaseEligibleTime = serverTime.getDateTimeInUtc().toLocal().add(
          const Duration(hours: 2),
        );
        final updatedResponse = await _amplifyMilestoneServiceClient
            .updateMilestone(
              milestone
                  .copyWith(
                    lastUpdatedBy: currentUserId,
                    status: MilestoneStatus.processingRelease,
                    releaseEligibleAt: releaseEligibleTime,
                  )
                  .toAmplify(),
            );
        return updatedResponse.toDomain();
      },
      operationName: 'ReleaseFunds',
      targetId: id,
    );
  }

  @override
  Stream<Milestone> observeAgreementMilestonesUpdates(String agreementId) {
    return _amplifyMilestoneServiceClient
        .observeAgreementMilestonesUpdates(agreementId)
        .handleError((error) => log.error('Stream error for milestone', error))
        .where((event) => event.data != null)
        .map((event) {
          log.info('New event: Milestone updated: ${event.data}');
          return event.data!.toDomain();
        });
  }

  @override
  Future<ResultDart<List<StatusHistory>, DataFailure>>
  getMilestoneStatusHistory(String milestoneId) async {
    return await performDataOperation(
      operation: () async {
        log.info('Getting status history for milestone: $milestoneId');
        final response = await _amplifyMilestoneServiceClient
            .queryMilestoneStatusHistory(milestoneId);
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
  Stream<StatusHistory> observeMilestoneStatusHistoryCreates(
    String milestoneId,
  ) {
    return _amplifyMilestoneServiceClient
        .observeMilestoneStatusHistoryCreates(milestoneId)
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
