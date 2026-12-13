import 'package:cleer/domain/services/home_privacy.dart' show devicePrefsProvider;
import 'package:cleer_api/cleer_api.dart' show amplifyAPIProvider, sendClientWriteForResult;
import 'package:flutter/services.dart' show MissingPluginException;
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// "Ask again before money moves", for a phone other people pick up. When it is on, paying and changing a payout
/// bank first ask for this phone's fingerprint or face, or the account password. It is kept on the phone because it
/// is about who is holding this phone: the same account on a private phone is not asked.
///
/// Releasing money is separate and always asks for the password, on every phone, and the server checks it.
class AskBeforeMoney extends AsyncNotifier<bool> {
  static const _key = 'cleer.money.askAgain';

  /// Set while this phone is new to the account and has not been confirmed as the owner's ("Is this your phone?").
  /// It asks in the same way, without touching the person's own shared-phone choice.
  static const _newDeviceKey = 'cleer.money.newDevice';

  @override
  Future<bool> build() async {
    try {
      final prefs = ref.read(devicePrefsProvider);
      return await prefs.read(key: _key) == 'true' || await prefs.read(key: _newDeviceKey) == 'true';
    } on MissingPluginException {
      return false; // No storage on this platform, so it was never switched on here.
    } catch (_) {
      return true; // Storage that can't be read may be hiding a switch that is on: ask, rather than let money move.
    }
  }

  Future<void> set(bool on) async {
    await ref.read(devicePrefsProvider).write(key: _key, value: '$on');
    ref.invalidateSelf();
    await future;
  }

  /// A phone the account has not been confirmed on asks before money moves, until [on] is false again.
  Future<void> holdForNewDevice(bool on) async {
    await ref.read(devicePrefsProvider).write(key: _newDeviceKey, value: '$on');
    ref.invalidateSelf();
    await future;
  }
}

final askBeforeMoneyProvider = AsyncNotifierProvider<AskBeforeMoney, bool>(AskBeforeMoney.new);

/// Checks the account password with the server (client-write `confirmIdentity`). It proves who is holding the phone
/// and nothing else: no money moves. Throws with the server's sentence when the password is not accepted.
typedef PasswordCheck = Future<void> Function(String password, String? authenticatorCode);

final passwordCheckProvider = Provider<PasswordCheck>(
  (ref) => (password, code) async {
    await sendClientWriteForResult(ref.read(amplifyAPIProvider), 'confirmIdentity', {
      'password': password,
      if (code != null && code.isNotEmpty) 'totp': code,
    });
  },
);
