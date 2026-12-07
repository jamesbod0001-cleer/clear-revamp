import 'dart:async';

/// Per-request user-declared consent; never a process-wide or reusable grant.
class SmsConsentContext {
  static const version = '2026-11-13';
  static final _key = Object();
  static Map<String, String> get metadata =>
      Zone.current[_key] as Map<String, String>? ?? const {};
  static Future<T> run<T>(Future<T> Function() action) => runZoned(
    action,
    zoneValues: {
      _key: <String, String>{
        'smsConsentVersion': version,
        'smsConsentAt': DateTime.now().toUtc().toIso8601String(),
        'smsConsentSource': 'cleer-sms-request-dialog',
      },
    },
  );
}
