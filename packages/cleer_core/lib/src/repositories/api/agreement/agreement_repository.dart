import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_core/models/paginated_list/paginated_list.dart';
import 'package:result_dart/result_dart.dart';

abstract class AgreementRepository {
  Future<ResultDart<Agreement, DataFailure>> getAgreement(String id);
  Future<ResultDart<Agreement, DataFailure>> createAgreement(
    Agreement agreement,
  );
  /// Creates, configures and publishes in one server call. Returns the agreement with its id, code and status.
  Future<ResultDart<Agreement, DataFailure>> createAndPublishAgreement(
    Agreement agreement, {
    required Map<String, dynamic> options,
    List<({String name, double amount, DateTime releaseDate})> milestones = const [],
  });
  /// [readBack] re-reads the saved agreement; callers that don't use the result can skip that round trip.
  Future<ResultDart<Agreement, DataFailure>> updateAgreement(
    Agreement agreement, {
    required String currentUserId,
    bool readBack = true,
  });

  Future<ResultDart<List<Agreement>, DataFailure>> getUserOngoingAgreements();
  Future<ResultDart<PaginatedList<Agreement>, DataFailure>>
  getUserCompletedAgreements({dynamic nextRequest});
  Stream<Agreement> observeUserAgreementsUpdates();

  Future<ResultDart<List<StatusHistory>, DataFailure>>
  getAgreementStatusHistory(String agreementId);
  Stream<StatusHistory> observeAgreementStatusHistoryCreates(
    String agreementId,
  );

  Future<ResultDart<AgreementPreview, DataFailure>> getAgreementPreview(
    String shortCode, {
    String? unlockCode,
  });
  Future<ResultDart<String, DataFailure>> joinAgreement(String shortCode, {Map<String, dynamic>? options});
  Future<ResultDart<Agreement, DataFailure>> releaseFunds(
    String id, {
    required String currentUserId,
  });
}
