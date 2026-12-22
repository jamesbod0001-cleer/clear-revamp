import 'package:cleer_core/models/v5/v5_models.dart';
import 'package:cleer_core/src/failures/data_failures.dart';
import 'package:result_dart/result_dart.dart';

abstract interface class KycRepository {
  Future<ResultDart<AccountLimit, DataFailure>> getAccountLimit();
  Future<ResultDart<IdentityResult, DataFailure>> verifyIdentity({required String nin, required String selfieKey, String idType = 'NIN'});
  /// "Is this you?" before the selfie: the record behind the number, masked. 3 a day; a paid lookup on the server.
  Future<ResultDart<IdentityPreview, DataFailure>> previewIdentity({required String nin, String idType = 'NIN'});
  Future<ResultDart<BusinessLookup, DataFailure>> lookupBusiness({required String type, required String number});
  Future<ResultDart<BusinessVerificationInfo, DataFailure>> submitBusiness({required String type, required String number, required String role, required String businessName, required List<String> documentKeys, String? tin});
  Future<ResultDart<List<BusinessVerificationInfo>, DataFailure>> myBusinessVerifications(String userId);
  /// pause | resume | claimOffer | contactSupport | close — returns {ok, message}.
  Future<ResultDart<Map<String, dynamic>, DataFailure>> accountAction(String action, [Map<String, dynamic> payload = const {}]);
}

abstract interface class DeliveryRepository {
  /// Returns { shipment, events, quotes, handoverCode, ... } — decoded JSON from deliveryAction.
  Future<ResultDart<Map<String, dynamic>, DataFailure>> action(String agreementId, String action, [Map<String, dynamic> payload = const {}]);
  Stream<Shipment> observeShipment(String agreementId);
  Stream<DeliveryEvent> observeEvents(String agreementId);
}

/// Lets a repository return "nothing found": a success value can't be null itself.
class Box<T> {
  const Box(this.v);
  final T v;
}

abstract interface class DisputeCaseRepository {
  Future<ResultDart<Map<String, dynamic>, DataFailure>> action(String disputeId, String action, [Map<String, dynamic> payload = const {}]);
  Future<ResultDart<Box<DisputeCase?>, DataFailure>> activeForAgreement(String agreementId);
  Future<ResultDart<List<DisputeEvidenceItem>, DataFailure>> evidence(String disputeId);
  Future<ResultDart<List<DisputeMessageItem>, DataFailure>> messages(String disputeId);
  Stream<DisputeMessageItem> observeMessages(String disputeId);
}

abstract interface class StorefrontRepository {
  Future<ResultDart<StorefrontEligibility, DataFailure>> eligibility();
  Future<ResultDart<Box<Storefront?>, DataFailure>> mine(String ownerId);
  Future<ResultDart<Box<Storefront?>, DataFailure>> byHandle(String handle);
  Future<ResultDart<Map<String, dynamic>, DataFailure>> action(String action, [Map<String, dynamic> payload = const {}]);
}

/// v2–v4 features (referrals, payment links, promos, ratings, link security, support chat).
abstract interface class GrowthRepository {
  Future<ResultDart<Object, DataFailure>> action(String action, [Map<String, dynamic> payload = const {}]);
  Future<ResultDart<Object, DataFailure>> publicLookup(String kind, Map<String, dynamic> params);
  Future<ResultDart<Map<String, dynamic>, DataFailure>> askSupportAgent(String threadId, String message, [Map<String, dynamic>? context]);
  Stream<Map<String, dynamic>> observeSupport(String threadId);
}

abstract interface class ChatRepository {
  Future<ResultDart<List<ChatMessage>, DataFailure>> messages(String agreementId);
  Future<ResultDart<ChatMessage, DataFailure>> send({required String agreementId, required List<String> participants, required String senderId, String? body, String? photoKey});
  Stream<ChatMessage> observe(String agreementId);
}
