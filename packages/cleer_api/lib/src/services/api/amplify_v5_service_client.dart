import 'dart:convert';

import 'package:amplify_api/amplify_api.dart';
import 'package:amplify_flutter/amplify_flutter.dart';
import 'package:cleer_api/src/exceptions/backend_exception.dart';
import 'package:cleer_api/src/services/amplify_providers.dart';
import 'package:flutter/foundation.dart' show visibleForTesting;
import 'package:riverpod_annotation/riverpod_annotation.dart';

part 'amplify_v5_service_client.g.dart';

const _shipmentFields =
    'id agreementId method status provider trackingUrl riderName riderPhone riderRef busCompany originPark destinationPark waybillNumber packingVideoKey meetupPlace { name address lat lng kind } meetupAt eta lastLat lastLng lastLocationAt deliveredAt confirmedAt';
const _eventFields =
    'id shipmentId agreementId type source note mediaKeys lat lng occurredAt hash';
const _chatFields =
    'id agreementId senderId kind body photo { key width height } flagged flagReason aboutUserId createdAt participants';
const _disputeFields =
    'createdAt id agreementId reason description status stage respondentId raisedById respondBy decision decisionNote isLateClaim splitPercentToSeller decidedAt awaitingReturn returnPayer returnBookRequestedAt returnState returnInfo';
const _storeFields =
    'id ownerId handle name bio city whatsapp instagram deliveryInfo returnsInfo hours createdAt status isRegisteredBusiness views courierReady offerPickup hideSoldOut bookingNoShowOff logo { key } nameChangedAt';
const _listingFields =
    'id storefrontId ownerId title description price priceDropAmount priceDropEndsAt category collection tag photos { key } stock preOrderDeliveryDate bookingStartsAt deliveryMethods active soldCount videoKey boostedUntil bundleItems { listingId quantity } weightKg ownDeliveryFee ownDeliveryDays callOutFee partsIncluded priceKind';

@Riverpod(keepAlive: true)
AmplifyV5ServiceClient amplifyV5ServiceClient(Ref ref) =>
    AmplifyV5ServiceClient(api: ref.watch(amplifyAPIProvider));

/// Raw GraphQL for the v5 custom operations + new models (no codegen model classes needed).
/// Lambda errors arrive as "CODE|Human message" → BackendException(message, code).
class AmplifyV5ServiceClient {
  AmplifyV5ServiceClient({required APICategory api}) : _api = api;
  final APICategory _api;

  Future<dynamic> _run(
    String doc,
    String root, [
    Map<String, dynamic> vars = const {},
    bool mutation = false,
    APIAuthorizationType auth = APIAuthorizationType.userPools,
  ]) async {
    final req = GraphQLRequest<String>(
      document: doc,
      variables: vars,
      authorizationMode: auth,
    );
    final res = mutation
        ? await _api.mutate(request: req).response
        : await _api.query(request: req).response;
    _check(res);
    final data = jsonDecode(res.data!) as Map<String, dynamic>;
    var v = data[root];
    // AWSJSON from a Lambda returning JSON.stringify arrives encoded more than once.
    while (v is String &&
        (v.startsWith('{') ||
            v.startsWith('[') ||
            v.startsWith('"') ||
            v == 'null')) {
      v = jsonDecode(v);
    }
    return v;
  }

  void _check(GraphQLResponse<String> res) {
    if (res.errors.isEmpty && res.data != null) return;
    final raw = res.errors.isNotEmpty
        ? res.errors.first.message
        : 'Empty response';
    final i = raw.indexOf('|');
    throw i > 0
        ? BackendException(raw.substring(i + 1), code: raw.substring(0, i))
        : BackendException(raw);
  }

  Stream<Map<String, dynamic>> _sub(
    String doc,
    String root,
    Map<String, dynamic> vars,
  ) async* {
    await for (final event in _api.subscribe(
      GraphQLRequest<String>(
        document: doc,
        variables: vars,
        authorizationMode: APIAuthorizationType.userPools,
      ),
    )) {
      _check(event);
      final value = (jsonDecode(event.data!) as Map)[root];
      if (value is Map) yield Map<String, dynamic>.from(value);
    }
  }

  Future<List<Map<String, dynamic>>> _list(
    String document,
    String root,
    Map<String, dynamic> variables,
  ) async {
    final items = <Map<String, dynamic>>[];
    String? token;
    do {
      final page = await _run(document, root, {
        ...variables,
        'nextToken': token,
      });
      items.addAll(
        List<Map<String, dynamic>>.from((page as Map)['items'] ?? []),
      );
      token = page['nextToken'] as String?;
    } while (token != null);
    return items;
  }

  // ---- limits / identity ----
  Future<Map<String, dynamic>>
  getAccountLimit() async => Map<String, dynamic>.from(
    await _run(
      r'query { getAccountLimit { tier limit used remaining nextTier nextLimit } }',
      'getAccountLimit',
    ),
  );

  Future<Map<String, dynamic>> verifyIdentity(
    String nin,
    String selfieKey, [
    String idType = 'NIN',
  ]) async => Map<String, dynamic>.from(
    await _run(
      r'mutation V($nin: String!, $selfieKey: String!, $idType: String) { verifyIdentity(nin: $nin, selfieKey: $selfieKey, idType: $idType) { status reason legalFirstName legalLastName attemptsLeft otherAccountPhone otherAccountSince otherAccountSameNumber } }',
      'verifyIdentity',
      {'nin': nin, 'selfieKey': selfieKey, 'idType': idType},
      true,
    ),
  );

  Future<Map<String, dynamic>> previewIdentity(
    String nin, [
    String idType = 'NIN',
  ]) async => Map<String, dynamic>.from(
    await _run(
      r'mutation P($nin: String!, $idType: String) { previewIdentity(nin: $nin, idType: $idType) { found maskedName ageBand state idLast3 } }',
      'previewIdentity',
      {'nin': nin, 'idType': idType},
      true,
    ),
  );

  Future<Map<String, dynamic>> lookupBusiness(
    String type,
    String number,
  ) async => Map<String, dynamic>.from(
    await _run(
      r'query L($type: String!, $number: String!) { lookupBusiness(type: $type, number: $number) { found registeredName registryStatus type number nameOnRecord } }',
      'lookupBusiness',
      {'type': type, 'number': number},
    ),
  );

  Future<Map<String, dynamic>> submitBusiness(
    String type,
    String number,
    String role,
    String businessName,
    List<String> keys, {
    String? tin,
  }) async => Map<String, dynamic>.from(
    await _run(
      // The optional TIN is only named when given, so a server without it still takes the form.
      tin == null || tin.trim().isEmpty
          ? r'mutation S($type: String!, $number: String!, $role: String!, $name: String!, $keys: [String]!) { submitBusinessVerification(type: $type, number: $number, role: $role, businessName: $name, documentKeys: $keys) { id type number registeredName status reviewNote } }'
          : r'mutation S($type: String!, $number: String!, $role: String!, $name: String!, $keys: [String]!, $tin: String) { submitBusinessVerification(type: $type, number: $number, role: $role, businessName: $name, documentKeys: $keys, tin: $tin) { id type number registeredName status reviewNote } }',
      'submitBusinessVerification',
      {'type': type, 'number': number, 'role': role, 'name': businessName, 'keys': keys, if (tin != null && tin.trim().isNotEmpty) 'tin': tin.trim()},
      true,
    ),
  );

  Future<List<Map<String, dynamic>>> businessVerificationsByUser(
    String userId,
  ) async {
    final r = await _run(
      r'query B($userId: ID!) { businessVerificationsByUser(userId: $userId, sortDirection: DESC) { items { id type number registeredName status reviewNote } } }',
      'businessVerificationsByUser',
      {'userId': userId},
    );
    return List<Map<String, dynamic>>.from(r['items']);
  }

  // ---- delivery ----
  Future<Map<String, dynamic>> deliveryAction(
    String agreementId,
    String action,
    Map<String, dynamic> payload,
  ) async => Map<String, dynamic>.from(
    await _run(
      r'mutation D($agreementId: ID!, $action: String!, $payload: AWSJSON) { deliveryAction(agreementId: $agreementId, action: $action, payload: $payload) }',
      'deliveryAction',
      {
        'agreementId': agreementId,
        'action': action,
        'payload': jsonEncode(payload),
      },
      true,
    ),
  );

  Stream<Map<String, dynamic>> onShipmentUpdate(String agreementId) => _sub(
    'subscription S(\$f: ModelSubscriptionShipmentFilterInput) { onUpdateShipment(filter: \$f) { $_shipmentFields } }',
    'onUpdateShipment',
    {
      'f': {
        'agreementId': {'eq': agreementId},
      },
    },
  );
  Stream<Map<String, dynamic>> onShipmentCreate(String agreementId) => _sub(
    'subscription S(\$f: ModelSubscriptionShipmentFilterInput) { onCreateShipment(filter: \$f) { $_shipmentFields } }',
    'onCreateShipment',
    {
      'f': {
        'agreementId': {'eq': agreementId},
      },
    },
  );
  Stream<Map<String, dynamic>> onDeliveryEvent(String agreementId) => _sub(
    'subscription E(\$f: ModelSubscriptionDeliveryEventFilterInput) { onCreateDeliveryEvent(filter: \$f) { $_eventFields } }',
    'onCreateDeliveryEvent',
    {
      'f': {
        'agreementId': {'eq': agreementId},
      },
    },
  );

  // ---- disputes ----
  Future<Map<String, dynamic>> disputeAction(
    String disputeId,
    String action,
    Map<String, dynamic> payload,
  ) async {
    final r = await _run(
      r'mutation X($disputeId: ID!, $action: String!, $payload: AWSJSON) { disputeAction(disputeId: $disputeId, action: $action, payload: $payload) }',
      'disputeAction',
      {
        'disputeId': disputeId,
        'action': action,
        'payload': jsonEncode(payload),
      },
      true,
    );
    return Map<String, dynamic>.from(r is Map ? r : {'ok': true});
  }

  Future<List<Map<String, dynamic>>> disputesByAgreement(
    String agreementId,
  ) async {
    final rows = await _list(
      'query Q(\$a: ID!, \$nextToken: String) { disputesByAgreementId(agreementId: \$a, nextToken: \$nextToken) { items { $_disputeFields } nextToken } }',
      'disputesByAgreementId',
      {'a': agreementId},
    );
    rows.sort(
      (a, b) => (a['createdAt'] as String? ?? '').compareTo(
        b['createdAt'] as String? ?? '',
      ),
    );
    return rows;
  }

  Future<List<Map<String, dynamic>>> evidence(String disputeId) => _list(
    r'query Q($d: ID!, $nextToken: String) { evidenceByDispute(disputeId: $d, sortDirection: ASC, nextToken: $nextToken) { items { id side kind key note createdAt } nextToken } }',
    'evidenceByDispute',
    {'d': disputeId},
  );
  Future<List<Map<String, dynamic>>> disputeMessages(String disputeId) => _list(
    r'query Q($d: ID!, $nextToken: String) { messagesByDispute(disputeId: $d, sortDirection: ASC, nextToken: $nextToken) { items { id senderId senderRole senderName body createdAt } nextToken } }',
    'messagesByDispute',
    {'d': disputeId},
  );
  Stream<Map<String, dynamic>> onDisputeMessage(String disputeId) => _sub(
    r'subscription S($f: ModelSubscriptionDisputeMessageFilterInput) { onCreateDisputeMessage(filter: $f) { id senderId senderRole senderName body createdAt } }',
    'onCreateDisputeMessage',
    {
      'f': {
        'disputeId': {'eq': disputeId},
      },
    },
  );

  // ---- storefront ----
  Future<Map<String, dynamic>>
  storefrontEligibility() async => Map<String, dynamic>.from(
    await _run(
      r'query { getStorefrontEligibility { eligible ninVerified completedCount trustScore lostDisputes missing } }',
      'getStorefrontEligibility',
    ),
  );
  Future<Map<String, dynamic>> storefrontAction(
    String action,
    Map<String, dynamic> payload,
  ) async {
    final r = await _run(
      r'mutation S($action: String!, $payload: AWSJSON) { storefrontAction(action: $action, payload: $payload) }',
      'storefrontAction',
      {'action': action, 'payload': jsonEncode(payload)},
      true,
    );
    // Every storefront action answers with an object. An empty answer means the write did not happen.
    if (r is! Map) {
      throw BackendException('We could not save that. Please try again.', code: 'SAVE_FAILED');
    }
    return Map<String, dynamic>.from(r);
  }

  Future<Map<String, dynamic>?> storefrontBy(
    String field,
    String key,
    String value,
  ) async {
    final auth = field == 'storefrontByHandle'
        ? APIAuthorizationType.apiKey
        : APIAuthorizationType.userPools;
    final store = await storeWithListings(field, key, value, auth);
    if (store == null) return null;
    // A busy shop has more live listings than one answer carries: read the rest, newest first.
    final first = store['listings'] as Map?;
    final more = first?['nextToken'] as String?;
    if (more == null || more.isEmpty) return store;
    final items = <dynamic>[];
    final seen = <String>{};
    String? token;
    do {
      final page = await listingsPage(store['id'] as String, auth, token);
      items.addAll((page['items'] as List?) ?? const []);
      token = page['nextToken'] as String?;
    } while (token != null && token.isNotEmpty && seen.add(token));
    return {...store, 'listings': {'items': items}};
  }

  static const _liveListings = '{ active: { ne: false } }';

  @visibleForTesting
  Future<Map<String, dynamic>?> storeWithListings(
    String field,
    String key,
    String value,
    APIAuthorizationType auth,
  ) async {
    final r = await _run(
      'query Q(\$v: ${field == 'storefrontByOwner' ? 'ID' : 'String'}!) { $field($key: \$v) { items { $_storeFields listings(limit: 1000, filter: $_liveListings) { items { $_listingFields } nextToken } } } }',
      field,
      {'v': value},
      false,
      auth,
    );
    final items = List<Map<String, dynamic>>.from(r['items']);
    return items.isEmpty ? null : items.first;
  }

  @visibleForTesting
  Future<Map<String, dynamic>> listingsPage(
    String storefrontId,
    APIAuthorizationType auth,
    String? nextToken,
  ) async {
    final r = await _run(
      'query L(\$id: ID!, \$next: String) { listingsByStorefront(storefrontId: \$id, sortDirection: DESC, limit: 1000, filter: $_liveListings, nextToken: \$next) { items { $_listingFields } nextToken } }',
      'listingsByStorefront',
      {'id': storefrontId, 'next': ?nextToken},
      false,
      auth,
    );
    return Map<String, dynamic>.from(r as Map);
  }

  // ---- v2–v4 growth (referrals, payment links, promos, ratings, link security, support) ----
  Future<dynamic> growth(String action, Map<String, dynamic> payload) => _run(
    r'mutation G($action: String!, $payload: AWSJSON) { growthAction(action: $action, payload: $payload) }',
    'growthAction',
    {'action': action, 'payload': jsonEncode(payload)},
    true,
  );

  /// Signed-out safe (API key).
  Future<dynamic> publicLookup(String kind, Map<String, dynamic> params) {
    if (kind.startsWith('emailSignup')) {
      final suffix = kind.substring('emailSignup'.length);
      final action = suffix[0].toLowerCase() + suffix.substring(1);
      return _run(
        r'mutation EmailSignup($action: String!, $input: AWSJSON) { emailSignup(action: $action, input: $input) }',
        'emailSignup',
        {'action': action, 'input': jsonEncode(params)},
        true,
        APIAuthorizationType.apiKey,
      );
    }
    Future<dynamic> lookup() => _run(
      r'query P($kind: String!, $params: AWSJSON) { publicLookup(kind: $kind, params: $params) }',
      'publicLookup',
      {'kind': kind, 'params': jsonEncode(params)},
      false,
      signedInLookups.contains(kind) ? APIAuthorizationType.userPools : APIAuthorizationType.apiKey,
    );
    if (kind != 'sellerProfile') return lookup();
    // A shop page asks for the same seller profile twice as it opens (to load the shop, then to show the badges).
    // The second ask reuses the first answer for a few seconds.
    final key = jsonEncode(params);
    final recent = _sellerProfiles[key];
    if (recent != null && DateTime.now().difference(recent.at) < const Duration(seconds: 10)) {
      return recent.reply;
    }
    if (_sellerProfiles.length > 20) _sellerProfiles.clear();
    final reply = lookup();
    _sellerProfiles[key] = (at: DateTime.now(), reply: reply);
    reply.then<void>((_) {}, onError: (_) {
      if (identical(_sellerProfiles[key]?.reply, reply)) _sellerProfiles.remove(key);
    });
    return reply;
  }

  /// Lookups sent as the signed-in person: the server counts a pay-code report toward pausing the code only when it
  /// knows who sent it, once per person (public-lookup payCodeReport). The screens that send it are for signed-in
  /// buyers only.
  static const signedInLookups = {'payCodeReport'};

  final _sellerProfiles = <String, ({DateTime at, Future<dynamic> reply})>{};

  Future<Map<String, dynamic>> askSupportAgent(
    String threadId,
    String message, [
    Map<String, dynamic>? context,
  ]) async => Map<String, dynamic>.from(
    await _run(
      r'mutation S($threadId: ID!, $message: String!, $context: AWSJSON) { askSupportAgent(threadId: $threadId, message: $message, context: $context) }',
      'askSupportAgent',
      {
        'threadId': threadId,
        'message': message,
        if (context != null) 'context': jsonEncode(context),
      },
      true,
    ),
  );
  Stream<Map<String, dynamic>> onSupportMessage(String threadId) => _sub(
    r'subscription S($f: ModelSubscriptionSupportMessageFilterInput) { onCreateSupportMessage(filter: $f) { id threadId sender senderName text attachmentKey createdAt } }',
    'onCreateSupportMessage',
    {
      'f': {
        'threadId': {'eq': threadId},
      },
    },
  );

  // ---- account (exit survey) ----
  Future<Map<String, dynamic>> accountAction(
    String action,
    Map<String, dynamic> payload,
  ) async {
    final r = await _run(
      r'mutation A($action: String!, $payload: AWSJSON) { accountAction(action: $action, payload: $payload) }',
      'accountAction',
      {'action': action, 'payload': jsonEncode(payload)},
      true,
    );
    return Map<String, dynamic>.from(r is Map ? r : {'ok': true});
  }

  // ---- chat ----
  Future<List<Map<String, dynamic>>> chat(String agreementId) => _list(
    'query Q(\$a: ID!, \$nextToken: String) { messagesByAgreement(agreementId: \$a, sortDirection: ASC, nextToken: \$nextToken, limit: 200) { items { $_chatFields } nextToken } }',
    'messagesByAgreement',
    {'a': agreementId},
  );
  Future<Map<String, dynamic>> sendChat(
    Map<String, dynamic> input,
  ) async => Map<String, dynamic>.from(
    await _run(
      'mutation C(\$input: CreateAgreementMessageInput!) { createAgreementMessage(input: \$input) { $_chatFields } }',
      'createAgreementMessage',
      {'input': input},
      true,
    ),
  );
  Stream<Map<String, dynamic>> onChat(String agreementId) => _sub(
    'subscription S(\$f: ModelSubscriptionAgreementMessageFilterInput) { onCreateAgreementMessage(filter: \$f) { $_chatFields } }',
    'onCreateAgreementMessage',
    {
      'f': {
        'agreementId': {'eq': agreementId},
      },
    },
  );
}
