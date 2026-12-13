import 'dart:async';

/// Gap 12 — per-request choice of where a resent phone code is delivered.
/// Mirrors [SmsConsentContext]: the value rides on one request only and is never stored.
/// The backend honours it for resends only, and always to the account's own phone number.
class OtpChannelContext {
  static const whatsapp = 'WHATSAPP';

  /// The code is read out on a call to the same number.
  static const voice = 'VOICE';
  static final _key = Object();
  static Map<String, String> get metadata {
    final channel = Zone.current[_key] as String?;
    return channel == null ? const {} : {'otpChannel': channel};
  }

  static Future<T> run<T>(String channel, Future<T> Function() action) =>
      runZoned(action, zoneValues: {_key: channel});
}
