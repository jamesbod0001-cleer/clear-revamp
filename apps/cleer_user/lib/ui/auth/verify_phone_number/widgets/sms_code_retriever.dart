import 'package:flutter/foundation.dart';
import 'package:pinput/pinput.dart';
import 'package:smart_auth/smart_auth.dart';

/// Gap 12 — fills the code from the incoming SMS on Android.
/// Uses Android's SMS User Consent prompt: the person taps "Allow" once and the code is entered.
/// It needs no SMS permission and no app signature in the message text.
/// Returns null everywhere else (iOS suggests the code above the keyboard by itself).
SmsRetriever? androidSmsCodeRetriever() =>
    !kIsWeb && defaultTargetPlatform == TargetPlatform.android
    ? _ConsentSmsRetriever(SmartAuth.instance)
    : null;

class _ConsentSmsRetriever implements SmsRetriever {
  const _ConsentSmsRetriever(this._smartAuth);
  final SmartAuth _smartAuth;

  @override
  Future<String?> getSmsCode() async {
    try {
      final res = await _smartAuth.getSmsWithUserConsentApi();
      return res.data?.code;
    } catch (_) {
      // Autofill is a convenience; typing the code must always keep working.
      return null;
    }
  }

  @override
  Future<void> dispose() async {
    try {
      await _smartAuth.removeUserConsentApiListener();
    } catch (_) {}
  }

  @override
  bool get listenForMultipleSms => false;
}
