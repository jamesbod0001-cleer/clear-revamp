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

  @override
  Future<bool> build() async {
    try {
      return await ref.read(devicePrefsProvider).read(key: _key) == 'true';
    } on MissingPluginException {
      return false; // No storage on this platform, so it was never switched on here.
    } catch (_) {
      return true; // Storage that can't be read may be hiding a switch that is on: ask, rather than let money move.
    }
  }

  Future<void> set(bool on) async {
    await ref.read(devicePrefsProvider).write(key: _key, value: '$on');
    state = AsyncData(on);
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
