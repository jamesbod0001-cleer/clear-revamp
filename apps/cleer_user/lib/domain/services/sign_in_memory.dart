import 'package:cleer/domain/services/home_privacy.dart' show devicePrefsProvider;
import 'package:flutter_secure_storage/flutter_secure_storage.dart';
import 'package:hooks_riverpod/hooks_riverpod.dart';

/// Remembers, on this phone only, whether the last sign-in or sign-up here used an email address rather than a
/// phone number. Someone who signed up from abroad by email has no confirmed phone to sign in or reset with, so
/// "Forgot password" opens on email for them instead of on a Nigerian phone number. Nothing about the account is
/// kept: only which of the two it was.
class SignInMemory {
  SignInMemory(this._storage);
  final FlutterSecureStorage _storage;
  static const _key = 'cleer.auth.signInWith';

  Future<void> remember({required bool email}) async {
    try {
      await _storage.write(key: _key, value: email ? 'EMAIL' : 'PHONE');
    } catch (_) {
      // Nothing depends on it: the screen simply opens on phone, as it always did.
    }
  }

  Future<bool> usesEmail() async => await _storage.read(key: _key) == 'EMAIL';
}

final signInMemoryProvider = Provider<SignInMemory>((ref) => SignInMemory(ref.watch(devicePrefsProvider)));
