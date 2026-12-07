import 'dart:convert';

import 'package:cleer_admin/data/admin_api.dart';

/// A staff member's extra permissions as stored: true = given on top of the role, false = taken away.
/// The server sends them as JSON text; older rows may already be a map.
Map<String, bool> permissionOverridesOf(Object? raw) {
  Object? value = raw;
  if (value is String && value.trim().isNotEmpty) {
    try {
      value = jsonDecode(value);
    } on FormatException {
      return const {};
    }
  }
  if (value is! Map) return const {};
  return {for (final e in value.entries) if (e.value is bool) '${e.key}': e.value as bool};
}

/// What a tap on an extra-permission chip asks for: follows the role, then given, then taken away, then back to
/// following the role (null removes the override).
bool? nextPermissionOverride(bool? current) => switch (current) { null => true, true => false, false => null };

/// The words for that change, used in the confirmation.
String permissionOverrideAsk(bool? next, String permission, String person) => switch (next) {
      true => 'Give “$permission” to $person?',
      false => 'Take “$permission” away from $person?',
      null => 'Let “$permission” follow $person’s role again?',
    };

/// Account controls (freeze, unfreeze, end a suspension, store suspend) are for risk staff and for anyone who may
/// act on accounts. The server applies the same rule to the page's data.
bool canOpenAccountControls(StaffSession s) => s.can('risk.manage') || s.can('account.actions');

/// Where a path should send this staff member instead, or null to let them through.
/// [menuAllows] says whether the side-menu item that owns the path is visible to them.
String? redirectFor(StaffSession s, String path, {required bool? menuAllows}) {
  const controls = '/risk/user/';
  if (path.startsWith(controls)) {
    if (canOpenAccountControls(s)) return null;
    // Links such as "Open seller" still lead somewhere useful for staff who can read customers.
    final id = path.substring(controls.length);
    return s.can('customers.read') && id.isNotEmpty ? '/customers/$id' : '/overview';
  }
  return menuAllows == false ? '/overview' : null;
}

/// The server writes "attempt:x" when a sensitive action starts (it may then succeed) and "denied:x" when it was
/// refused. Only the second is a stopped attempt.
bool isRefusedAction(Object? action) => '${action ?? ''}'.startsWith('denied:');
bool isStartedAction(Object? action) => '${action ?? ''}'.startsWith('attempt:');

/// A request the person asked for can be carried out only while it is approved and not past its expiry.
bool canCarryOut(Map request, {DateTime? now}) {
  if (request['status'] != 'APPROVED' || request['action'] == 'access.grant') return false;
  final expires = DateTime.tryParse('${request['expiresAt'] ?? ''}');
  return expires == null || expires.isAfter(now ?? DateTime.now());
}

/// Who may mark a case resolved: staff who manage risk, and for a customer's data request the staff who prepare
/// exports, since they are the ones who finish it.
bool canResolveCase(Map c, Set<String> permissions) =>
    c['status'] != 'RESOLVED' && (permissions.contains('risk.manage') || (c['kind'] == 'DATA_EXPORT' && permissions.contains('data.export')));

/// The server action that resolves a case for this person. Export staff without risk.manage close data requests only.
String resolveCaseAction(Set<String> permissions) => permissions.contains('risk.manage') ? 'exception.update' : 'dataExport.close';
