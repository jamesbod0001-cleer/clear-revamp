import 'package:amplify_flutter/amplify_flutter.dart';
import 'package:cleer_api/src/exceptions/backend_exception.dart';
import 'package:cleer_api/src/mappers/payout_destination_mappers.dart';
import 'package:cleer_api/src/services/api/all_pages.dart';
import 'package:cleer_api/src/services/api/amplify_payout_destination_service_client.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:fpdart/fpdart.dart';
import 'package:result_dart/result_dart.dart';
import 'package:cleer_api/src/repositories/api/mixins/amplify_api_repository_mixin.dart';
import 'package:cleer_api/src/models/ModelProvider.dart' as amplify_model;

class AmplifyPayoutDestinationRepositoryImpl
    with AmplifyApiRepositoryMixin
    implements PayoutDestinationRepository {
  final AmplifyPayoutDestinationServiceClient
  _amplifyPayoutDestinationServiceClient;

  AmplifyPayoutDestinationRepositoryImpl({
    required AmplifyPayoutDestinationServiceClient
    amplifyPayoutDestinationServiceClient,
  }) : _amplifyPayoutDestinationServiceClient =
      amplifyPayoutDestinationServiceClient;

  @override
  AmplifyLogger get log =>
      AmplifyLogger('AmplifyPayoutDestinationRepositoryImpl');

  @override
  Future<ResultDart<Option<PayoutDestination>, DataFailure>>
  getPayoutDestination(GetPayoutDestinationParams params) async {
    return await performDataOperation<Option<PayoutDestination>>(
      operationName: 'GetPayoutDestination',
      targetId: params.accountNumber,
      timeoutDuration: const Duration(seconds: 45), // 🔴 45s Timeout
      operation: () async {
        final response = await _amplifyPayoutDestinationServiceClient
            .queryPayoutDestination(params.accountNumber, params.bankCode);
        return Option.fromNullable(response?.toDomain());
      },
    );
  }

  @override
  Future<ResultDart<PayoutDestination, DataFailure>> createPayoutDestination(
      PayoutDestination payoutDestination,
      ) async {
    return await performDataOperation<PayoutDestination>(
      operationName: 'CreatePayoutDestination',
      targetId: payoutDestination.accountNumber,
      timeoutDuration: const Duration(seconds: 45), // 🔴 45s Timeout
      operation: () async {
        final requested = payoutDestination.toAmplify();
        final ownerId = payoutDestination.user?.id;
        if (ownerId == null || ownerId.isEmpty) {
          throw BackendException('Please sign in again before adding a bank account.', code: 'BANK_OWNER_REQUIRED');
        }
        PayoutDestination reuse(amplify_model.PayoutDestination existing) {
          if (existing.user?.id != ownerId) {
            throw BackendException(
              'This bank account is already linked to another Cleer account. Sign in with that account or contact support.',
              code: 'BANK_ACCOUNT_ALREADY_LINKED',
            );
          }
          return existing.toDomain();
        }
        // Bank details are readable by their owner only, so an account linked to someone else reads as empty
        // and the create below fails its uniqueness check.
        BackendException linkedElsewhere() => BackendException(
              'This bank account is already linked to another Cleer account. Sign in with that account or contact support.',
              code: 'BANK_ACCOUNT_ALREADY_LINKED',
            );
        // The server refuses the read outright ("Not Authorized") when the saved account is someone else's. That is
        // the same answer as "linked elsewhere", not a sign-in problem.
        Future<amplify_model.PayoutDestination?> lookup() async {
          try {
            return await _amplifyPayoutDestinationServiceClient
                .queryPayoutDestination(requested.accountNumber, requested.bankCode);
          } on BackendException catch (error) {
            if (error.message.contains('Unauthorized') || error.message.contains('Not Authorized')) throw linkedElsewhere();
            rethrow;
          }
        }
        final existing = await lookup();
        if (existing != null) return reuse(existing);
        try {
          final response = await _amplifyPayoutDestinationServiceClient
              .createPayoutDestination(requested);
          return response.toDomain();
        } on BackendException catch (error) {
          // A concurrent save can win between the read and create. Never
          // overwrite its owner, and never hide an unrelated backend failure.
          if (!error.message.contains('ConditionalCheckFailed')) rethrow;
          final saved = await lookup();
          if (saved == null) throw linkedElsewhere();
          return reuse(saved);
        }
      },
    );
  }

  @override
  Future<ResultDart<PayoutDestination, DataFailure>> deletePayoutDestination(
      PayoutDestination payoutDestination,
      ) async {
    return await performDataOperation<PayoutDestination>(
      operationName: 'DeletePayoutDestination',
      targetId: payoutDestination.accountNumber,
      timeoutDuration: const Duration(seconds: 45), // 🔴 45s Timeout
      operation: () async {
        final response = await _amplifyPayoutDestinationServiceClient
            .deletePayoutDestination(payoutDestination.toAmplify());
        return response.toDomain();
      },
    );
  }

  @override
  Future<ResultDart<List<PayoutDestination>, DataFailure>>
  getPayoutDestinationsByUser(String userId) async {
    return await performDataOperation<List<PayoutDestination>>(
      operationName: 'GetUserPayoutDestinations',
      timeoutDuration: const Duration(seconds: 45), // 🔴 45s Timeout
      operation: () async {
        final rows = await fetchAllPages<amplify_model.PayoutDestination>(
          (nextToken) => _amplifyPayoutDestinationServiceClient
              .queryPayoutDestinationsByUser(userId, nextToken: nextToken),
        );
        log.info('Payout destinations retrieved: ${rows.length}');
        return rows.map((e) => e.toDomain()).toList();
      },
    );
  }

  @override
  Stream<PayoutDestination> observeUserPayoutDestinationsCreates(
      String userId,
      ) {
    return _amplifyPayoutDestinationServiceClient
        .observeUserPayoutDestinationsCreates(userId)
        .handleError(
          (error) => log.error('Stream error for payout destination', error),
    )
        .where((event) => event.data != null)
        .map((event) {
      log.info('New event: Payout destination created: ${event.data}');
      return event.data!.toDomain();
    });
  }

  @override
  Stream<PayoutDestination> observeUserPayoutDestinationsDeletes(
      String userId,
      ) {
    return _amplifyPayoutDestinationServiceClient
        .observeUserPayoutDestinationsDeletes(userId)
        .handleError(
          (error) => log.error('Stream error for payout destination', error),
    )
        .where((event) => event.data != null)
        .map((event) => event.data!.toDomain());
  }
}