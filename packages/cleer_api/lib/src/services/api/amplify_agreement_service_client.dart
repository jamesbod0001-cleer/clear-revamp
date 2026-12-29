import 'client_write.dart';
import 'dart:convert';

import 'package:amplify_api/amplify_api.dart';
import 'package:amplify_flutter/amplify_flutter.dart';
import 'package:cleer_api/src/exceptions/backend_exception.dart';
import 'package:cleer_api/src/models/ModelProvider.dart';
import 'package:cleer_api/src/services/api/models/paginated_request/paginated_request.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';
import 'package:cleer_api/src/services/amplify_providers.dart';
import 'package:cleer_api/src/services/api/mixins/api_error_checker.dart';

part 'amplify_agreement_service_client.g.dart';

@Riverpod(keepAlive: true)
AmplifyAgreementServiceClient amplifyAgreementServiceClient(Ref ref) =>
    AmplifyAgreementServiceClient(amplifyAPI: ref.watch(amplifyAPIProvider));

/// The server's two indexes of a person's deals, and how many are read per request.
const sellerIndex = 'agreementsBySellerAndDate', buyerIndex = 'agreementsByBuyerAndDate';
const minePageSize = 200;

/// Turns a "read every deal, keep mine" query into "read my deals from the index", keeping the fields it asks for.
/// Returns null if the query is not in the expected shape, so the caller keeps the old query.
String? participantDocument(String listDocument, {required bool asSeller}) {
  const head = r'($filter: ModelAgreementFilterInput', call = r'listAgreements(filter: $filter';
  if (!listDocument.contains(head) || !listDocument.contains(call)) return null;
  final field = asSeller ? sellerIndex : buyerIndex, key = asSeller ? 'recipientId' : 'senderId';
  return listDocument
      .replaceFirst(head, r'($who: ID!, $filter: ModelAgreementFilterInput')
      .replaceFirst(call, '$field($key: \$who, sortDirection: DESC, filter: \$filter');
}

class AmplifyAgreementServiceClient with ApiErrorChecker {
  final APICategory _amplifyAPI;

  AmplifyAgreementServiceClient({required APICategory amplifyAPI})
    : _amplifyAPI = amplifyAPI;

  Future<Map<String, dynamic>> agreementContext(List<String> ids) => sendClientWriteForResult(_amplifyAPI, 'agreementContext', {'ids': ids});

  Future<Agreement> queryAgreement(String id) async {
    final request = ModelQueries.get(
      Agreement.classType,
      AgreementModelIdentifier(id: id),
    );
    final response = await _amplifyAPI.query(request: request).response;
    return validateRequiredResponse(response);
  }

  Future<PaginatedResult<Agreement>?> queryAgreementByShortCode(
    String shortCode,
  ) async {
    const String document = '''
      query ListAgreementsByShortCode(\$shortCode: String!, \$limit: Int) {
        listAgreements(filter: { shortCode: { eq: \$shortCode } }, limit: \$limit) {
          items {
            id
            shortCode
            amount
            currency
            category
            description
            status
            createdAt
            disbursementType
            initiatorRole
            expectedReleaseDate
            lastUpdatedBy
            participants
            activeMilestoneId
            activeMilestoneStatus
            activeMilestoneName
            activeMilestoneAmount
            activeMilestoneExpectedReleaseDate
            releaseEligibleAt
            updatedAt
            physicalDeliveryContext {
              status
              packagingPhotos {
                key
                blurHash
                width
                height
                altText
              }
              deliveryDetails {
                driverPhoneNumber
                additionalDetails
                photos {
                  key
                  blurHash
                  width
                  height
                  altText
                }
                arrangedBy
              }
            }
            initiator {
              id
              identityId
              firstName
              lastName
              phoneNumber
              flutterwaveCustomerId
            }
            sender {
              id
              identityId
              firstName
              lastName
              phoneNumber
              flutterwaveCustomerId
            }
            recipient {
              id
              identityId
              firstName
              lastName
              phoneNumber
              flutterwaveCustomerId
            }
            payoutDestination {
              accountNumber
              bankCode
              bankName
              accountName
              currency
            }
          }
          nextToken
        }
      }
    ''';

    final request = GraphQLRequest<PaginatedResult<Agreement>>(
      document: document,
      variables: {
        'shortCode': shortCode,
        'limit': 1,
      },
      authorizationMode: APIAuthorizationType.userPools,
      modelType: const PaginatedModelType(Agreement.classType),
      decodePath: 'listAgreements',
    );

    final response = await _amplifyAPI.query(request: request).response;
    return validateResponse(response);
  }

  Future<Agreement> createAgreement(Agreement agreement) async {
    final base = ModelMutations.create(
      agreement,
      authorizationMode: APIAuthorizationType.userPools,
    );
    // Server-owned fields are read-only for clients, and even a null value for one is rejected.
    // The server also refuses a client-chosen id on this model, so it generates it.
    final input = Map<String, dynamic>.from(base.variables['input'] as Map? ?? const {})
      ..removeWhere((k, v) => v == null || k == 'id' || serverOwnedFields.contains(k));
    final request = GraphQLRequest<Agreement>(
      document: base.document,
      variables: {...base.variables, 'input': input},
      modelType: base.modelType,
      decodePath: base.decodePath,
      authorizationMode: APIAuthorizationType.userPools,
    );
    final response = await _amplifyAPI.mutate(request: request).response;
    return validateRequiredResponse(response);
  }

  /// v7: fields only Lambdas may write (field-level auth = read-only for participants). They are stripped from
  /// every client update so the app neither gets "Not Authorized" errors nor wipes server values with nulls.
  static const serverOwnedFields = {
    'acceptBy', 'acceptedAt', 'payBy', 'fundedAt', 'deliverBy', 'noDeliveryNotifiedAt',
    'cancelRequestedById', 'cancelRequestedAt', 'cancelRequestReason', 'cancelRespondBy', 'cancelRequestStatus',
    'cancelReason', 'cancelledAt', 'adminFeeToBuyer', 'adminRecoverFee',
    'statusReason', 'feeWaived', 'activeShipmentId', 'autoReleaseBlocked', 'trustedPersonId', 'autoReleaseBlockReason',
    'deliveryFee', 'deliveryQuote', 'deliveryFeeState',
    'preDisputeStatus', 'completionCountedAt', 'payoutHold', 'payoutHoldReason', 'payoutAttemptsBase', 'splitRefundDone',
  };

  /// One server call: create the draft, save options and milestones, publish. The server sets the caller,
  /// participants, status and timestamps and applies the same rules as the separate calls.
  Future<Map<String, dynamic>> createAndPublishAgreement(
    Agreement agreement, {
    required Map<String, dynamic> options,
    required List<Map<String, dynamic>> milestones,
  }) async {
    final base = ModelMutations.create(agreement, authorizationMode: APIAuthorizationType.userPools);
    final input = Map<String, dynamic>.from(base.variables['input'] as Map? ?? const {})
      ..removeWhere((k, _) => serverOwnedFields.contains(k) || k == 'id' || k == 'createdAt' || k == 'updatedAt');
    return sendClientWriteForResult(_amplifyAPI, 'createAgreement', {'agreement': input, 'options': options, 'milestones': milestones, 'requestId': agreement.id});
  }

  Future<Agreement> updateAgreement(Agreement agreement) async {
    final base = ModelMutations.update(
      agreement,
      authorizationMode: APIAuthorizationType.userPools,
    );
    final input = Map<String, dynamic>.from(base.variables['input'] as Map? ?? const {})
      ..removeWhere((k, _) => serverOwnedFields.contains(k));
    return queryAgreement(await sendClientWrite(_amplifyAPI, 'updateAgreement', input));
  }

  bool _mineRefused = false;

  static const _byStatusDocument = '''
    query AgreementsByStatus(\$status: AgreementStatus!, \$limit: Int, \$nextToken: String) {
      agreementsByStatus(status: \$status, sortDirection: DESC, limit: \$limit, nextToken: \$nextToken) {
        items {
          id
          shortCode
          amount
          currency
          category
          description
          status
          createdAt
          disbursementType
          initiatorRole
          expectedReleaseDate
          lastUpdatedBy
          participants
          physicalDeliveryContext {
            status
            packagingPhotos {
              key
              blurHash
              width
              height
              altText
            }
            deliveryDetails {
              driverPhoneNumber
              additionalDetails
              photos {
                key
                blurHash
                width
                height
                altText
              }
              arrangedBy
            }
          }
          releaseEligibleAt
          updatedAt
          initiator {
            id
            identityId
            firstName
            lastName
            phoneNumber
            flutterwaveCustomerId
          }
          sender {
            id
            identityId
            firstName
            lastName
            phoneNumber
            flutterwaveCustomerId
          }
          recipient {
            id
            identityId
            firstName
            lastName
            phoneNumber
            flutterwaveCustomerId
          }
          payoutDestination {
            accountNumber
            bankCode
            bankName
            accountName
            currency
          }
        }
        nextToken
      }
    }
  ''';

  /// The closed list as a filtered read of the whole table: the old way, kept as the fallback.
  static final _closedDocument = _byStatusDocument
      .replaceFirst(r'query AgreementsByStatus($status: AgreementStatus!', r'query ClosedAgreements($filter: ModelAgreementFilterInput')
      .replaceFirst(r'agreementsByStatus(status: $status, sortDirection: DESC,', r'listAgreements(filter: $filter,');
  static final Map<String, dynamic> _closedFilter = {'or': [for (final value in ['RELEASED', 'CANCELLED', 'REJECTED']) {'status': {'eq': value}}]};

  /// This person's deals, read from the two indexes that hold them (as the seller, as the buyer) instead of reading
  /// through every deal on Cleer and keeping theirs. The number of requests then depends on how many deals the person
  /// has, not on how many Cleer has: faster, and far less data, as Cleer grows.
  ///
  /// [where] is the same filter the full read used (open statuses); [closed] reads the finished ones with the fuller
  /// record that list shows. Returns null when it can't be done (an older backend without the buyer index, no
  /// sign-in, any error), and the caller then reads the old way, so nothing is ever missing.
  Future<List<Agreement>?> queryMine({QueryPredicate? where, bool closed = false}) async {
    // Once the backend has refused it (it has no buyer index yet), don't ask again on every refresh.
    if (_mineRefused) return null;
    try {
      final me = (await Amplify.Auth.getCurrentUser()).userId;
      final base = closed ? null : ModelQueries.list(Agreement.classType, where: where);
      final listDocument = closed ? _closedDocument : base!.document;
      final variables = <String, dynamic>{...(closed ? {'filter': _closedFilter} : base!.variables)};
      final rows = <String, Agreement>{};
      for (final asSeller in [true, false]) {
        final document = participantDocument(listDocument, asSeller: asSeller);
        if (document == null) return null;
        GraphQLRequest<PaginatedResult<Agreement>>? request = GraphQLRequest<PaginatedResult<Agreement>>(
          document: document,
          variables: {...variables, 'who': me, 'limit': minePageSize, 'nextToken': null},
          authorizationMode: APIAuthorizationType.userPools,
          modelType: const PaginatedModelType(Agreement.classType),
          decodePath: asSeller ? sellerIndex : buyerIndex,
        );
        while (request != null) {
          final PaginatedResult<Agreement> page = validateRequiredResponse(await _amplifyAPI.query(request: request).response);
          for (final a in page.items.whereType<Agreement>()) {
            rows[a.id] = a;
          }
          request = page.hasNextResult ? page.requestForNextResult : null;
        }
      }
      return rows.values.toList();
    } on BackendException {
      _mineRefused = true;
      return null;
    } catch (_) {
      return null;
    }
  }

  Future<PaginatedResult<Agreement>> queryUserAgreementsByStatus({
    required AgreementStatus status,
    bool closed = false,
    int limit = 20,
    GraphQLRequest<PaginatedResult<Agreement>>? nextRequest,
  }) async {
    if (nextRequest != null) {
      final response = await _amplifyAPI.query(request: nextRequest).response;
      return validateRequiredResponse(response);
    }

    const graphQLDocument = _byStatusDocument;

    final request = GraphQLRequest<PaginatedResult<Agreement>>(
      document: closed ? _closedDocument : graphQLDocument,
      variables: {if (closed) 'filter': _closedFilter else 'status': status.name, 'limit': limit},
      authorizationMode: APIAuthorizationType.userPools,
      modelType: const PaginatedModelType(Agreement.classType),
      decodePath: closed ? 'listAgreements' : 'agreementsByStatus',
    );
    final response = await _amplifyAPI.query(request: request).response;
    return validateRequiredResponse(response);
  }

  Future<PaginatedResult<Agreement>> queryUserAgreements(
    PaginatedRequest<Agreement> request,
  ) async {
    final amplifyRequest =
        request.nextRequest ??
        ModelQueries.list(
          Agreement.classType,
          limit: request.limit,
          where: request.where,
        );
    final response = await _amplifyAPI.query(request: amplifyRequest).response;
    return validateRequiredResponse(response);
  }

  Stream<GraphQLResponse<Agreement>> observeUserAgreementsUpdates() {
    final subscriptionRequest = ModelSubscriptions.onUpdate(
      Agreement.classType,
    );
    return _amplifyAPI.subscribe(subscriptionRequest);
  }

  Future<PaginatedResult<StatusHistory>> queryAgreementStatusHistory(
    String agreementId,
  ) async {
    const String document = '''
      query ListByEntity(\$entityId: ID!, \$limit: Int) {
        listByEntity(entityId: \$entityId, limit: \$limit) {
          items {
            id
            entityId
            entityType
            context
            oldStatus
            newStatus
            changedBy
            createdAt
            updatedAt
          }
          nextToken
        }
      }
    ''';

    final request = GraphQLRequest<PaginatedResult<StatusHistory>>(
      document: document,
      variables: {
        'entityId': agreementId,
        'limit': 100,
      },
      authorizationMode: APIAuthorizationType.userPools,
      modelType: const PaginatedModelType(StatusHistory.classType),
      decodePath: 'listByEntity',
    );

    final response = await _amplifyAPI.query(request: request).response;
    return validateRequiredResponse(response);
  }

  Stream<GraphQLResponse<StatusHistory>> observeAgreementStatusHistoryCreates(
    String agreementId,
  ) {
    final subscriptionRequest = ModelSubscriptions.onCreate(
      StatusHistory.classType,
      where: StatusHistory.ENTITYID.eq(agreementId),
    );
    return _amplifyAPI.subscribe(subscriptionRequest);
  }

  /// The raw preview JSON from the last [getAgreementPreviewData] call, for fields newer than the generated model.
  Map<String, dynamic> lastPreviewJson = const {};

  Future<AgreementPreview> getAgreementPreviewData(String shortCode, {String? unlockCode}) async {
    const String document = '''
      query GetAgreementPreview(\$shortCode: String!, \$unlockCode: String) {
        getAgreementPreview(shortCode: \$shortCode, unlockCode: \$unlockCode) {
          shortCode
          amount
          currency
          category
          description
          status
          initiatorRole
          disbursementType
          expectedReleaseDate
          initiator { id firstName lastName }
          sender { id firstName lastName }
          recipient { id firstName lastName }
          recipientBankName
          recipientAccountName
          recipientAccountNumber
          milestones { id name amount order expectedReleaseDate }
          amountRange lockedToMasked isInvitee initiatorTrust initiatorCompleted initiatorRating initiatorRatings initiatorVerified proposedAmount proposedByMe priceAgreed fundsSecured
          feeBearer feeWaived deliveryFee deliveryChoice courierAvailable deliveryParcelKg deliveryArea deliveryAddressGiven goodsDestination itemIdKind itemIdValue itemIdValue2
        }
      }
    ''';
    final request = GraphQLRequest<String>(
      document: document,
      variables: {'shortCode': shortCode, 'unlockCode': ?unlockCode},
      // Signed in: the server needs to know who is asking, to recognise the invited number.
      // Signed out: API key, so links open without login.
      authorizationMode: (await Amplify.Auth.fetchAuthSession()).isSignedIn ? APIAuthorizationType.userPools : APIAuthorizationType.apiKey,
    );
    final response = await _amplifyAPI.query(request: request).response;

    if (response.hasErrors) {
      throw BackendException(response.errors.first.message);
    }

    if (response.data == null) {
      throw BackendException(
        'No preview data returned from server.',
        code: 'NotFound',
      );
    }

    final Map<String, dynamic> jsonData = jsonDecode(response.data!);
    final dynamic previewData = jsonData['getAgreementPreview'];

    if (previewData == null) {
      throw BackendException('Agreement not found.', code: 'NotFound');
    }

    lastPreviewJson = Map<String, dynamic>.from(previewData as Map);
    return AgreementPreview.fromJson(previewData as Map<String, dynamic>);
  }

  /// Calls the custom Admin Lambda function to securely inject the logged-in user
  /// into the Agreement's participants array, bypassing standard @auth rules.
  /// Returns the Agreement ID on success.
  /// [options] carries courier details the seller settles while accepting (see join-agreement's courierOnAccept).
  Future<String> joinAgreement(String shortCode, {Map<String, dynamic>? options}) async {
    const String document = '''
      mutation JoinAgreement(\$shortCode: String!, \$options: AWSJSON) {
        joinAgreement(shortCode: \$shortCode, options: \$options)
      }
    ''';

    final request = GraphQLRequest<String>(
      document: document,
      variables: {'shortCode': shortCode, if (options != null && options.isNotEmpty) 'options': jsonEncode(options)},
      // CRITICAL: We explicitly use userPools because the Lambda needs
      // the caller's secure identity token to verify who they are.
      authorizationMode: APIAuthorizationType.userPools,
    );

    // Note: We use _amplifyAPI.mutate instead of .query here
    final response = await _amplifyAPI.mutate(request: request).response;

    if (response.hasErrors) {
      // If the Lambda throws an error (e.g. "Unauthorized", "Not found"), it bubbles up here
      throw BackendException(response.errors.first.message);
    }

    if (response.data == null) {
      throw BackendException(
        'No data returned from server while joining agreement.',
        code: 'UnknownError',
      );
    }

    // The response data is a JSON string. We decode it to extract our returned string.
    final Map<String, dynamic> jsonData = jsonDecode(response.data!);
    final dynamic joinedAgreementId = jsonData['joinAgreement'];

    if (joinedAgreementId == null) {
      throw BackendException(
        'Failed to parse the joined agreement ID.',
        code: 'ParseError',
      );
    }

    // Return the actual Agreement ID so the UseCase can query it natively!
    return joinedAgreementId as String;
  }

  /// Fetches the authoritative AWS Server Time
  Future<TemporalDateTime> getServerTime() async {
    const String document = '''
      query GetServerTime {
        getServerTime
      }
    ''';

    final request = GraphQLRequest<String>(document: document);
    final response = await _amplifyAPI.query(request: request).response;

    if (response.hasErrors || response.data == null) {
      throw BackendException('Failed to fetch server time: ${response.errors}');
    }

    final Map<String, dynamic> data = jsonDecode(response.data!);
    return TemporalDateTime.fromString(data['getServerTime']);
  }
}
