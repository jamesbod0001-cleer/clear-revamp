import 'package:cleer/ui/core/localization/tr.dart';
import 'package:cleer_core/cleer_core.dart';
import 'package:sentry_flutter/sentry_flutter.dart';

/// What a customer sees when something fails: a plain sentence and a support code. The raw error, which can
/// name fields, services and internals, never reaches the screen; it goes to Sentry under the same code.
///
///   CLR-100 network · CLR-200 permission · CLR-300 not found · CLR-400 rejected details
///   CLR-500 server · CLR-510 timeout     The suffix identifies the specific error for support.
final _technical = RegExp(
  r'graphql|exception|unauthori[sz]ed|not authorized|errortype|stack|lambda|dynamo|appsync|cognito|http|arn:|null|undefined|typeerror|[{}\[\]<>]|\w+\.\w+\(',
  caseSensitive: false,
);

/// Server rules send messages written for customers, so those are shown as they are.
bool isCustomerSafe(String message) => message.length <= 200 && !_technical.hasMatch(message);

(int, String) _classify(Object e, String raw) {
  final s = raw.toLowerCase();
  if (e is UnauthorizedException || s.contains('unauthorized') || s.contains('not authorized')) return (200, tr.errPermission);
  if (e is NotFound || s.contains('not found')) return (300, tr.errNotFound);
  if (s.contains('timeout') || s.contains('timed out')) return (510, tr.errTimeout);
  if (s.contains('network') || s.contains('socket') || s.contains('connection') || s.contains('failed to fetch')) return (100, tr.errNetwork);
  if (s.contains('validation') || s.contains('invalid') || s.contains('variable')) return (400, tr.errInvalid);
  return (500, tr.errServer);
}

/// Short, stable and one-way, so the same fault gives the same code without revealing anything.
String _suffix(String raw) {
  var h = 0x811c9dc5;
  for (final c in raw.codeUnits) {
    h = ((h ^ c) * 0x01000193) & 0xffffffff;
  }
  return (h & 0xfffff).toRadixString(36).toUpperCase().padLeft(4, '0');
}

String userErrorText(Object e, {String? message}) {
  if (message != null && message.isNotEmpty && isCustomerSafe(message)) return message;
  final raw = message ?? e.toString();
  final (group, text) = _classify(e, raw);
  final code = 'CLR-$group-${_suffix(raw)}';
  Sentry.captureMessage('$code $raw').ignore();
  return tr.errWithCode(text, code);
}
