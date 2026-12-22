import 'dart:async';

import 'package:amplify_flutter/amplify_flutter.dart';
import 'package:cleer_api/src/repositories/api/mixins/amplify_api_repository_mixin.dart';
import 'package:cleer_api/src/services/api/amplify_v5_service_client.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:cleer_core/models/v5/v5_models.dart';
import 'package:cleer_core/src/repositories/api/v5/v5_repositories.dart';
import 'package:result_dart/result_dart.dart';
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'amplify_v5_repositories_impl.g.dart';

@Riverpod(keepAlive: true)
KycRepository kycRepository(Ref ref) => AmplifyKycRepository(ref.watch(amplifyV5ServiceClientProvider));
@Riverpod(keepAlive: true)
DeliveryRepository deliveryRepository(Ref ref) => AmplifyDeliveryRepository(ref.watch(amplifyV5ServiceClientProvider));
@Riverpod(keepAlive: true)
DisputeCaseRepository disputeCaseRepository(Ref ref) => AmplifyDisputeCaseRepository(ref.watch(amplifyV5ServiceClientProvider));
@Riverpod(keepAlive: true)
StorefrontRepository storefrontRepository(Ref ref) => AmplifyStorefrontRepository(ref.watch(amplifyV5ServiceClientProvider));
@Riverpod(keepAlive: true)
GrowthRepository growthRepository(Ref ref) => AmplifyGrowthRepository(ref.watch(amplifyV5ServiceClientProvider));
@Riverpod(keepAlive: true)
ChatRepository chatRepository(Ref ref) => AmplifyChatRepository(ref.watch(amplifyV5ServiceClientProvider));

class AmplifyKycRepository with AmplifyApiRepositoryMixin implements KycRepository {
  AmplifyKycRepository(this._c);
  final AmplifyV5ServiceClient _c;
  @override
  AmplifyLogger get log => AmplifyLogger('KycRepository');

  @override
  Future<ResultDart<AccountLimit, DataFailure>> getAccountLimit() =>
      performDataOperation(operation: () async => AccountLimit.fromJson(await _c.getAccountLimit()), operationName: 'GetAccountLimit');
  @override
  Future<ResultDart<IdentityResult, DataFailure>> verifyIdentity({required String nin, required String selfieKey, String idType = 'NIN'}) => performDataOperation(
      operation: () async => IdentityResult.fromJson(await _c.verifyIdentity(nin, selfieKey, idType)), operationName: 'VerifyIdentity', timeoutDuration: const Duration(seconds: 45));
  @override
  Future<ResultDart<IdentityPreview, DataFailure>> previewIdentity({required String nin, String idType = 'NIN'}) => performDataOperation(
      operation: () async => IdentityPreview.fromJson(await _c.previewIdentity(nin, idType)), operationName: 'PreviewIdentity', timeoutDuration: const Duration(seconds: 20));
  @override
  Future<ResultDart<BusinessLookup, DataFailure>> lookupBusiness({required String type, required String number}) =>
      performDataOperation(operation: () async => BusinessLookup.fromJson(await _c.lookupBusiness(type, number)), operationName: 'LookupBusiness', timeoutDuration: const Duration(seconds: 25));
  @override
  Future<ResultDart<BusinessVerificationInfo, DataFailure>> submitBusiness({required String type, required String number, required String role, required String businessName, required List<String> documentKeys, String? tin}) =>
      performDataOperation(operation: () async => BusinessVerificationInfo.fromJson(await _c.submitBusiness(type, number, role, businessName, documentKeys, tin: tin)), operationName: 'SubmitBusiness', timeoutDuration: const Duration(seconds: 40));
  @override
  Future<ResultDart<List<BusinessVerificationInfo>, DataFailure>> myBusinessVerifications(String userId) => performDataOperation(
      operation: () async => (await _c.businessVerificationsByUser(userId)).map(BusinessVerificationInfo.fromJson).toList(), operationName: 'MyBusinessVerifications');
  @override
  Future<ResultDart<Map<String, dynamic>, DataFailure>> accountAction(String action, [Map<String, dynamic> payload = const {}]) =>
      performDataOperation(operation: () => _c.accountAction(action, payload), operationName: 'Account.$action');
}

class AmplifyDeliveryRepository with AmplifyApiRepositoryMixin implements DeliveryRepository {
  AmplifyDeliveryRepository(this._c);
  final AmplifyV5ServiceClient _c;
  @override
  AmplifyLogger get log => AmplifyLogger('DeliveryRepository');

  @override
  Future<ResultDart<Map<String, dynamic>, DataFailure>> action(String agreementId, String action, [Map<String, dynamic> payload = const {}]) =>
      performDataOperation(operation: () => _c.deliveryAction(agreementId, action, payload), operationName: 'Delivery.$action', targetId: agreementId, timeoutDuration: const Duration(seconds: 30));
  @override
  Stream<Shipment> observeShipment(String agreementId) =>
      StreamGroupLite.merge([_c.onShipmentCreate(agreementId), _c.onShipmentUpdate(agreementId)]).map(Shipment.fromJson).handleError((e) => log.error('shipment sub', e));
  @override
  Stream<DeliveryEvent> observeEvents(String agreementId) => _c.onDeliveryEvent(agreementId).map(DeliveryEvent.fromJson).handleError((e) => log.error('event sub', e));
}

class AmplifyDisputeCaseRepository with AmplifyApiRepositoryMixin implements DisputeCaseRepository {
  AmplifyDisputeCaseRepository(this._c);
  final AmplifyV5ServiceClient _c;
  @override
  AmplifyLogger get log => AmplifyLogger('DisputeCaseRepository');

  @override
  Future<ResultDart<Map<String, dynamic>, DataFailure>> action(String disputeId, String action, [Map<String, dynamic> payload = const {}]) =>
      performDataOperation(operation: () => _c.disputeAction(disputeId, action, payload), operationName: 'Dispute.$action', targetId: disputeId);
  @override
  Future<ResultDart<Box<DisputeCase?>, DataFailure>> activeForAgreement(String agreementId) async {
    final r = await performDataOperation(operation: () async => (await _c.disputesByAgreement(agreementId)).map(DisputeCase.fromJson).toList(), operationName: 'DisputesByAgreement');
    return r.map((list) => Box<DisputeCase?>(list.where((d) => d.isOpen).firstOrNull ?? list.lastOrNull));
  }
  @override
  Future<ResultDart<List<DisputeEvidenceItem>, DataFailure>> evidence(String disputeId) =>
      performDataOperation(operation: () async => (await _c.evidence(disputeId)).map(DisputeEvidenceItem.fromJson).toList(), operationName: 'Evidence');
  @override
  Future<ResultDart<List<DisputeMessageItem>, DataFailure>> messages(String disputeId) =>
      performDataOperation(operation: () async => (await _c.disputeMessages(disputeId)).map(DisputeMessageItem.fromJson).toList(), operationName: 'DisputeMessages');
  @override
  Stream<DisputeMessageItem> observeMessages(String disputeId) => _c.onDisputeMessage(disputeId).map(DisputeMessageItem.fromJson);
}

class AmplifyStorefrontRepository with AmplifyApiRepositoryMixin implements StorefrontRepository {
  AmplifyStorefrontRepository(this._c);
  final AmplifyV5ServiceClient _c;
  @override
  AmplifyLogger get log => AmplifyLogger('StorefrontRepository');

  Storefront? _map(Map<String, dynamic>? j) => j == null ? null : Storefront.fromJson(j, ((j['listings']?['items'] as List?) ?? []).map((l) => StoreListing.fromJson(Map<String, dynamic>.from(l))).where((l) => l.active).toList());

  @override
  Future<ResultDart<StorefrontEligibility, DataFailure>> eligibility() =>
      performDataOperation(operation: () async => StorefrontEligibility.fromJson(await _c.storefrontEligibility()), operationName: 'StoreEligibility');
  @override
  Future<ResultDart<Box<Storefront?>, DataFailure>> mine(String ownerId) async =>
      performDataOperation<Box<Storefront?>>(operation: () async => Box(_map(await _c.storefrontBy('storefrontByOwner', 'ownerId', ownerId))), operationName: 'MyStore');
  @override
  Future<ResultDart<Box<Storefront?>, DataFailure>> byHandle(String handle) async =>
      performDataOperation<Box<Storefront?>>(operation: () async {
        final key = handle.toLowerCase();
        final store = await _c.storefrontBy('storefrontByHandle', 'handle', key);
        if (store == null) return const Box(null);
        final result = await _c.publicLookup('sellerProfile', {'handle': key}) as Map?;
        final profile = result?['profile'] as Map?;
        return Box(_map({
          ...store,
          if (profile?['active'] == false) 'status': 'SUSPENDED' else if (result?['available'] != true) 'status': 'PAUSED',
          'isRegisteredBusiness': profile?['level'] == 'BUSINESS',
          if (profile?['verified'] == true) 'verifiedSellerName': profile?['name'],
        }));
      }, operationName: 'StoreByHandle');
  @override
  Future<ResultDart<Map<String, dynamic>, DataFailure>> action(String action, [Map<String, dynamic> payload = const {}]) =>
      performDataOperation(operation: () => _c.storefrontAction(action, payload), operationName: 'Store.$action');
}

class AmplifyGrowthRepository with AmplifyApiRepositoryMixin implements GrowthRepository {
  AmplifyGrowthRepository(this._c);
  final AmplifyV5ServiceClient _c;
  @override
  AmplifyLogger get log => AmplifyLogger('GrowthRepository');
  /// JSON null comes back as Box(null) so callers can tell "nothing" from an error.
  @override
  Future<ResultDart<Object, DataFailure>> action(String action, [Map<String, dynamic> payload = const {}]) =>
      performDataOperation<Object>(operation: () async => (await _c.growth(action, payload)) ?? const Box<Object?>(null), operationName: 'Growth.$action', timeoutDuration: const Duration(seconds: 35));
  @override
  Future<ResultDart<Object, DataFailure>> publicLookup(String kind, Map<String, dynamic> params) =>
      performDataOperation<Object>(operation: () async => (await _c.publicLookup(kind, params)) ?? const Box<Object?>(null), operationName: 'Public.$kind');
  @override
  Future<ResultDart<Map<String, dynamic>, DataFailure>> askSupportAgent(String threadId, String message, [Map<String, dynamic>? context]) =>
      performDataOperation(operation: () => _c.askSupportAgent(threadId, message, context), operationName: 'AskSupportAgent', timeoutDuration: const Duration(seconds: 35));
  @override
  Stream<Map<String, dynamic>> observeSupport(String threadId) => _c.onSupportMessage(threadId);
}

class AmplifyChatRepository with AmplifyApiRepositoryMixin implements ChatRepository {
  AmplifyChatRepository(this._c);
  final AmplifyV5ServiceClient _c;
  @override
  AmplifyLogger get log => AmplifyLogger('ChatRepository');

  @override
  Future<ResultDart<List<ChatMessage>, DataFailure>> messages(String agreementId) =>
      performDataOperation(operation: () async => (await _c.chat(agreementId)).map(ChatMessage.fromJson).toList(), operationName: 'Chat');
  @override
  Future<ResultDart<ChatMessage, DataFailure>> send({required String agreementId, required List<String> participants, required String senderId, String? body, String? photoKey}) =>
      performDataOperation(operation: () async => ChatMessage.fromJson(await _c.sendChat({
            'agreementId': agreementId, 'senderId': senderId, 'participants': participants, 'kind': photoKey != null ? 'PHOTO' : 'TEXT',
            if (body != null) 'body': body.trim(), if (photoKey != null) 'photo': {'key': photoKey}, 'createdAt': DateTime.now().toUtc().toIso8601String(),
          })), operationName: 'SendChat');
  @override
  Stream<ChatMessage> observe(String agreementId) => _c.onChat(agreementId).map(ChatMessage.fromJson);
}

/// performDataOperation needs R extends Object; wraps nullable results.

/// Minimal stream merge (avoids adding package:async).
class StreamGroupLite {
  static Stream<T> merge<T>(List<Stream<T>> streams) {
    late final StreamController<T> c;
    final subs = <StreamSubscription<T>>[];
    c = StreamController<T>(
      onListen: () { for (final s in streams) { subs.add(s.listen(c.add, onError: c.addError)); } },
      onCancel: () async { for (final s in subs) { await s.cancel(); } },
    );
    return c.stream;
  }
}
