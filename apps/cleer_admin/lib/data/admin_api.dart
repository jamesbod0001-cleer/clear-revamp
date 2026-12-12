import 'dart:convert';
import 'dart:async';
import 'package:cleer_api/cleer_api.dart' show secureStorageServiceProvider, LiveRefreshController, LiveRefreshLifecycle, LiveChangesService;

import 'package:amplify_api/amplify_api.dart';
import 'package:amplify_flutter/amplify_flutter.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Thin client for adminQuery / adminAction. The server re-checks role + permissions on every call.
class AdminApi {
  AdminApi({this.queryRequest, this.mutateRequest});
  final Future<GraphQLResponse<String>> Function(GraphQLRequest<String>)? queryRequest;
  final Future<GraphQLResponse<String>> Function(GraphQLRequest<String>)? mutateRequest;

  // AWSJSON can contain the Lambda's serialized JSON inside another JSON string.
  // Decode only a bounded number of layers and fail clearly on malformed data.
  static dynamic decodeValue(dynamic value) {
    try {
      for (var layer = 0; value is String && layer < 4; layer++) {
        value = jsonDecode(value);
      }
    } on FormatException {
      throw AdminError('INVALID_RESPONSE', 'The server returned an invalid response. Please retry.');
    }
    if (value is String) throw AdminError('INVALID_RESPONSE', 'The server returned an invalid response. Please retry.');
    return value;
  }
  Stream<Map<String, dynamic>> watchChanges() => LiveChangesService(Amplify.API).watch();

  Future<dynamic> query(String view, [Map<String, dynamic> params = const {}]) async {
    final request = GraphQLRequest<String>(
      document: r'query Q($view: String!, $params: AWSJSON) { adminQuery(view: $view, params: $params) }',
      variables: {'view': view, 'params': jsonEncode(params)},
      authorizationMode: APIAuthorizationType.userPools,
    );
    final r = await (queryRequest?.call(request) ?? Amplify.API.query(request: request).response);
    _check(r);
    final raw = (jsonDecode(r.data!) as Map)['adminQuery'];
    final decoded = decodeValue(raw);
    if (decoded is! Map && decoded is! List) throw AdminError('INVALID_RESPONSE', 'The server returned an invalid response. Please retry.');
    return decoded;
  }

  Future<ActionResult> action(String action, Map<String, dynamic> payload, {String? reason}) async {
    final request = GraphQLRequest<String>(
      document: r'mutation A($action: String!, $payload: AWSJSON, $reason: String) { adminAction(action: $action, payload: $payload, reason: $reason) { ok message pendingApprovalId data } }',
      variables: {'action': action, 'payload': jsonEncode(payload), 'reason': reason},
      authorizationMode: APIAuthorizationType.userPools,
    );
    final r = await (mutateRequest?.call(request) ?? Amplify.API.mutate(request: request).response);
    _check(r);
    final m = (jsonDecode(r.data!) as Map)['adminAction'] as Map;
    final data = decodeValue(m['data']);
    return ActionResult(ok: m['ok'] == true, message: m['message'] ?? '', pendingApprovalId: m['pendingApprovalId'], data: data);
  }

  Future<Uri> fileUrl(String key, {String? revealReason}) async {
    if (key.startsWith('http')) return Uri.parse(key);
    final r = await query('fileUrl', {'key': key, if (revealReason != null) 'reveal': true, if (revealReason != null) 'reason': revealReason});
    return Uri.parse(r['url'] as String);
  }

  void _check(GraphQLResponse<String> r) {
    if (r.errors.isEmpty && r.data != null) return;
    final raw = r.errors.isNotEmpty ? r.errors.first.message : 'Empty response';
    final i = raw.indexOf('|');
    throw AdminError(i > 0 ? raw.substring(0, i) : 'ERROR', i > 0 ? raw.substring(i + 1) : raw);
  }
}

class ActionResult {
  const ActionResult({required this.ok, required this.message, this.pendingApprovalId, this.data});
  final bool ok;
  final String message;
  final String? pendingApprovalId;
  final dynamic data;
}

class AdminError implements Exception {
  AdminError(this.code, this.message);
  final String code, message;
  @override
  String toString() => message;
}

final adminApiProvider = Provider((_) => AdminApi());

class StaffSession {
  const StaffSession({required this.id, required this.name, required this.email, required this.role, required this.permissions});
  final String id, name, email, role;
  final Set<String> permissions;
  bool can(String p) => permissions.contains(p);
  String get roleLabel => const {'SUPER_ADMIN': 'Super admin', 'SUPERVISOR': 'Supervisor', 'SUPPORT_AGENT': 'Support agent', 'RISK_ANALYST': 'Risk analyst', 'FINANCE_OPS': 'Finance ops'}[role] ?? role;
}

final sessionProvider = FutureProvider<StaffSession>((ref) async {
  ref.listen(adminLiveChangesProvider, (_, next) {
    if (['StaffMember', 'StaffAccessGrant', 'StaffSecurityPolicy'].contains(next.value?['kind'])) ref.invalidateSelf();
  });
  final m = Map<String, dynamic>.from(await ref.watch(adminApiProvider).query('me'));
  final expiry = DateTime.tryParse(m['validUntil'] as String? ?? '');
  if (expiry != null && expiry.isAfter(DateTime.now())) {
    final timer = Timer(expiry.difference(DateTime.now()), ref.invalidateSelf);
    ref.onDispose(timer.cancel);
  }
  return StaffSession(id: m['id'], name: m['name'], email: m['email'], role: m['role'], permissions: Set<String>.from(m['permissions']));
});

// Register once per staff identity after MFA; permission refreshes must not create a write/event loop.
final staffDeviceRegistrationProvider = FutureProvider.family<void, String>((ref, id) async {
  final installationId = await ref.read(secureStorageServiceProvider).installationId();
  await ref.read(adminApiProvider).action('session.registerDevice', {'installationId': installationId});
});

/// Generic view loader. Key is a string so family equality is stable: ref.watch(viewProvider(vk('disputes', {'status': 'OPEN'}))).
String vk(String view, [Map<String, dynamic> params = const {}]) => '$view|${jsonEncode(params)}';
final _actionDone = StreamController<void>.broadcast();

/// Call when a staff action has gone through. Every open view reads again at once, so the page shows the result
/// without waiting for the server's push (some records send none) or the once-a-minute check.
void adminActionDone() {
  if (!_actionDone.isClosed) _actionDone.add(null);
}

final adminLiveChangesProvider = StreamProvider.autoDispose<Map<String, dynamic>>((ref) => ref.watch(adminApiProvider).watchChanges());
final viewProvider = StreamProvider.autoDispose.family<dynamic, String>((ref, key) {
  final controller = StreamController<dynamic>();
  final i = key.indexOf('|');
  final view = key.substring(0, i);
  final params = Map<String, dynamic>.from(jsonDecode(key.substring(i + 1)));
  final automatic = !['fileUrl', 'disputeCopilot'].contains(view) && params['reveal'] != true;
  final refresh = LiveRefreshController(refresh: () async {
    try {
      final data = await ref.read(adminApiProvider).query(view, params);
      if (!controller.isClosed) controller.add(data);
    } catch (e, st) { if (!controller.isClosed) controller.addError(e, st); }
  }, interval: const Duration(seconds: 60), debounce: Duration(milliseconds: view == 'overview' ? 1000 : 150)); // live events refresh promptly; the timer only reconciles missed changes
  LiveRefreshLifecycle? lifecycle;
  if (automatic) {
    lifecycle = LiveRefreshLifecycle(refresh);
    ref.listen(adminLiveChangesProvider, (_, next) {
      final kind = next.value?['kind'];
      if (view != 'overview' || kind == null || const ['RECONNECTED', 'Agreement', 'Transaction', 'User', 'Dispute', 'IdentityVerification', 'ExceptionCase'].contains(kind)) refresh.notify();
    });
  }
  // Revealed data and one-off lookups are never read again on their own (each read is logged).
  final done = automatic ? _actionDone.stream.listen((_) => refresh.request()) : null;
  ref.onDispose(() { done?.cancel(); lifecycle?.dispose(); refresh.dispose(); controller.close(); });
  controller.onListen = () => refresh.request();
  return controller.stream;
});
